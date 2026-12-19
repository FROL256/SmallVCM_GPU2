struct Light
{
    float4 intensity, origin, e1, e2, normal;
    int kind() { return int(intensity.w); }
    float conePdf() { return 1/(2*pi*(1-normal.w)); }
    bool delta() { return kind()==1 || kind()==2; }
    float3 position(float2 uv)
    {
        return origin.xyz + sqrt(uv.x)*((1-uv.y)*e1.xyz + uv.y*e2.xyz);
    }
};
[[vk::binding(4)]] StructuredBuffer<Light> lights;

static const float spherePdf = 1/(4*pi);
float diskPdf() { return 1/(pi*sq(view[2].w)); }

float3 directLighting(Surface b, float3 p, inout uint rng, float2 mis)
{
    Light l = lights[uint(rand1(rng)*pc.lights)];
    float2 uv = rand2(rng);
    float3 d = -l.normal.xyz;
    float distance = farT, pdf = 1, cosine = 1, emission = diskPdf();
    if(l.kind()==0 || l.kind()==2)
    {
        d = (l.kind()==0 ? l.position(uv) : l.origin.xyz)-p;
        pdf = dot(d,d);
        distance = sqrt(pdf);
        d /= distance;
        if(l.kind()==2)
        {
            if(l.normal.w > -1 && dot(l.normal.xyz,-d) < l.normal.w) return 0;
            emission = l.conePdf();
        }
        if(l.kind()==0)
        {
            cosine = dot(l.normal.xyz,-d);
            if(cosine < 1e-6) return 0;
            pdf *= l.origin.w/cosine;
            emission = l.origin.w*cosine/pi;
        }
    }
    else if(l.kind()==3)
    {
        d = localDirection(float3(0,0,1),2*uv.x-1,uv.y);
        pdf = spherePdf;
        emission *= spherePdf;
    }
    Eval e = evaluate(b,d);
    if(!any(e.f) || !visible(p,d,distance)) return 0;
    float wLight = l.delta() ? 0 : e.pdf*b.continuation*pc.lights/pdf;
    float wCamera = emission*e.cosine/(pdf*cosine)*(mis.x+mis.y*e.reversePdf*b.continuation);
    return e.f*l.intensity.xyz*(pc.lights*e.cosine/(pdf*(1+wLight+wCamera)));
}

int emitter(Hit h)
{
    if(h.mat >= 0) return int(materials[h.mat].diffuse.w);
    return lights[pc.lights-1].kind()==3 ? int(pc.lights)-1 : -1;
}
