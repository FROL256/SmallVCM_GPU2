"""Reproduce the CPU vs Vulkan screening checks for A1, A2, A3 and C."""
import argparse
import csv
from pathlib import Path
import subprocess as sp
import sys
import numpy as np

parser = argparse.ArgumentParser()
parser.add_argument('--reuse-cpu', action='store_true')
args = parser.parse_args()
out = Path('build')
out.mkdir(exist_ok=True)
modes = {'mega-sw':['--gpu'], 'mega-rt':['--rt'], 'wave-sw':['--wavefront'],
         'wave-rt':['--wavefront','--rt']}
cases = {'A1':['--scenes','2','--roughness','0.6'],
         'A2':['--scenes','2','--spot','40'],
         'C':['--algorithms','pt','--persistent']}
with (out/'maintenance.csv').open('w') as f:
    w = csv.writer(f,lineterminator='\n')
    w.writerow('feature variant scene algorithm cpuY cpu2Y cpuRMSE gpuY gpuRMSE tileCPU tileGPU status'.split())
    for test,options in cases.items():
        for variant,flags in modes.items():
            if test=='C' and '--wavefront' in flags:
                continue
            cmd = [sys.executable,'tools/check.py',*options,*flags]
            if args.reuse_cpu or variant!='mega-sw':
                cmd.append('--reuse-cpu')
            data = sp.check_output(cmd,text=True).splitlines()[1:]
            assert len(data)==(4 if test=='C' else 6)
            for row in data:
                w.writerow([test,variant,*row.split()[:10]])
            f.flush()

def render(flags,alg,options):
    beauty = out/'beauty.pfm'
    normals = out/'normals.pfm'
    normals.unlink(missing_ok=True)
    sp.run(['./smallvcm','-a',alg,'--threads','1','-s','2','--size','127','-i','4',
            *flags,*options,'-o',str(beauty),'--normals',str(normals)],check=True,stdout=sp.DEVNULL)
    with normals.open('rb') as f:
        assert [f.readline() for _ in range(3)] == [b'PF\n',b'127 127\n',b'-1\n']
        n = np.fromfile(f,'<f4').reshape(127,127,3)
    assert np.isfinite(n).all() and np.isfinite(np.fromfile(beauty,'<f4',offset=14)).all()
    return n

with (out/'normals.csv').open('w') as f:
    w = csv.writer(f,lineterminator='\n')
    w.writerow(['model','variant','algorithm','rmse','max_abs'])
    for model,options in [('room',[]),('pyramid',['--mesh','tests/pyramid.obj'])]:
        ref = render([],'pt',options)
        assert np.max(np.abs(ref))>.9
        for variant,flags in modes.items():
            for alg in 'pt lt ppm bpm bpt vcm'.split():
                error = render(flags,alg,options)-ref
                rmse = np.sqrt(np.mean(error**2))
                w.writerow([model,variant,alg,rmse,np.max(np.abs(error))])
                assert rmse < 1e-4, (model,variant,alg,rmse)
