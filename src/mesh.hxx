#pragma once
#include "geometry.hxx"
#include <algorithm>
#include <fstream>
#include <sstream>
#include <stdexcept>

// Shared preorder BVH. A miss jumps over the complete subtree using end.
class Mesh : public AbstractGeometry
{
public:
    struct Face
    {
        uint a, b, c, material;
    };
    struct Node
    {
        Vec3f lo, hi;
        uint end, first, count, padding;

        void include(const Vec3f& p)
        {
            for(int i=0; i<3; ++i)
            {
                lo.Get(i) = std::min(lo.Get(i),p.Get(i));
                hi.Get(i) = std::max(hi.Get(i),p.Get(i));
            }
        }

        bool overlaps(const Ray& r, float limit) const
        {
            float nearT = r.tmin;
            for(int i=0; i<3; ++i)
            {
                float o = r.org.Get(i), d = r.dir.Get(i);
                if(d == 0)
                {
                    if(o < lo.Get(i) || o > hi.Get(i)) return false;
                    continue;
                }
                float a = (lo.Get(i)-o)/d, b = (hi.Get(i)-o)/d;
                nearT = std::max(nearT,std::min(a,b));
                limit = std::min(limit,std::max(a,b));
                if(nearT > limit) return false;
            }
            return true;
        }
    };
    std::vector<Vec3f> positions;
    std::vector<Face> faces;
    std::vector<Node> nodes;

    // Aggregate room and OBJ triangles for GPU traversal.
    Mesh(const GeometryList& scene, bool buildTree)
    {
        for(auto object : scene.mGeometry)
        {
            if(auto t = dynamic_cast<Triangle*>(object))
            {
                uint i = uint(positions.size());
                positions.insert(positions.end(), t->p, t->p+3);
                faces.push_back({i,i+1,i+2,uint(t->matID)});
            }
            else if(auto mesh = dynamic_cast<Mesh*>(object))
            {
                uint i = uint(positions.size());
                positions.insert(positions.end(), mesh->positions.begin(), mesh->positions.end());
                for(auto f : mesh->faces)
                    faces.push_back({f.a+i,f.b+i,f.c+i,f.material});
            }
            else if(!dynamic_cast<Sphere*>(object)) throw std::runtime_error("Unknown geometry");
        }
        if(faces.empty()) throw std::runtime_error("Expected Cornell box triangles");
        if(buildTree) build(0,uint(faces.size()));
    }

    Mesh(const std::string& path, uint material, float scale, const Vec3f& offset)
    {
        std::ifstream input(path);
        if(!input) throw std::runtime_error("Cannot open mesh " + path);
        std::string line;
        int lineNo = 0;
        while(std::getline(input,line))
        {
            ++lineNo;
            std::istringstream row(line);
            std::string tag;
            row >> tag;
            auto fail = [&]() {
                throw std::runtime_error("Invalid OBJ geometry at "+path+":"+std::to_string(lineNo));
            };
            if(tag == "v")
            {
                Vec3f p;
                if(!(row >> p.x >> p.y >> p.z)) fail();
                p = p*scale+offset;
                if(!std::isfinite(p.LenSqr())) fail();
                positions.push_back(p);
            }
            else if(tag == "f")
            {
                std::vector<uint> polygon;
                std::string token;
                while(row >> token && token[0] != '#')
                {
                    std::istringstream field(token);
                    int index;
                    if(!(field >> index) || index == 0 || (!field.eof() && field.peek() != '/')) fail();
                    if(index < 0) index += int(positions.size())+1;
                    if(index < 1 || size_t(index) > positions.size()) fail();
                    polygon.push_back(index-1);
                }
                if(polygon.size() < 3) fail();
                for(size_t i=2; i<polygon.size(); ++i)
                {
                    Face f = {polygon[0],polygon[i-1],polygon[i],material};
                    Vec3f a = positions[f.a];
                    if(Cross(positions[f.b]-a,positions[f.c]-a).LenSqr()>0)
                        faces.push_back(f);
                }
            }
        }
        if(faces.empty()) throw std::runtime_error("No triangles in " + path);
        build(0,uint(faces.size()));
    }

    bool Intersect(const Ray& ray, Isect& hit) const override
    {
        return traverse(ray,hit,false);
    }

    bool IntersectP(const Ray& ray, Isect& hit) const override
    {
        return traverse(ray,hit,true);
    }

    void GrowBBox(Vec3f& lo, Vec3f& hi) override
    {
        for(int i=0; i<3; ++i)
        {
            lo.Get(i) = std::min(lo.Get(i),nodes[0].lo.Get(i));
            hi.Get(i) = std::max(hi.Get(i),nodes[0].hi.Get(i));
        }
    }

private:
    void build(uint begin, uint end)
    {
        uint index = uint(nodes.size());
        Node n = {Vec3f(1e36f),Vec3f(-1e36f),0,begin,end-begin,0};
        for(uint i=begin; i<end; ++i)
        {
            const Face& f = faces[i];
            n.include(positions[f.a]);
            n.include(positions[f.b]);
            n.include(positions[f.c]);
        }
        nodes.push_back(n);
        if(n.count > 4)
        {
            Vec3f span = n.hi-n.lo;
            int axis = span.x > span.y ? 0 : 1;
            if(span.z > span.Get(axis)) axis = 2;
            auto center = [&](const Face& f) {
                return positions[f.a].Get(axis)+positions[f.b].Get(axis)+positions[f.c].Get(axis);
            };
            uint mid = begin+n.count/2;
            std::nth_element(faces.begin()+begin,faces.begin()+mid,faces.begin()+end,
                [&](const Face& a, const Face& b) { return center(a)<center(b); });
            nodes[index].count = 0;
            build(begin,mid);
            build(mid,end);
        }
        nodes[index].end = uint(nodes.size());
    }

    bool traverse(const Ray& ray, Isect& hit, bool shadow) const
    {
        bool found = false;
        for(uint i=0; i<nodes.size();)
        {
            const Node& n = nodes[i++];
            if(!n.overlaps(ray,hit.dist))
            {
                i = n.end;
                continue;
            }
            for(uint j=n.first; j<n.first+n.count; ++j)
            {
                const Face& f = faces[j];
                Triangle t(positions[f.a],positions[f.b],positions[f.c],f.material);
                if(!t.Intersect(ray,hit)) continue;
                if(shadow) return true;
                found = true;
            }
        }
        return found;
    }
};
