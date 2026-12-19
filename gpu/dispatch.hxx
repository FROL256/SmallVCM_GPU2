#pragma once
#include "vulkan.hxx"
#include <chrono>

struct Params
{
    uint width, count, iteration, seed;
    uint algorithm, depth, shapes, lights;
};

struct Row
{
    Vec3f xyz;
    float w;
};

float renderGpu(const Config& cfg)
{
    using Clock = std::chrono::steady_clock;
    auto start = Clock::now();
    if(cfg.mAlgorithm != Config::kEyeLight) throw std::runtime_error("GPU algorithm unavailable");
    const Scene& scene = *cfg.mScene;
    const Camera& camera = scene.mCamera;
    uint width = cfg.mResolution.x;
    uint count = width * cfg.mResolution.y;
    Compute gpu(3, sizeof(Params));
    std::vector<Row> view = {{camera.mPosition, camera.mImagePlaneDist}, {camera.mForward, 0},
                            {scene.mSceneSphere.mSceneCenter, scene.mSceneSphere.mSceneRadius}};
    for(auto m : {camera.mRasterToWorld, camera.mWorldToRaster})
        for(int i = 0; i < 4; ++i)
            view.push_back({Vec3f(m.Get(i,0),m.Get(i,1),m.Get(i,2)), m.Get(i,3)});
    gpu.upload(0, view);
    std::vector<Row> shapes;
    for(auto object : dynamic_cast<GeometryList&>(*scene.mGeometry).mGeometry)
    {
        if(auto t = dynamic_cast<Triangle*>(object))
            shapes.insert(shapes.end(), {{t->p[0], float(t->matID)}, {t->p[1],0}, {t->p[2],0}, {t->mNormal,0}});
        else if(auto s = dynamic_cast<Sphere*>(object))
            shapes.insert(shapes.end(), {{s->center,float(s->matID)}, {Vec3f(0),s->radius}, {}, {}});
        else throw std::runtime_error("Unknown geometry");
    }
    gpu.upload(1, shapes);
    auto rgb = static_cast<Vec3f*>(gpu.buffer(2, count*sizeof(Vec3f)));
    Params p = {width, count, 0, uint(cfg.mBaseSeed), uint(cfg.mAlgorithm),
                cfg.mMaxPathLength, uint(shapes.size()/4), uint(scene.GetLightCount())};
    auto cameraPass = gpu.pipeline("build/preview.spv");
    auto elapsed = [&] { return std::chrono::duration<float>(Clock::now()-start).count(); };
    start = Clock::now();
    do
    {
        gpu.begin();
        gpu.run(cameraPass, p, count);
        gpu.finish();
        ++p.iteration;
    } while(cfg.mMaxTime > 0 ? elapsed() < cfg.mMaxTime : p.iteration < uint(cfg.mIterations));
    cfg.mFramebuffer->Setup(camera.mResolution);
    for(uint i = 0; i < count; ++i)
        cfg.mFramebuffer->AddColor(camera.IndexToRaster(i), rgb[i]);
    cfg.mFramebuffer->Scale(1.f / p.iteration);
    return elapsed();
}
