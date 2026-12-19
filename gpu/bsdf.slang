struct Material
{
    float4 diffuse, phong, mirror, orenNayar;
};
[[vk::binding(3)]] StructuredBuffer<Material> materials;

float sq(float x) { return x*x; }
float luminance(float3 v) { return dot(v,float3(.212671,.715160,.072169)); }

float3 localDirection(float3 axis, float z, float u)
{
    float3 x = abs(axis.x) > .99 ? float3(0,1,0) : float3(1,0,0);
    float3 y = normalize(cross(axis,x));
    float angle = 2*pi*u;
    return z*axis + sqrt(max(0,1-z*z))*(cos(angle)*cross(y,axis) + sin(angle)*y);
}

struct Surface
{
    Material m;
    float3 n, wi;
    float cosine, eta, fresnel, continuation;
    float4 prob;
    bool delta;
};

Surface surface(int mat, float3 n, float3 wi)
{
    Surface b;
    Material m = materials[mat];
    b.m = m;
    b.wi = wi;
    b.n = n;
    b.cosine = dot(n,wi);
    b.fresnel = 1;
    b.eta = 1;
    if(m.mirror.w > 0)
    {
        b.eta = b.cosine < 0 ? m.mirror.w : 1/m.mirror.w;
        float c = abs(b.cosine);
        float t = sqrt(max(0,1-sq(b.eta)*(1-c*c)));
        float a = b.eta*t, d = b.eta*c;
        b.fresnel = .5*(sq((c-a)/(c+a)) + sq((d-t)/(d+t)));
    }
    b.prob = float4(luminance(m.diffuse.xyz), luminance(m.phong.xyz),
                    b.fresnel*luminance(m.mirror.xyz), 1-b.fresnel);
    float sum = dot(b.prob,float4(1));
    b.prob /= max(sum,1e-9);
    float3 albedo = m.diffuse.xyz + m.phong.xyz + b.fresnel*m.mirror.xyz;
    b.continuation = sum < 1e-9 ? 0 : saturate(max(max(albedo.x,albedo.y),albedo.z) + 1-b.fresnel);
    b.delta = b.prob.x+b.prob.y == 0;
    return b;
}

struct Eval
{
    float3 f;
    float cosine, pdf, reversePdf;
};

Eval evaluate(Surface b, float3 wo, bool sampledPhong = false)
{
    Eval e = {};
    float c = dot(b.n,wo);
    e.cosine = abs(c);
    bool front = b.cosine >= 1e-6 && c >= 1e-6;
    if(front)
    {
        float tangent = max(0,dot(b.wi,wo)-b.cosine*c);
        float angular = tangent/max(b.cosine,c);
        float2 coeff = b.m.orenNayar.xy;
        e.f = b.m.diffuse.xyz*((coeff.x + coeff.y*angular)/pi);
        e.pdf = b.prob.x*c/pi;
        e.reversePdf = b.prob.x*b.cosine/pi;
    }
    float r = dot(reflect(-b.wi,b.n),wo);
    if((front || sampledPhong) && r > .001 && b.prob.y > 0)
    {
        float power = b.m.phong.w;
        float lobe = pow(r,power)/(2*pi);
        e.f += b.m.phong.xyz*(power+2)*lobe;
        e.pdf += b.prob.y*(power+1)*lobe;
        if(c*b.cosine >= 0) e.reversePdf += b.prob.y*(power+1)*lobe;
    }
    return e;
}

struct Scatter
{
    float3 d, weight;
    float pdf, reversePdf, cosine;
    bool specular;
};

Scatter scatter(Surface b, bool fromLight, inout uint rng)
{
    Scatter s = {};
    if(b.continuation <= 0 || rand1(rng) >= b.continuation) return s;
    float event = rand1(rng);
    float2 u = rand2(rng);
    if(event < b.prob.x+b.prob.y)
    {
        bool glossy = event >= b.prob.x;
        float z = glossy ? pow(u.y,1/(1+b.m.phong.w)) : sqrt(u.y);
        if(glossy && z <= .001) return s;
        s.d = localDirection(glossy ? reflect(-b.wi,b.n) : b.n,z,u.x);
        Eval e = evaluate(b,s.d,glossy);
        if(e.pdf <= 0 || e.cosine < 1e-6) return s;
        s.cosine = e.cosine;
        s.pdf = e.pdf*b.continuation;
        s.reversePdf = e.reversePdf*b.continuation;
        s.weight = e.f*(s.cosine/s.pdf);
        return s;
    }

    s.specular = true;
    if(event < b.prob.x+b.prob.y+b.prob.z)
    {
        s.d = reflect(-b.wi,b.n);
        s.weight = b.fresnel*b.m.mirror.xyz;
        s.pdf = b.prob.z;
    }
    else
    {
        s.d = refract(-b.wi,b.cosine < 0 ? -b.n : b.n,b.eta);
        s.weight = (1-b.fresnel)*(fromLight ? 1 : sq(b.eta));
        s.pdf = b.prob.w;
    }
    s.cosine = abs(dot(s.d,b.n));
    s.pdf *= b.continuation;
    s.reversePdf = s.pdf;
    s.weight = s.cosine < 1e-6 || s.pdf <= 0 ? float3(0) : s.weight/s.pdf;
    return s;
}
