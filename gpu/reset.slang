#include "vcm.slang"
[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(id < pc.count) heads[id] = 0xffffffff;
}
