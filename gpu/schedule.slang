#ifndef WAVEFRONT
void tracePixel(uint lane)
{
    Path p = generate(lane);
    for(uint depth=1; depth<=pathLimit(); ++depth)
    {
        Hit h = trace(p.o,p.d,farT);
        if(!shade(p,lane,h,depth)) break;
    }
    finishPath(p,lane);
}
#endif

// The same generation, shading and termination code runs under both schedules.
[shader("compute")]
[numthreads(64,1,1)]
void main(uint lane : SV_DispatchThreadID)
{
#ifdef WAVEFRONT
    if(pc.bounce==0)
    {
        if(lane >= pc.count) return;
        if(lane==0)
        {
            commands[1] = uint4((pc.count+63)/64,1,1,pc.count);
            for(uint j=2; j<=pc.depth; ++j) commands[j] = uint4(0,1,1,0);
        }
        queue[slot(1,lane)] = lane;
        paths[lane] = generate(lane);
        return;
    }
    if(lane >= commands[pc.bounce].w) return;
    uint id = queue[slot(pc.bounce,lane)];
    Path p = paths[id];
    if(shade(p,id,hits[id],pc.bounce) && pc.bounce < pathLimit())
    {
        uint next = pc.bounce+1;
        uint index;
        InterlockedAdd(commands[next].w,1,index);
        if((index & 63)==0) InterlockedAdd(commands[next].x,1);
        queue[slot(next,index)] = id;
        paths[id] = p;
    }
    else finishPath(p,id);
#else
    if(lane >= pc.count) return;
#ifdef PERSISTENT
    for(;;)
    {
        // PT never uses the photon grid. Its single dummy head serves as a ticket counter.
        uint pixel;
        InterlockedAdd(heads[0],1,pixel);
        if(pixel >= pc.count) break;
        tracePixel(pixel);
    }
#else
    tracePixel(lane);
#endif
#endif
}
