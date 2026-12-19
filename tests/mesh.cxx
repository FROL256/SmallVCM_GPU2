#include <cassert>
#include <iostream>
#include "../src/mesh.hxx"

int main()
{
    Mesh mesh("tests/pyramid.obj",5,1,Vec3f(0));
    assert(mesh.faces.size()==6 && mesh.nodes.size()>1);
    Ray ray(Vec3f(.1f,0,-1),Vec3f(0,0,1),0);
    Isect hit(10);
    assert(mesh.Intersect(ray,hit));
    assert(std::abs(hit.dist-1.02f)<1e-5f && hit.normal.z<-.99f && hit.matID==5);
    Isect before(1), after(1.03f);
    assert(!mesh.IntersectP(ray,before) && mesh.IntersectP(ray,after));
    ray.org.x = 2;
    assert(!mesh.Intersect(ray,hit));
    Mesh moved("tests/pyramid.obj",7,2,Vec3f(2,0,1));
    Isect translated(10);
    assert(moved.Intersect(ray,translated) && translated.matID==7);
    assert(std::abs(translated.dist-2.04f)<1e-5f);
}
