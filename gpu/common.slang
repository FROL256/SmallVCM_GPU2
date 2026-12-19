struct Params
{
    uint width, count, iteration, seed;
    uint algorithm, depth, shapes, lights;
    float radius, vmFactor, vcFactor;
    uint nodeCount;
};
[[vk::push_constant]] ConstantBuffer<Params> pc;
[[vk::binding(0)]] StructuredBuffer<float4> view;
[[vk::binding(1)]] StructuredBuffer<float4> shapes;
[[vk::binding(2)]] RWStructuredBuffer<uint> image;

static const float eps = 0.001;
static const float pi = 3.14159265359;
static const float farT = 1e36;

uint hash32(uint x)
{
    x ^= x >> 16;
    x *= 0x7feb352d;
    x ^= x >> 15;
    x *= 0x846ca68b;
    return x ^ (x >> 16);
}

uint initSeed(uint id)
{
    return hash32(id ^ hash32(pc.iteration + hash32(pc.seed)));
}

float rand1(inout uint rng)
{
    rng = rng * 747796405u + 2891336453u;
    uint word = ((rng >> ((rng >> 28u) + 4u)) ^ rng) * 277803737u;
    return float(((word >> 22u) ^ word) >> 8) * (1.0 / 16777216.0);
}

float2 rand2(inout uint rng)
{
    float x = rand1(rng);
    return float2(x, rand1(rng));
}

float3 project(uint base, float3 p)
{
    float4 h = float4(p,1);
    return float3(dot(view[base],h), dot(view[base+1],h), dot(view[base+2],h)) / dot(view[base+3],h);
}

float3 cameraRay(uint id, float2 jitter)
{
    float2 xy = float2(id % pc.width, id / pc.width) + jitter;
    return normalize(project(3,float3(xy,0)) - view[0].xyz);
}

struct Hit
{
    float t;
    int mat;
    float3 n;
};

float triangleT(float3 v, float3 u, float3 w, float3 n, float3 d)
{
    float3 s = float3(dot(cross(w,u),d),dot(cross(u,v),d),dot(cross(v,w),d));
    if(any(s<0) && any(s>=0)) return -1;
    return dot(n,v)/dot(n,d);
}

#include "mesh.slang"

Hit trace(float3 o, float3 d, float limit)
{
    Hit hit = {limit,-1,0};
    for(uint i = 0; i < pc.shapes; ++i)
    {
        float4 a = shapes[4*i];
        float4 b = shapes[4*i+1];
        float3 v = a.xyz-o;
        float t;
        float3 n;
        if(b.w > 0)
        {
            float mid = dot(v,d);
            float det = mid*mid + b.w*b.w - dot(v,v);
            if(det < 0) continue;
            t = mid-sqrt(det);
            if(t <= 0) t = mid+sqrt(det);
            n = normalize(t*d-v);
        }
        else
        {
            n = shapes[4*i+3].xyz;
            t = triangleT(v,b.xyz-o,shapes[4*i+2].xyz-o,n,d);
        }
        if(t > 0 && t < hit.t)
        {
            hit.t = t;
            hit.mat = int(a.w);
            hit.n = n;
        }
    }
    traceMesh(o,d,hit);
    return hit;
}

bool visible(float3 p, float3 d, float distance)
{
    return trace(p+eps*d,d,distance-2*eps).mat < 0;
}

void accumulate(uint id, float3 rgb)
{
    for(uint i=0; i<3; ++i) image[3*id+i] = asuint(asfloat(image[3*id+i])+rgb[i]);
}
