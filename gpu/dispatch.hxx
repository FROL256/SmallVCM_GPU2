#pragma once
#include "vulkan.hxx"
#include <chrono>

struct Params
{
    uint width, count, iteration, seed;
    uint algorithm, depth, shapes, lights;
    float radius, vmFactor, vcFactor;
    uint nodeCount;
};

struct Row
{
    Vec3f xyz = Vec3f(0);
    float w;
};

float renderGpu(const Config& cfg, int* iterations)
{
    using Clock = std::chrono::steady_clock;
    auto start = Clock::now();
    const Scene& scene = *cfg.mScene;
    const Camera& camera = scene.mCamera;
    uint width = cfg.mResolution.x;
    uint count = width * cfg.mResolution.y;
    static_assert(sizeof(Row)==16 && sizeof(Vec3f)==12, "Slang buffer layout");
    Compute gpu(11, sizeof(Params));
    gpu.checkDispatch(count);
    std::vector<Row> view = {{camera.mPosition, camera.mImagePlaneDist}, {camera.mForward, 0},
                            {scene.mSceneSphere.mSceneCenter, scene.mSceneSphere.mSceneRadius}};
    for(auto m : {camera.mRasterToWorld, camera.mWorldToRaster})
        for(int i = 0; i < 4; ++i)
            view.push_back({Vec3f(m.Get(i,0),m.Get(i,1),m.Get(i,2)), m.Get(i,3)});
    gpu.upload(0, view);
    const Mesh* mesh = nullptr;
    std::vector<Row> shapes;
    for(auto object : dynamic_cast<GeometryList&>(*scene.mGeometry).mGeometry)
    {
        if(auto t = dynamic_cast<Triangle*>(object))
            shapes.insert(shapes.end(), {{t->p[0], float(t->matID)}, {t->p[1],0}, {t->p[2],0}, {t->mNormal,0}});
        else if(auto s = dynamic_cast<Sphere*>(object))
            shapes.insert(shapes.end(), {{s->center,float(s->matID)}, {Vec3f(0),s->radius}, {}, {}});
        else if(auto m = dynamic_cast<Mesh*>(object)) mesh = m;
        else throw std::runtime_error("Unknown geometry");
    }
    gpu.upload(1, shapes);
    static_assert(sizeof(Mesh::Node)==40 && sizeof(Mesh::Face)==16, "Mesh layout");
    if(mesh)
    {
        gpu.upload(8, mesh->positions);
        gpu.upload(9, mesh->faces);
        gpu.upload(10, mesh->nodes);
    }
    else
    {
        for(uint i=8; i<=10; ++i) gpu.buffer(i,16);
    }
    auto rgb = static_cast<Vec3f*>(gpu.buffer(2, count*sizeof(Vec3f)));
    std::vector<Row> materials, lights;
    for(int i = 0; i < scene.GetMaterialCount(); ++i)
    {
        const auto& m = scene.GetMaterial(i);
        auto it = scene.mMaterial2Light.find(i);
        int emitter = it == scene.mMaterial2Light.end() ? -1 : it->second;
        materials.insert(materials.end(), {{m.mDiffuseReflectance,float(emitter)},
            {m.mPhongReflectance,m.mPhongExponent}, {m.mMirrorReflectance,m.mIOR}});
    }
    for(auto light : scene.mLights)
    {
        if(auto l = dynamic_cast<AreaLight*>(light))
            lights.insert(lights.end(), {{l->mIntensity,0}, {l->p0,l->mInvArea},
                {l->e1,0}, {l->e2,0}, {l->mFrame.Normal(),0}});
        else if(auto l = dynamic_cast<DirectionalLight*>(light))
            lights.insert(lights.end(), {{l->mIntensity,1}, {}, {}, {}, {l->mFrame.Normal(),0}});
        else if(auto l = dynamic_cast<PointLight*>(light))
            lights.insert(lights.end(), {{l->mIntensity,2}, {l->mPosition,0}, {}, {}, {}});
        else if(auto l = dynamic_cast<BackgroundLight*>(light))
            lights.insert(lights.end(), {{l->mBackgroundColor*l->mScale,3}, {}, {}, {}, {}});
        else throw std::runtime_error("Unknown emitter");
    }
    gpu.upload(3, materials);
    gpu.upload(4, lights);
    Params p = {width, count, 0, uint(cfg.mBaseSeed), uint(cfg.mAlgorithm),
                cfg.mMaxPathLength, uint(shapes.size()/4), uint(scene.GetLightCount()), 0, 0, 0,
                mesh ? uint(mesh->nodes.size()) : 0};
    const bool paired = p.algorithm > Config::kLightTracing;
    constexpr size_t vertexBytes = 5*sizeof(Row);
    size_t capacity = paired ? size_t(count)*(p.depth-1) : 1;
    gpu.buffer(5, capacity*vertexBytes);
    gpu.buffer(6, paired ? count*sizeof(uint) : sizeof(uint));
    bool merge = paired && p.algorithm != Config::kBidirectionalPathTracing;
    gpu.buffer(7, merge ? count*sizeof(uint) : sizeof(uint));
    vk::Pipeline lightPass, cameraPass, reset;
    if(merge) reset = gpu.pipeline("build/reset.spv");
    if(p.algorithm >= Config::kLightTracing) lightPass = gpu.pipeline("build/lightpath.spv");
    if(paired) cameraPass = gpu.pipeline("build/vertexcm.spv");
    else if(p.algorithm == Config::kEyeLight) cameraPass = gpu.pipeline("build/preview.spv");
    else if(p.algorithm == Config::kPathTracing) cameraPass = gpu.pipeline("build/pt.spv");
    auto elapsed = [&] { return std::chrono::duration<float>(Clock::now()-start).count(); };
    start = Clock::now();
    do
    {
        gpu.begin();
        if(merge)
        {
            float base = cfg.mRadiusFactor * scene.mSceneSphere.mSceneRadius;
            p.radius = std::max(1e-7f, base/std::pow(float(p.iteration+1),.5f*(1-cfg.mRadiusAlpha)));
            p.vmFactor = PI_F * p.radius * p.radius * count;
            p.vcFactor = p.algorithm == Config::kVertexConnectionMerging ? 1/p.vmFactor : 0;
            gpu.run(reset, p, count);
        }
        if(lightPass) gpu.run(lightPass, p, count);
        if(cameraPass) gpu.run(cameraPass, p, count);
        gpu.finish();
        ++p.iteration;
    } while(cfg.mMaxTime > 0 ? elapsed() < cfg.mMaxTime : p.iteration < uint(cfg.mIterations));
    if(iterations) *iterations = int(p.iteration);
    cfg.mFramebuffer->Setup(camera.mResolution);
    for(uint i = 0; i < count; ++i)
        cfg.mFramebuffer->AddColor(camera.IndexToRaster(i), rgb[i]);
    cfg.mFramebuffer->Scale(1.f / p.iteration);
    return elapsed();
}
