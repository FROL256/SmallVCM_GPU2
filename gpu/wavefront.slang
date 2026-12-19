// Fixed slots preserve the pixel and light-subpath association across compaction.
struct Path
{
    float3 o;
    uint rng;
    float3 d;
    uint stored;
    float3 throughput;
    float lastPdf;
    float3 color;
    uint specular;
    Mis mis;
    uint finiteLight;
};

#ifdef WAVEFRONT
[[vk::binding(11)]] RWStructuredBuffer<Path> paths;
[[vk::binding(12)]] RWStructuredBuffer<Hit> hits;
[[vk::binding(13)]] RWStructuredBuffer<uint> queue;
// xyz is VkDispatchIndirectCommand, w is the exact active count.
[[vk::binding(14)]] RWStructuredBuffer<uint4> commands;

uint slot(uint bounce, uint lane)
{
    return (bounce & 1)*pc.count + lane;
}
#endif
