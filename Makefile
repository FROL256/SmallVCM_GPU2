# This is under MIT licence
# Also, I am not at all proud of this makefile, feel free to make better

all: 
	g++ -o smallvcm ./src/smallvcm.cxx -O3 -std=c++0x -fopenmp

old_rng:
	g++ -o smallvcm ./src/smallvcm.cxx -O3 -fopenmp -DLEGACY_RNG

clean:
	rm smallvcm

unreport:
	rm *.bmp index.html

.PHONY: gpu
passes = persistent preview normals pt lightpath vertexcm reset intersect wave-pt wave-lightpath wave-vertexcm
gpu: $(passes:%=build/%.spv) $(passes:%=build/rt-%.spv)
gpu: build/host
	cp build/host smallvcm

build/host: $(wildcard src/* gpu/*.hxx)
	mkdir -p build
	g++ -o $@ src/smallvcm.cxx -O3 -std=c++17 -fopenmp -DUSE_VULKAN -lvulkan

# All targets use the same compiler options except traversal and scheduling.
$(passes:%=build/%.spv) $(passes:%=build/rt-%.spv): $(wildcard gpu/*.slang)
	mkdir -p build
	slangc gpu/$(subst wave-,,$(subst rt-,,$(basename $(@F)))).slang \
	    $(if $(findstring rt-,$@),-DRAY_QUERY -capability spvRayQueryKHR) \
	    $(if $(findstring wave-,$@),-DWAVEFRONT) \
	    -target spirv -profile spirv_1_5 -entry main -o $@
	spirv-val --target-env vulkan1.2 $@
