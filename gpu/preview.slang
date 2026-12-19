#include "common.slang"

[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id >= pc.count) return;
    uint rng = initSeed(id);
    float3 d = cameraRay(id, pc.iteration == 1 ? float2(0.5) : rand2(rng));
    Hit h = trace(view[0].xyz,d,farT);
    float c = dot(h.n,-d);
    accumulate(id, c > 0 ? float3(c) : float3(-c,0,0));
}
