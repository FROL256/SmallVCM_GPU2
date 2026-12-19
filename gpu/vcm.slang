#include "common.slang"
#include "bsdf.slang"
#include "lights.slang"

float cameraPdf(float3 d)
{
    float cosine = dot(view[1].xyz,d);
    return sq(view[0].w/cosine)/cosine;
}

struct Mis
{
    float vcm, vc, vm;

    [mutating] void arrive(float distance, float cosine)
    {
        vcm *= sq(distance)/abs(cosine);
        vc /= abs(cosine);
        vm /= abs(cosine);
    }

    [mutating] void bounce(Scatter s, float vmFactor, float vcFactor)
    {
        if(s.specular)
        {
            vcm = 0;
            vc *= s.cosine;
            vm *= s.cosine;
        }
        else
        {
            float ratio = s.cosine/s.pdf;
            vc = ratio*(vc*s.reversePdf+vcm+vmFactor);
            vm = ratio*(vm*s.reversePdf+vcm*vcFactor+1);
            vcm = 1/s.pdf;
        }
    }
};

// Five 16-byte rows per stored non-specular vertex. Each column belongs to one path.
struct Vertex
{
    float4 positionDepth, normalMat, incoming, flux, weights;
    Surface bsdf() { return surface(int(normalMat.w),normalMat.xyz,incoming.xyz); }
};
[[vk::binding(5)]] RWStructuredBuffer<Vertex> vertices;
[[vk::binding(6)]] RWStructuredBuffer<uint> lengths;
