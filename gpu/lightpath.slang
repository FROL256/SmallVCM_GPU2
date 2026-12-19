#include "vcm.slang"
#include "wavefront.slang"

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
    float3 rgb = flux*e.f*pdf/(pc.algorithm==LT ? 1 : 1+w);
    uint index = uint(xy.y)*pc.width+uint(xy.x);
    for(uint i = 0; i < 3; ++i) splat(3*index+i,rgb[i]);
}

Path generate(uint id)
{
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
        float z = lerp(l.normal.w,1.f,uv.x);
        d = localDirection(l.normal.xyz,z,uv.y);
        emission = l.conePdf();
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
    Path path = {};
    path.rng = rng;
    path.d = d;
    path.o = o + d*eps;
    path.throughput = flux;
    path.mis = mis;
    path.finiteLight = uint(finiteLight);
    return path;
}

bool shade(inout Path path, uint id, Hit h, uint depth)
{
    if(h.mat < 0) return false;
    Surface b = surface(h.mat,h.n,-path.d);
    if(abs(b.cosine)<1e-6) return false;
    path.o += path.d*h.t;
    path.mis.arrive(depth>1 || path.finiteLight!=0 ? h.t+eps : 1,b.cosine);
    if(!b.delta && pc.algorithm != LT)
    {
        Vertex v = {float4(path.o,depth),float4(h.n,h.mat),float4(-path.d,b.continuation),
                    float4(path.throughput,0),float3(path.mis.vcm,path.mis.vc,path.mis.vm),0};
        uint index = id + path.stored*pc.count;
        if(useVM())
        {
            uint next;
            InterlockedExchange(heads[bucket(cellOf(path.o))],index,next);
            v.next = next;
        }
        vertices[index] = v;
        ++path.stored;
    }
    if(!b.delta && (useVC() || pc.algorithm==LT)) connectCamera(path.o,b,path.throughput,path.mis,pc.vmFactor);
    Scatter s = scatter(b,true,path.rng);
    if(!any(s.weight)) return false;
    path.mis.bounce(s,pc.vmFactor,pc.vcFactor);
    path.d = s.d;
    path.throughput *= s.weight;
    path.o += path.d*eps;
    return true;
}

uint pathLimit() { return pc.depth-1; }

void finishPath(Path path, uint id)
{
    if(pc.algorithm != LT) lengths[id] = path.stored;
}

#include "schedule.slang"
