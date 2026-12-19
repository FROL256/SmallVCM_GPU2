#include "vcm.slang"
#define WAVEFRONT
#include "wavefront.slang"

[shader("compute")]
[numthreads(64,1,1)]
void main(uint lane : SV_DispatchThreadID)
{
    if(lane >= commands[pc.bounce].w) return;
    uint id = queue[slot(pc.bounce,lane)];
    Path p = paths[id];
    hits[id] = trace(p.o,p.d,farT);
}
