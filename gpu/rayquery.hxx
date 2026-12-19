#pragma once
#include "vulkan.hxx"

vk::DeviceAddress Compute::addressBuffer(size_t bytes, const void* data, vk::BufferUsageFlags usage)
{
    allocate(bytes,data,usage | vk::BufferUsageFlagBits::eShaderDeviceAddress);
    return device->getBufferAddress({*buffers.back()});
}

vk::DeviceAddress Compute::buildAS(vk::AccelerationStructureTypeKHR type,
                                  const vk::AccelerationStructureGeometryKHR& geometry, uint count)
{
    vk::AccelerationStructureBuildGeometryInfoKHR info;
    info.setType(type).setGeometries(geometry).setFlags(vk::BuildAccelerationStructureFlagBitsKHR::ePreferFastTrace);
    auto sizes = device->getAccelerationStructureBuildSizesKHR(vk::AccelerationStructureBuildTypeKHR::eDevice,info,count);
    addressBuffer(sizes.accelerationStructureSize,nullptr,vk::BufferUsageFlagBits::eAccelerationStructureStorageKHR);
    vk::AccelerationStructureCreateInfoKHR create({},*buffers.back(),0,sizes.accelerationStructureSize,type);
    structures.push_back(device->createAccelerationStructureKHRUnique(create));
    info.dstAccelerationStructure = *structures.back();

    auto properties = physical.getProperties2<vk::PhysicalDeviceProperties2,
                                               vk::PhysicalDeviceAccelerationStructurePropertiesKHR>();
    vk::DeviceSize alignment = properties.get<vk::PhysicalDeviceAccelerationStructurePropertiesKHR>()
                                        .minAccelerationStructureScratchOffsetAlignment;
    auto scratch = addressBuffer(sizes.buildScratchSize+alignment-1,nullptr,vk::BufferUsageFlagBits::eStorageBuffer);
    info.scratchData.deviceAddress = (scratch+alignment-1) & ~(alignment-1);
    vk::AccelerationStructureBuildRangeInfoKHR range(count);
    const auto* ranges = &range;
    auto build = vk::PipelineStageFlagBits::eAccelerationStructureBuildKHR;
    cmd.buildAccelerationStructuresKHR(1,&info,&ranges);
    vk::MemoryBarrier barrier(vk::AccessFlagBits::eAccelerationStructureWriteKHR,
                              vk::AccessFlagBits::eAccelerationStructureReadKHR);
    cmd.pipelineBarrier(build,build | vk::PipelineStageFlagBits::eComputeShader,{},barrier,{},{});
    return device->getAccelerationStructureAddressKHR({*structures.back()});
}

void Compute::buildScene(const Mesh& mesh)
{
    auto input = vk::BufferUsageFlagBits::eAccelerationStructureBuildInputReadOnlyKHR;
    std::vector<uint> indices;
    indices.reserve(mesh.faces.size()*3);
    for(auto f : mesh.faces) indices.insert(indices.end(),{f.a,f.b,f.c});
    vk::AccelerationStructureGeometryTrianglesDataKHR triangles;
    triangles.vertexFormat = vk::Format::eR32G32B32Sfloat;
    triangles.vertexData.deviceAddress = addressBuffer(mesh.positions.size()*sizeof(Vec3f),mesh.positions.data(),input);
    triangles.vertexStride = sizeof(Vec3f);
    triangles.maxVertex = uint(mesh.positions.size()-1);
    triangles.indexType = vk::IndexType::eUint32;
    triangles.indexData.deviceAddress = addressBuffer(indices.size()*sizeof(uint),indices.data(),input);
    vk::AccelerationStructureGeometryKHR geometry(vk::GeometryTypeKHR::eTriangles,triangles,
                                                  vk::GeometryFlagBitsKHR::eOpaque);
    cmd.begin({vk::CommandBufferUsageFlagBits::eOneTimeSubmit});
    vk::AccelerationStructureInstanceKHR item;
    for(int i=0; i<3; ++i) item.transform.matrix[i][i] = 1;
    item.mask = 255;
    item.accelerationStructureReference = buildAS(vk::AccelerationStructureTypeKHR::eBottomLevel,
                                                 geometry,uint(mesh.faces.size()));
    vk::AccelerationStructureGeometryInstancesDataKHR instances;
    instances.data.deviceAddress = addressBuffer(sizeof(item),&item,input);
    geometry.setGeometryType(vk::GeometryTypeKHR::eInstances).setGeometry(instances);
    buildAS(vk::AccelerationStructureTypeKHR::eTopLevel,geometry,1);
    finish();

    vk::WriteDescriptorSetAccelerationStructureKHR handle(1,&*structures.back());
    vk::WriteDescriptorSet write(set,20,0,1,vk::DescriptorType::eAccelerationStructureKHR);
    write.pNext = &handle;
    device->updateDescriptorSets(write,{});
}
