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

## Execution modes

| Options | Path execution | Triangle traversal |
|---|---|---|
| `--gpu` | Megakernel | Software BVH |
| `--rt` | Megakernel | Vulkan ray query |
| `--wavefront` | Wavefront | Software BVH |
| `--wavefront --rt` | Wavefront | Vulkan ray query |

Each GPU option enables Vulkan. All six algorithms use the selected schedule. The single-ray EL preview always uses one kernel. The software GPU path puts the room and imported triangles into one median-split BVH with preorder escape indices. The CPU reference still tests the room directly. The RT path builds a BLAS and a TLAS and requires Vulkan 1.2 with buffer device addresses, KHR acceleration structures, deferred host operations and ray queries. Spheres are analytic in all modes.

The megakernel loops over a full camera or light subpath. Wavefront generates paths and then runs separate intersection and shading kernels at each depth. Shading also handles visibility rays and queues surviving paths for the next depth. The GPU writes indirect dispatch counts. Each path keeps its original pixel ID, preserving the pairing of light and camera paths.

The photon grid uses atomic linked lists with a separate reset pass. BPT, PPM, BPM and VCM reserve nine 80-byte vertices per light path by default, about 180 MiB at 512². Wavefront adds 120 bytes per path plus dispatch counters. Storage buffer limits, coherent memory and the one-dimensional dispatch limit bound resolution. The host chooses the first non-CPU Vulkan device. Tested on Radeon 8060S with RADV.

## Reproducing the checks

```sh
g++ -std=c++11 tests/mesh.cxx -o build/testmesh && ./build/testmesh
python3 tools/check.py --gpu
python3 tools/variants.py
python3 tools/check.py --gpu --scenes 2 --mesh tests/pyramid.obj --size 128 --iterations 64
python3 tools/check.py --gpu --scenes 0 --mesh build/torus.obj
VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation VK_LAYER_ENABLES=VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT ./smallvcm --gpu --report --size 128 -i 4
```

The Python checks need NumPy. `tools/variants.py` generates the torus, renders two CPU references per case once and tests all four GPU modes. It writes `build/variants.csv`. Use `--reuse-cpu` only with unchanged reference inputs, seeds and CPU code. [The recorded matrix](results/variants.csv) covers 144 comparisons at 93272cf. The CPU images from the original screening were reused. The two CPU means and both CPU RMSE values match [the earlier records](results/agreement.csv) in every case. They save linear PFM images and signed difference arrays under `build/check`. The report command writes HTML and BMP files in the working directory. Check [agreement.csv](results/agreement.csv) for 24 built-in cases at the base port and six cases per additional mesh. The torus has 147,456 triangles. Mesh checks use material 5. The glossy example above illustrates a different material.

Two one-thread CPU runs use seeds 1234 and 9876. Vulkan uses 5678. All images must be finite with positive mean. The luminance tolerance is the larger of 3% of the first CPU mean and three times the absolute difference between CPU means. Compare the GPU mean with the average CPU mean. For both pixel RGB and an 8×8 grid of tile means, the first CPU to GPU RMSE must be at most twice the CPU to CPU RMSE. These are screening thresholds. They do not prove unbiasedness. The initial 96², 32-iteration check flagged scene 3 BPM (CPU 0.12835 and 0.130228, GPU 0.12079). We increased the sample budget for the full matrix and added the tile check. The original luminance and pixel criteria remained unchanged. At 192² and 128 iterations this case measured 0.126643, 0.125114 and 0.126415 respectively.

## Measuring code changes

```sh
python3 tools/loc.py a13690f 3967608
python3 tools/loc.py 3967608 ad9f0bb
python3 tools/loc.py a13690f ad9f0bb
python3 tools/loc.py a13690f 93272cf
python3 tools/report.py
pdflatex -halt-on-error -output-directory=build results/independent.tex
```

[History](results/history.csv) gives consecutive commit deltas. [The standalone report](results/independent.tex) compares snapshots directly using cloc 1.98 with Slang counted as HLSL. The renderer total includes the CPU CLI changes, hand-written shaders and Vulkan host code. Build rules, separate EL files, tools and test code have their own rows outside this total. The count excludes documentation, OBJ data, generated files and dependencies. The local original measures 4,005 lines without eyelight.hxx. The previous supplementary table reports 4,002. The difference is unresolved. Use the same tool version and source revision when comparing counts.

The original-to-base diff is 852 changed lines. Mesh support adds 278 changes (275 written and three removed). Direct comparison of the original and the first mesh renderer gives 1,121 changes. The four-variant snapshot 93272cf including meshes gives 1,368 changes relative to the original. Summing consecutive diffs gives 1,709 changes including repeated edits. The original development path added meshes first. Commit 4466fae on experiment/no-obj reconstructs the four-variant built-in-only scope. The per-commit totals include rework and depend on commit granularity. LOC measures code volume, without capturing all debugging time. The agent read the paper's description of previous ports during planning. No translator, other ports, generated shaders or verification assets from those ports were used.

## Maintenance and timing runs

The separate [LaTeX report](results/independent.tex) includes the proposed paper paragraph and the comparison tables. The paper repository is independent of these commands.

```sh
make -j4 gpu
./smallvcm -s 2 -a vcm --wavefront --rt --roughness 0.6 --spot 40 --normals build/normals.pfm -o build/beauty.pfm
./smallvcm --persistent --rt -a pt -i 16 -o build/persistent.pfm
python3 tools/maintenance.py
python3 tools/benchmark.py
python3 tools/measure.py
```

- A1 applies an Oren–Nayar roughness in radians to diffuse components. Zero retains Lambertian shading.
- A2 changes the scene 2 point light into a hard spotlight. The argument is its half-angle in degrees. Intensity inside the cone stays fixed.
- A3 writes signed world-space hit normals at pixel centers, with zero for misses. Use a separate PFM filename. This pass is independent of the beauty estimator.
- C selects a persistent PT megakernel with up to 4096 workers on either traversal backend. It cannot be combined with wavefront or report mode.

The maintenance script writes screening data under `build/`. Its optional `--reuse-cpu` flag requires matching cached reference images. The benchmark builds a temporary instrumented copy of 93272cf and writes `build/benchmark.csv`. The timing, maintenance, regression and no-OBJ records in `results/` are frozen snapshots. The measurement script reads the recorded benchmark and Git history to generate timing and LOC summaries. The no-OBJ branch retains all four built-in scene configurations. To repeat its checks, build 4466fae in a separate worktree and run `tools/check.py --gpu` with the four mode combinations in the table above. Use `python3 tools/loc.py a13690f 4466fae --by-backend` for its renderer diff.
