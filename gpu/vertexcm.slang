#include "vcm.slang"
#include "wavefront.slang"
#include "merge.slang"

float3 connectVertex(Surface b, float3 p, Mis mis, Vertex v, float vmFactor)
{
    float3 d = v.positionDepth.xyz-p;
    float dist2 = dot(d,d);
    if(dist2 <= 0) return 0;
    float dist = sqrt(dist2);
    d /= dist;
    Eval camera = evaluate(b,d);
    if(!any(camera.f)) return 0;
    Surface light = v.bsdf();
    Eval other = evaluate(light,-d);
    if(!any(other.f) || !visible(p,d,dist)) return 0;
    float wLight = camera.pdf*b.continuation*other.cosine/dist2*
        (vmFactor + v.weights.x + v.weights.y*other.reversePdf*light.continuation);
    float wCamera = other.pdf*light.continuation*camera.cosine/dist2*
        (vmFactor + mis.vcm + mis.vc*camera.reversePdf*b.continuation);
    float geometry = camera.cosine*other.cosine/dist2;
    return v.flux.xyz*camera.f*other.f*(geometry/(1+wLight+wCamera));
}

float3 emitted(int index, float3 d, Mis mis, uint depth)
{
    Light l = lights[index];
    float pdf = spherePdf, emission = spherePdf*diskPdf();
    if(l.kind()==0)
    {
        float c = dot(-d,l.normal.xyz);
        if(c<=0) return 0;
        pdf = l.origin.w;
        emission = pdf*c/pi;
    }
    float w = depth == 1 || !useVC() ? 0 : (pdf*mis.vcm+emission*mis.vc)/pc.lights;
    return l.intensity.xyz/(1+w);
}

Path generate(uint id)
{
    Path path = {};
    path.rng = initSeed(id);
    path.d = cameraRay(id,rand2(path.rng));
    path.o = view[0].xyz;
    path.throughput = 1;
    path.specular = 1;
    path.o += path.d*eps;
    path.mis.vcm = pc.count/cameraPdf(path.d);
    return path;
}

bool shade(inout Path path, uint id, Hit h, uint depth)
{
    if(h.mat >= 0)
    {
        float cosine = dot(h.n,-path.d);
        if(abs(cosine)<1e-6) return false;
        path.mis.arrive(h.t+eps,cosine);
    }
    int light = emitter(h);
    if(light >= 0)
    {
        if(useVC() || path.specular!=0) path.color += path.throughput*emitted(light,path.d,path.mis,depth);
        return false;
    }
    if(h.mat<0 || depth==pc.depth) return false;
    path.o += path.d*h.t;
    Surface b = surface(h.mat,h.n,-path.d);
    if(!b.delta && useVC())
    {
        path.color += path.throughput*directLighting(b,path.o,path.rng,float2(pc.vmFactor+path.mis.vcm,path.mis.vc));
        for(uint j = 0; j < lengths[id]; ++j)
        {
            Vertex v = vertices[id+j*pc.count];
            if(v.positionDepth.w+1+depth > pc.depth) break;
            path.color += path.throughput*connectVertex(b,path.o,path.mis,v,pc.vmFactor);
        }
    }
    if(!b.delta && useVM())
    {
        path.color += path.throughput*gather(path.o,b,path.mis,depth);
        if(pc.algorithm==PPM) return false;
    }
    Scatter s = scatter(b,false,path.rng);
    if(!any(s.weight)) return false;
    path.mis.bounce(s,pc.vmFactor,pc.vcFactor);
    path.specular = uint(path.specular!=0 && s.specular);
    path.throughput *= s.weight;
    path.d = s.d;
    path.o += path.d*eps;
    return true;
}

uint pathLimit() { return pc.depth; }

void finishPath(Path path, uint id)
{
    accumulate(id,path.color);
}

#include "schedule.slang"
