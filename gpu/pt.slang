#include "vcm.slang"
#include "wavefront.slang"

Path generate(uint id)
{
    Path path = {};
    path.rng = initSeed(id);
    path.d = cameraRay(id,rand2(path.rng));
    path.o = view[0].xyz;
    path.throughput = 1;
    path.specular = 1;
    return path;
}

bool shade(inout Path path, uint id, Hit h, uint depth)
{
    int light = emitter(h);
    if(light >= 0)
    {
        Light l = lights[light];
        float c = dot(l.normal.xyz,-path.d);
        if(h.mat >= 0 && c <= 0) return false;
        float pdf = h.mat < 0 ? spherePdf : l.origin.w*sq(h.t+eps)/c;
        float weight = path.lastPdf > 0 ? path.lastPdf/(path.lastPdf+pdf/pc.lights) : 1;
        path.color += path.throughput*weight*l.intensity.xyz;
        return false;
    }
    if(h.mat < 0 || depth == pc.depth) return false;
    Surface b = surface(h.mat,h.n,-path.d);
    if(abs(b.cosine)<1e-6) return false;
    float3 p = path.o+path.d*h.t;
    if(!b.delta) path.color += path.throughput*directLighting(b,p,path.rng,0);
    Scatter s = scatter(b,false,path.rng);
    if(!any(s.weight)) return false;
    path.lastPdf = s.specular ? 0 : s.pdf;
    path.throughput *= s.weight;
    path.d = s.d;
    path.o = p+eps*path.d;
    return true;
}

uint pathLimit() { return pc.depth; }

void finishPath(Path path, uint id)
{
    accumulate(id,path.color);
}

#include "schedule.slang"
