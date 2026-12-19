"""Generate independent CPU references before running the same matrix on Vulkan."""
import argparse
import pathlib
import subprocess
import time
import numpy as np

p = argparse.ArgumentParser()
p.add_argument('--binary', default='./smallvcm')
p.add_argument('--persistent', action='store_true')
p.add_argument('--wavefront', action='store_true')
p.add_argument('--rt', action='store_true')
p.add_argument('--reuse-cpu', action='store_true', help='Use existing reference files for identical inputs')
p.add_argument('--gpu', action='store_true')
p.add_argument('--size', default=192, type=int)
p.add_argument('--iterations', default=128, type=int)
p.add_argument('--algorithms', nargs='+', default='pt lt bpt ppm bpm vcm'.split())
p.add_argument('--scenes', nargs='+', default='0 1 2 3'.split())
p.add_argument('--mesh')
p.add_argument('--spot',type=float)
p.add_argument('--roughness',type=float)
args = p.parse_args()
root = pathlib.Path('build/check') / f'{args.size}x{args.iterations}' / (pathlib.Path(args.mesh).stem if args.mesh else 'original')
extra = []
for name in ['spot','roughness']:
    value = getattr(args,name)
    if value is not None:
        extra += ['--'+name,str(value)]
        root = root / f'{name}-{value}'
root.mkdir(parents=True, exist_ok=True)
variant = ('persistent' if args.persistent else 'wave' if args.wavefront else 'mega') + ('-rt' if args.rt else '-sw')
args.gpu = args.gpu or args.rt or args.wavefront or args.persistent

def render(label, seed):
    suffix = variant if label == 'gpu' else label
    dest = root / f'{scene}-{alg}-{suffix}.pfm'

    cmd = [args.binary, *extra, '-s', scene, '-a', alg, '--size', str(args.size),
           '-i', str(args.iterations), '--threads', '1', '--seed', str(seed), '-o', str(dest)]
    if label == 'gpu':
        cmd.append('--rt' if args.rt else '--gpu')
        if args.persistent:
            cmd.append('--persistent')
        if args.wavefront:
            cmd.append('--wavefront')
    if args.mesh:
        cmd.extend(['--mesh', args.mesh])
    start = time.monotonic()
    if label == 'gpu' or not args.reuse_cpu:
        dest.unlink(missing_ok=True)
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
        elapsed.append(time.monotonic() - start)
    else:
        elapsed.append('cached')
    with dest.open('rb') as f:
        assert f.readline() == b'PF\n'
        assert list(map(int, f.readline().split())) == [args.size]*2
        assert float(f.readline()) == -1
        data = np.fromfile(f, '<f4').reshape(args.size, args.size, 3).astype(float)
    if not np.isfinite(data).all() or data.mean() <= 0:
        raise ValueError(dest)
    return data

def luminance(a):
    return (a @ [0.2126, 0.7152, 0.0722]).mean()

def rmse(a, b):
    return np.sqrt(np.mean((a-b)**2))

# Screening thresholds for noisy images, not a statistical equivalence test.
failed = []
def tiles(a):
    # Compare local averages as well as individual noisy pixels.
    n = min(args.size, 8)
    return np.array([block.mean((0,1)) for row in np.array_split(a,n)
                     for block in np.array_split(row,n,axis=1)])

print('scene alg cpuY cpu2Y cpuRMSE', 'gpuY gpuRMSE tileCPU tileGPU status' if args.gpu else '',
      'cpuSec cpu2Sec', 'gpuSec' if args.gpu else '')
for scene in args.scenes:
    for alg in args.algorithms:
        elapsed = []
        a, b = render('a', 1234), render('b', 9876)
        y, z, noise = luminance(a), luminance(b), rmse(a, b)
        row = [scene, alg, y, z, noise]
        if args.gpu:
            g = render('gpu', 5678)
            err = rmse(a, g)
            ok = abs(luminance(g)-(y+z)/2) <= max(.03*y, 3*abs(y-z)) and err <= 2*noise
            local_cpu = rmse(tiles(a), tiles(b))
            local_gpu = rmse(tiles(a), tiles(g))
            ok = ok and local_gpu <= 2*local_cpu
            np.save(root / f'{scene}-{alg}-{variant}-delta.npy', g-(a+b)/2)
            row.extend([luminance(g), err, local_cpu, local_gpu, 'ok' if ok else 'review'])
            if not ok:
                failed.append((scene, alg))
        print(*[f'{x:.6g}' if isinstance(x, float) else x for x in row+elapsed], flush=True)
if failed:
    raise SystemExit(f'Review {failed}')
