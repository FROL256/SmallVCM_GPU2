"""Measure synchronized iteration time of the pre-maintenance Vulkan port."""
import csv
import itertools
from pathlib import Path
import random
import re
import subprocess as sp
import sys
import tempfile

out = Path('build')
out.mkdir(exist_ok=True)
modes = {'mega-sw':['--gpu'], 'mega-rt':['--rt'], 'wave-sw':['--wavefront'],
         'wave-rt':['--wavefront','--rt']}
jobs = list(itertools.product('0123T', 'pt lt ppm bpm bpt vcm'.split(), modes))
randomizer = random.Random(1234)
with tempfile.TemporaryDirectory(dir=out) as name:
    root = Path(name)
    archive = sp.check_output(['git','archive','93272cf','Makefile','src','gpu','tools/torus.py'])
    sp.run(['tar','xf','-'],cwd=root,input=archive,check=True)
    header = root/'gpu/dispatch.hxx'
    code = header.read_text().replace('++p.iteration;', '''++p.iteration;
        if(p.iteration == 2) start = Clock::now();''')
    code = code.replace('if(iterations) *iterations', '''printf("loop_ms=%.8f ",1000.0*elapsed()/(p.iteration-2));
    if(iterations) *iterations''')
    header.write_text(code)
    sp.run(['make','-j4','gpu'],cwd=root,check=True)
    with (root/'torus.obj').open('w') as f:
        sp.run([sys.executable,'tools/torus.py'],cwd=root,stdout=f,check=True)
    with (out/'benchmark.csv').open('w') as f:
        w = csv.writer(f,lineterminator='\n')
        w.writerow(['round','scene','algorithm','variant','ms_per_iteration'])
        for trial in range(1,6):
            randomizer.shuffle(jobs)
            for scene,alg,variant in jobs:
                cmd = ['./smallvcm',*modes[variant],'-a',alg,'--size','256','-i','18','-o','test.pfm']
                cmd.extend(['--mesh','torus.obj','-s','0'] if scene=='T' else ['-s',scene])
                run = sp.run(cmd,cwd=root,check=True,text=True,capture_output=True)
                w.writerow([trial,scene,alg,variant,re.search(r'loop_ms=([.0-9]+)',run.stdout)[1]])
                f.flush()
            print('Finished round',trial,flush=True)
