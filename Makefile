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
gpu: build/preview.spv
	g++ -o smallvcm src/smallvcm.cxx -O3 -std=c++17 -fopenmp -DUSE_VULKAN -lvulkan

build/%.spv: gpu/%.slang $(wildcard gpu/*.slang)
	mkdir -p build
	slangc $< -target spirv -profile spirv_1_5 -entry main -o $@
	spirv-val --target-env vulkan1.2 $@
