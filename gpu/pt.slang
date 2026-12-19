#include "common.slang"
#include "bsdf.slang"
#include "lights.slang"

[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id >= pc.count) return;
    uint rng = initSeed(id);
    float3 d = cameraRay(id,rand2(rng));
    float3 o = view[0].xyz, throughput = 1, color = 0;
    float lastPdf = 0;
    for(uint depth = 1; depth <= pc.depth; ++depth)
    {
        Hit h = trace(o,d,farT);
        int light = emitter(h);
        if(light >= 0)
        {
            Light l = lights[light];
            float c = dot(l.normal.xyz,-d);
            if(h.mat >= 0 && c <= 0) break;
            float pdf = h.mat < 0 ? spherePdf : l.origin.w*sq(h.t+eps)/c;
            float weight = lastPdf > 0 ? lastPdf/(lastPdf+pdf/pc.lights) : 1;
            color += throughput*weight*l.intensity.xyz;
            break;
        }
        if(h.mat < 0 || depth == pc.depth) break;
        Surface b = surface(h.mat,h.n,-d);
        if(abs(b.cosine)<1e-6) break;
        float3 p = o+d*h.t;
        if(!b.delta) color += throughput*directLighting(b,p,rng,0);
        Scatter s = scatter(b,false,rng);
        if(!any(s.weight)) break;
        lastPdf = s.specular ? 0 : s.pdf;
        throughput *= s.weight;
        d = s.d;
        o = p+eps*d;
    }
    accumulate(id,color);
}
