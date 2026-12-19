#include "vcm.slang"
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

[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id >= pc.count) return;
    uint rng = initSeed(id);
    float3 d = cameraRay(id,rand2(rng));
    float3 o = view[0].xyz, throughput = 1, color = 0;
    bool specularPath = true;
    Mis mis = {pc.count/cameraPdf(d),0,0};
    for(uint depth=1; depth<=pc.depth; ++depth)
    {
        o += d*eps;
        Hit h = trace(o,d,farT);
        if(h.mat >= 0)
        {
            float cosine = dot(h.n,-d);
            if(abs(cosine)<1e-6) break;
            mis.arrive(h.t+eps,cosine);
        }
        int light = emitter(h);
        if(light >= 0)
        {
            if(useVC() || specularPath) color += throughput*emitted(light,d,mis,depth);
            break;
        }
        if(h.mat<0 || depth==pc.depth) break;
        o += d*h.t;
        Surface b = surface(h.mat,h.n,-d);
        if(!b.delta && useVC())
        {
            color += throughput*directLighting(b,o,rng,float2(pc.vmFactor+mis.vcm,mis.vc));
            for(uint j = 0; j < lengths[id]; ++j)
            {
                Vertex v = vertices[id+j*pc.count];
                if(v.positionDepth.w+1+depth > pc.depth) break;
                color += throughput*connectVertex(b,o,mis,v,pc.vmFactor);
            }
        }
        if(!b.delta && useVM())
        {
            color += throughput*gather(o,b,mis,depth);
            if(pc.algorithm==PPM) break;
        }
        Scatter s = scatter(b,false,rng);
        if(!any(s.weight)) break;
        mis.bounce(s,pc.vmFactor,pc.vcFactor);
        specularPath = specularPath && s.specular;
        throughput *= s.weight;
        d = s.d;
    }
    accumulate(id,color);
}
