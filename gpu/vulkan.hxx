#pragma once
#define VULKAN_HPP_DISPATCH_LOADER_DYNAMIC 1
#include <vulkan/vulkan.hpp>
VULKAN_HPP_DEFAULT_DISPATCH_LOADER_DYNAMIC_STORAGE
#include <fstream>
#include <iostream>

class Compute
{
    vk::UniqueInstance instance;
    vk::PhysicalDevice physical;
    vk::UniqueDevice device;
    vk::Queue queue;
    vk::Buffer indirect;
    vk::UniqueCommandPool pool;
    vk::CommandBuffer cmd;
    vk::UniqueDescriptorPool descriptors;
    vk::UniqueDescriptorSetLayout bindings;
    vk::DescriptorSet set;
    vk::UniquePipelineLayout layout;
    std::vector<vk::UniqueDeviceMemory> allocations;
    std::vector<vk::UniqueBuffer> buffers;
    std::vector<vk::UniquePipeline> pipelines;
    std::vector<vk::UniqueAccelerationStructureKHR> structures;
    static constexpr auto storage = vk::DescriptorType::eStorageBuffer;
    static constexpr auto compute = vk::ShaderStageFlagBits::eCompute;
public:
    Compute(uint count, uint pushBytes, bool rt)
    {
        VULKAN_HPP_DEFAULT_DISPATCHER.init(vkGetInstanceProcAddr);
        vk::ApplicationInfo app("SmallVCM", 1, nullptr, 0, VK_API_VERSION_1_2);
        instance = vk::createInstanceUnique({{}, &app});
        VULKAN_HPP_DEFAULT_DISPATCHER.init(*instance);
        for(auto p : instance->enumeratePhysicalDevices())
        {
            if(p.getProperties().deviceType == vk::PhysicalDeviceType::eCpu) continue;
            physical = p;
            break;
        }
        if(!physical) throw std::runtime_error("No Vulkan GPU");
        std::cerr << "Vulkan: " << physical.getProperties().deviceName.data() << '\n';
        auto families = physical.getQueueFamilyProperties();
        uint family = 0;
        while(!(families.at(family).queueFlags & vk::QueueFlagBits::eCompute)) ++family;
        float priority = 1;
        vk::DeviceQueueCreateInfo q({}, family, 1, &priority);
        vk::DeviceCreateInfo info({}, 1, &q);
        const char* extensions[] = {VK_KHR_RAY_QUERY_EXTENSION_NAME,
            VK_KHR_ACCELERATION_STRUCTURE_EXTENSION_NAME, VK_KHR_DEFERRED_HOST_OPERATIONS_EXTENSION_NAME};
        vk::PhysicalDeviceRayQueryFeaturesKHR queries(true);
        vk::PhysicalDeviceAccelerationStructureFeaturesKHR acceleration(true);
        vk::PhysicalDeviceBufferDeviceAddressFeatures addresses(true);
        if(rt)
        {
            addresses.pNext = &acceleration;
            acceleration.pNext = &queries;
            info.setPEnabledExtensionNames(extensions).setPNext(&addresses);
        }
        device = physical.createDeviceUnique(info);
        VULKAN_HPP_DEFAULT_DISPATCHER.init(*device);
        queue = device->getQueue(family, 0);
        pool = device->createCommandPoolUnique({vk::CommandPoolCreateFlagBits::eResetCommandBuffer, family});
        cmd = device->allocateCommandBuffers({*pool, vk::CommandBufferLevel::ePrimary, 1})[0];

        std::vector<vk::DescriptorSetLayoutBinding> entries;
        for(uint i = 0; i < count; ++i)
            entries.emplace_back(i, storage, 1, compute);
        auto asType = vk::DescriptorType::eAccelerationStructureKHR;
        if(rt) entries.emplace_back(20, asType, 1, compute);
        bindings = device->createDescriptorSetLayoutUnique({{}, uint(entries.size()), entries.data()});
        vk::DescriptorPoolSize sizes[] = {{storage,count},{asType,1}};
        descriptors = device->createDescriptorPoolUnique({{}, 1, rt ? 2u : 1u, sizes});
        set = device->allocateDescriptorSets({*descriptors, 1, &*bindings})[0];
        vk::PushConstantRange range(compute, 0, pushBytes);
        layout = device->createPipelineLayoutUnique({{}, 1, &*bindings, 1, &range});
    }

    void checkDispatch(uint count) const
    {
        if((count+63)/64 > physical.getProperties().limits.maxComputeWorkGroupCount[0])
            throw std::runtime_error("Image too large for a 1D compute dispatch");
    }

