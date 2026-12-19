# SmallVCM on Vulkan

Run from the repository root on Linux. The GPU build uses C++17, OpenMP, Vulkan-Hpp, the Vulkan loader, Slang's shader compiler and SPIRV-Tools. The binary loads SPIR-V files from `build/`. Run `make` for the original CPU-only build or `make -j gpu` for a binary with both backends. Both targets write `./smallvcm`.

```sh
make -j gpu
./smallvcm -s 0 -a pt -i 32 --threads 1 -o build/cpu.pfm
./smallvcm --gpu -s 0 -a pt -i 32 -o build/gpu.pfm
./smallvcm --gpu -s 2 -a vcm -i 64 --mesh tests/pyramid.obj -o build/pyramid.bmp
python3 tools/torus.py > build/torus.obj
./smallvcm --gpu -s 2 -a vcm -i 96 --mesh build/torus.obj --material 2 -o build/mesh.bmp
```

All four original scenes support `el pt lt ppm bpm bpt vcm`. Use `--size N` for square resolution and `--seed N` for the initial random seed. The two backends sample independently. GPU timing covers iterations and framebuffer readback, excluding setup. The original OpenMP timer measures CPU time. Use an external wall clock with a consistent setup policy for benchmarks.

## OBJ geometry

Both backends accept one additional indexed OBJ mesh in Cornell box coordinates (Z up). Apply `--transform scale x y z` for uniform positive scale followed by translation. The box spans roughly ±1.28 on each axis. The loader accepts positive and negative position indices and fan-triangulates convex faces. It ignores texture coordinates, OBJ normals and MTL files. Face winding defines flat geometric normals. Select one existing material with `--material`: 2 glossy, 3 green, 4 red, 5 white (default), 6 mirror, 7 dielectric, 8 blue. Triangulate concave faces before import.

The CPU builds a median-split BVH with preorder escape indices. Both backends traverse this tree without a stack. The original analytic spheres and room triangles still use direct intersection tests. All light paths are traced on the GPU. Each path reserves at most nine 80-byte vertices at the default depth. The photon grid uses atomic linked lists with a separate reset pass. BPT, PPM, BPM and VCM require about 180 MiB for vertex storage at 512². Storage buffer limits, available coherent memory and the one-dimensional dispatch limit bound resolution. The host chooses the first non-CPU Vulkan device. Tested on Radeon 8060S with RADV. This experiment covers a single execution strategy without hardware ray queries or wavefront scheduling.

## Reproducing the checks

```sh
g++ -std=c++11 tests/mesh.cxx -o build/testmesh && ./build/testmesh
python3 tools/check.py --gpu
python3 tools/check.py --gpu --scenes 2 --mesh tests/pyramid.obj --size 128 --iterations 64
python3 tools/check.py --gpu --scenes 0 --mesh build/torus.obj
VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation VK_LAYER_ENABLES=VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT ./smallvcm --gpu --report --size 128 -i 4
```

The Python checks need NumPy. They save linear PFM images and signed difference arrays under `build/check`. The report command writes HTML and BMP files in the working directory. Check [agreement.csv](results/agreement.csv) for 24 built-in cases at the base port and six cases per additional mesh. The torus has 147,456 triangles. Mesh checks use material 5. The glossy example above illustrates a different material.

Two one-thread CPU runs use seeds 1234 and 9876. Vulkan uses 5678. All images must be finite with positive mean. The luminance tolerance is the larger of 3% of the first CPU mean and three times the absolute difference between CPU means. Compare the GPU mean with the average CPU mean. For both pixel RGB and an 8×8 grid of tile means, the first CPU to GPU RMSE must be at most twice the CPU to CPU RMSE. These are screening thresholds. They do not prove unbiasedness. The initial 96², 32-iteration check flagged scene 3 BPM (CPU 0.12835 and 0.130228, GPU 0.12079). We increased the sample budget for the full matrix and added the tile check. The original luminance and pixel criteria remained unchanged. At 192² and 128 iterations this case measured 0.126643, 0.125114 and 0.126415 respectively.

## Measuring code changes

```sh
python3 tools/loc.py a13690f 3967608
python3 tools/loc.py 3967608 ad9f0bb
python3 tools/loc.py a13690f ad9f0bb
python3 tools/report.py
```

[History](results/history.csv) gives consecutive commit deltas. [The LaTeX table](results/smallvcm_independent.tex) compares snapshots directly using cloc 1.98 with Slang counted as HLSL. The renderer total includes the CPU CLI changes, hand-written shaders and Vulkan host code. Build rules, separate EL files, tools and test code have their own rows outside this total. The count excludes documentation, OBJ data, generated files and dependencies. The local original measures 4,005 lines without eyelight.hxx. The previous supplementary table reports 4,002. The difference is unresolved. Use the same tool version and source revision when comparing counts.

The original-to-base diff is 852 changed lines. Mesh support adds 278 changes (275 written and three removed). Direct comparison of the original and the final renderer gives 1,121 changes. The per-commit totals include rework and depend on commit granularity. LOC measures code volume, without capturing all debugging time. The agent read the paper's description of previous ports during planning. No translator, other ports, generated shaders or verification assets from those ports were used.
