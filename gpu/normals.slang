#include "common.slang"

[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id >= pc.count) return;
    float3 d = cameraRay(id,float2(.5));
    Hit h = trace(view[0].xyz,d,farT);
    for(uint i=0; i<3; ++i) image[3*id+i] = asuint(h.n[i]);
}
