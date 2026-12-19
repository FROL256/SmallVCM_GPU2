#include "vcm.slang"

void splat(uint index, float value)
{
    uint old = 0, observed;
    for(;;)
    {
        InterlockedCompareExchange(image[index],old,asuint(asfloat(old)+value),observed);
        if(observed==old) break;
        old = observed;
    }
}

void connectCamera(float3 p, Surface b, float3 flux, Mis mis, float vmFactor)
{
    float3 d = view[0].xyz-p;
    if(dot(d,view[1].xyz) >= 0) return;
    float2 xy = project(7,p).xy;
    if(any(xy < 0) || any(xy >= float2(pc.width,pc.count/pc.width))) return;
    float dist = length(d);
    d /= dist;
    Eval e = evaluate(b,d);
    if(!any(e.f) || !visible(p,d,dist)) return;
    float pdf = cameraPdf(-d)*e.cosine/(dist*dist*pc.count);
    float w = pdf*(vmFactor + mis.vcm + mis.vc*e.reversePdf*b.continuation);
    float3 rgb = flux*e.f*pdf/(pc.algorithm==2 ? 1 : 1+w);
    uint index = uint(xy.y)*pc.width+uint(xy.x);
    for(uint i = 0; i < 3; ++i) splat(3*index+i,rgb[i]);
}

[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id >= pc.count) return;
    uint rng = initSeed(id)^0x533ff1a5;
    Light l = lights[uint(rand1(rng)*pc.lights)];
    float2 uv = rand2(rng);
    float2 pos = rand2(rng);
    float3 o, d;
    float cosine = 1, directPdf = 1, emission;
    bool finiteLight = l.kind()==0 || l.kind()==2;
    if(l.kind()==0)
    {
        o = l.position(pos);
        cosine = max(1e-6,sqrt(uv.y));
        d = localDirection(l.normal.xyz,cosine,uv.x);
        directPdf = l.origin.w;
        emission = directPdf*cosine/pi;
    }
    else if(l.kind()==2)
    {
        o = l.origin.xyz;
        d = localDirection(float3(0,0,1),2*uv.x-1,uv.y);
        emission = spherePdf;
    }
    else
    {
        d = l.normal.xyz;
        if(l.kind()==3)
        {
            d = localDirection(float3(0,0,1),2*uv.x-1,uv.y);
            directPdf = spherePdf;
        }
        float3 disk = sqrt(pos.x)*localDirection(d,0,pos.y);
        o = view[2].xyz + view[2].w*(disk-d);
        emission = directPdf*diskPdf();
    }
    float3 flux = l.intensity.xyz*(cosine*pc.lights/emission);
    Mis mis = {directPdf/emission,l.delta() ? 0 : cosine*pc.lights/emission,0};
    mis.vm = mis.vc*pc.vcFactor;
    uint stored = 0;
    for(uint depth = 1; depth < pc.depth; ++depth)
    {
        o += d*eps;
        Hit h = trace(o,d,farT);
        if(h.mat < 0) break;
        Surface b = surface(h.mat,h.n,-d);
        if(abs(b.cosine)<1e-6) break;
        o += d*h.t;
        mis.arrive(depth>1 || finiteLight ? h.t+eps : 1,b.cosine);
        if(!b.delta && pc.algorithm != 2)
        {
            Vertex v = {float4(o,depth),float4(h.n,h.mat),float4(-d,b.continuation),
                        float4(flux,0),float4(mis.vcm,mis.vc,mis.vm,0)};
            uint index = id + stored*pc.count;
            if(useVM())
            {
                uint next;
                InterlockedExchange(heads[bucket(cellOf(o))],index,next);
                v.weights.w = asfloat(next);
            }
            vertices[index] = v;
            ++stored;
        }
        if(!b.delta && (useVC() || pc.algorithm==2)) connectCamera(o,b,flux,mis,pc.vmFactor);
        Scatter s = scatter(b,true,rng);
        if(!any(s.weight)) break;
        mis.bounce(s,pc.vmFactor,pc.vcFactor);
        d = s.d;
        flux *= s.weight;
    }
    if(pc.algorithm != 2) lengths[id] = stored;
}
