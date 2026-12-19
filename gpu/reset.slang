#include "vcm.slang"
[shader("compute")]
[numthreads(64,1,1)]
void main(uint id : SV_DispatchThreadID)
{
    if(pc.algorithm==1)
    {
        if(id==0) heads[0] = 0;
        return;
    }
    if(id < pc.count) heads[id] = 0xffffffff;
}