    void* allocate(size_t bytes, const void* src, vk::BufferUsageFlags usage)
    {
        buffers.push_back(device->createBufferUnique({{}, bytes, usage}));
        auto buf = *buffers.back();
        auto req = device->getBufferMemoryRequirements(buf);
        auto mem = physical.getMemoryProperties();
        auto flags = vk::MemoryPropertyFlagBits::eHostVisible | vk::MemoryPropertyFlagBits::eHostCoherent;
        uint i = 0;
        for(; i < mem.memoryTypeCount; ++i)
            if((req.memoryTypeBits & (1u << i)) && (mem.memoryTypes[i].propertyFlags & flags) == flags) break;
        if(i == mem.memoryTypeCount) throw std::runtime_error("No coherent memory");
        vk::MemoryAllocateFlagsInfo flagsInfo(vk::MemoryAllocateFlagBits::eDeviceAddress);
        vk::MemoryAllocateInfo info(req.size,i);
        if(usage & vk::BufferUsageFlagBits::eShaderDeviceAddress) info.pNext = &flagsInfo;
        allocations.push_back(device->allocateMemoryUnique(info));
        auto allocation = *allocations.back();
        device->bindBufferMemory(buf, allocation, 0);
        void* ptr = device->mapMemory(allocation, 0, bytes);
        if(src) memcpy(ptr, src, bytes);
        else memset(ptr, 0, bytes);
        return ptr;
    }

    void* buffer(uint slot, size_t bytes, const void* src = nullptr, bool commands = false)
    {
        if(bytes > physical.getProperties().limits.maxStorageBufferRange)
            throw std::runtime_error("Buffer exceeds maxStorageBufferRange");
        vk::BufferUsageFlags usage = vk::BufferUsageFlagBits::eStorageBuffer;
        if(commands) usage |= vk::BufferUsageFlagBits::eIndirectBuffer;
        void* ptr = allocate(bytes,src,usage);
        if(commands) indirect = *buffers.back();
        vk::DescriptorBufferInfo info(*buffers.back(), 0, bytes);
        vk::WriteDescriptorSet write(set, slot, 0, 1, storage, nullptr, &info);
        device->updateDescriptorSets(write, {});
        return ptr;
    }

    template<class T> void upload(uint slot, const std::vector<T>& data)
    {
        buffer(slot, data.size()*sizeof(T), data.data());
    }

    void buildScene(const Mesh& mesh);
    vk::DeviceAddress buildAS(vk::AccelerationStructureTypeKHR type,
                              const vk::AccelerationStructureGeometryKHR& geometry, uint count);
    vk::DeviceAddress addressBuffer(size_t bytes, const void* data, vk::BufferUsageFlags usage);

    vk::Pipeline pipeline(const std::string& path)
    {
        std::ifstream file(path, std::ios::binary | std::ios::ate);
        if(!file || file.tellg() <= 0) throw std::runtime_error("Cannot load " + path);
        std::vector<uint> code(size_t(file.tellg())/4);
        file.seekg(0);
        if(!file.read((char*)code.data(), code.size()*4)) throw std::runtime_error(path);
        auto module = device->createShaderModuleUnique({{}, code.size()*4, code.data()});
        vk::PipelineShaderStageCreateInfo stage({}, compute, *module, "main");
        pipelines.push_back(device->createComputePipelineUnique({}, {{}, stage, *layout}).value);
        return *pipelines.back();
    }

    void begin()
    {
        cmd.begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
        cmd.bindDescriptorSets(vk::PipelineBindPoint::eCompute, *layout, 0, set, {});
    }

    template<class Params> void run(vk::Pipeline pipeline, const Params& params, uint count, uint bounce = 0)
    {
        cmd.bindPipeline(vk::PipelineBindPoint::eCompute, pipeline);
        cmd.pushConstants(*layout, compute, 0, sizeof(params), &params);
        if(bounce) cmd.dispatchIndirect(indirect,bounce*16);
        else cmd.dispatch((count+63)/64, 1, 1);
        auto stage = vk::PipelineStageFlagBits::eComputeShader;
        vk::MemoryBarrier barrier(vk::AccessFlagBits::eShaderWrite,
            vk::AccessFlagBits::eShaderRead | vk::AccessFlagBits::eShaderWrite | vk::AccessFlagBits::eIndirectCommandRead);
        cmd.pipelineBarrier(stage | vk::PipelineStageFlagBits::eDrawIndirect,
                            stage | vk::PipelineStageFlagBits::eDrawIndirect, {}, barrier, {}, {});
    }

    void finish()
    {
        vk::MemoryBarrier barrier(vk::AccessFlagBits::eShaderWrite, vk::AccessFlagBits::eHostRead);
        cmd.pipelineBarrier(vk::PipelineStageFlagBits::eComputeShader,
                            vk::PipelineStageFlagBits::eHost, {}, barrier, {}, {});
        cmd.end();
        vk::SubmitInfo submit(0, nullptr, nullptr, 1, &cmd);
        queue.submit(submit);
        queue.waitIdle();
    }
};
