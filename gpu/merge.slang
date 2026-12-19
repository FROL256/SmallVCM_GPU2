float3 gather(float3 p, Surface b, Mis mis, uint depth)
{
    float3 result = 0;
    int3 base = cellOf(p-pc.radius);
    for(uint k=0; k<8; ++k)
    {
        int3 cell = base + int3(k&1,(k>>1)&1,k>>2);
        uint index = heads[bucket(cell)];
        while(index != 0xffffffff)
        {
            Vertex v = vertices[index];
            index = asuint(v.weights.w);
            if(v.positionDepth.w+depth > pc.depth) continue;
            float3 delta = v.positionDepth.xyz-p;
            if(dot(delta,delta) > sq(pc.radius)) continue;
            // Colliding buckets must not double count photons.
            if(any(cellOf(v.positionDepth.xyz) != cell)) continue;
            Eval e = evaluate(b,v.incoming.xyz);
            float wLight = v.weights.x*pc.vcFactor + v.weights.z*e.pdf*b.continuation;
            float wCamera = mis.vcm*pc.vcFactor + mis.vm*e.reversePdf*v.incoming.w;
            float weight = pc.algorithm==3 ? 1 : 1/(1+wLight+wCamera);
            result += v.flux.xyz*e.f*weight;
        }
    }
    return result/pc.vmFactor;
}
