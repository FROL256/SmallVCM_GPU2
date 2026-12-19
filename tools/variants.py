"""Run four Vulkan variants against identical CPU images and export the screening metrics."""
import argparse
import csv
from pathlib import Path
import subprocess as sp
import sys

parser = argparse.ArgumentParser()
parser.add_argument('--reuse-cpu', action='store_true', help='Only for an unchanged CPU binary and inputs')
args = parser.parse_args()
out = Path('build')
out.mkdir(exist_ok=True)
with (out/'torus.obj').open('w') as f:
    sp.run([sys.executable,'tools/torus.py'], stdout=f, check=True)
cases = [('original',192,128,[]),
         ('pyramid',128,64,['--scenes','2','--mesh','tests/pyramid.obj']),
         ('torus',192,128,['--scenes','0','--mesh','build/torus.obj'])]
variants = [('mega-sw',[]), ('mega-rt',['--rt']), ('wave-sw',['--wavefront']),
            ('wave-rt',['--wavefront','--rt'])]
sha = sp.check_output(['git','rev-parse','--short','HEAD'],text=True).strip()
failed = []
with (out/'variants.csv').open('w') as f:
    writer = csv.writer(f,lineterminator='\n')
    writer.writerow('commit variant mesh size iterations scene algorithm cpuY cpu2Y cpuRMSE gpuY gpuRMSE tileCPU tileGPU status'.split())
    for mesh,size,it,options in cases:
        for name,flags in variants:
            cmd = [sys.executable,'tools/check.py','--gpu','--size',str(size),
                   '--iterations',str(it),*options,*flags]
            if args.reuse_cpu or name != 'mega-sw':
                cmd.append('--reuse-cpu')
            run = sp.run(cmd,stdout=sp.PIPE,text=True)
            data = run.stdout.splitlines()[1:]
            if len(data) != (24 if mesh=='original' else 6):
                raise RuntimeError(f'Incomplete run {name} {mesh}')
            for line in data:
                row = line.split()[:10]
                writer.writerow([sha,name,mesh,size,it,*row])
            if run.returncode:
                failed.append((mesh,name))
            f.flush()
            print(mesh,name,len(data),run.returncode,flush=True)
if failed:
    raise SystemExit(f'Review {failed}')
