[[vk::binding(8)]] ByteAddressBuffer positions;
[[vk::binding(9)]] StructuredBuffer<uint4> faces;
#ifdef RAY_QUERY
[[vk::binding(20)]] RaytracingAccelerationStructure sceneAS;

void traceMesh(float3 o, float3 d, inout Hit hit)
{
    if(hit.t <= 1e-8) return;
    RayDesc ray = {o,1e-8,d,hit.t};
    RayQuery<RAY_FLAG_FORCE_OPAQUE> query;
    query.TraceRayInline(sceneAS,RAY_FLAG_NONE,255,ray);
    while(query.Proceed()) {}
    if(query.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return;
    uint4 f = faces[query.CommittedPrimitiveIndex()];
    float3 a = asfloat(positions.Load3(f.x*12));
    float3 b = asfloat(positions.Load3(f.y*12));
    float3 c = asfloat(positions.Load3(f.z*12));
    hit.t = query.CommittedRayT();
    hit.mat = int(f.w);
    hit.n = normalize(cross(b-a,c-a));
}
#else
[[vk::binding(10)]] ByteAddressBuffer nodes;

bool overlaps(float3 o, float3 d, float limit, float3 lo, float3 hi)
{
    float nearT = 0;
    for(uint i=0; i<3; ++i)
    {
        if(d[i]==0)
        {
            if(o[i]<lo[i] || o[i]>hi[i]) return false;
            continue;
        }
        float a = (lo[i]-o[i])/d[i], b = (hi[i]-o[i])/d[i];
        nearT = max(nearT,min(a,b));
        limit = min(limit,max(a,b));
    }
    return nearT <= limit;
}

void traceMesh(float3 o, float3 d, inout Hit hit)
{
    uint index = 0;
    while(index < pc.nodeCount)
    {
        uint address = 40*index;
        float3 lo = asfloat(nodes.Load3(address));
        float3 hi = asfloat(nodes.Load3(address+12));
        uint3 range = nodes.Load3(address+24);
        if(!overlaps(o,d,hit.t,lo,hi))
        {
            index = range.x;
            continue;
        }
        ++index;
        for(uint i=0; i<range.z; ++i)
        {
            uint4 f = faces[range.y+i];
            float3 a = asfloat(positions.Load3(f.x*12));
            float3 b = asfloat(positions.Load3(f.y*12));
            float3 c = asfloat(positions.Load3(f.z*12));
            float3 n = normalize(cross(b-a,c-a));
            float t = triangleT(a-o,b-o,c-o,n,d);
            if(t > 0 && t < hit.t)
            {
                hit.t = t;
                hit.mat = int(f.w);
                hit.n = n;
            }
        }
    }
}
#endif
