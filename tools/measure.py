"""Regenerate the LOC and performance summaries used in results/independent.tex."""
import collections
import csv
from pathlib import Path
import statistics as stats
import subprocess as sp
import sys

out = Path('results')
steps = [('no-OBJ','a13690f','4466fae'), ('A1','a633a9c','06e64d2'),
         ('A2','06e64d2','bee23ee'), ('A3','bee23ee','3eab09c'), ('C','3eab09c','10cd96e')]
with (out/'maintenance-loc.csv').open('w') as f:
    w = csv.writer(f,lineterminator='\n')
    w.writerow('task from to part original final modified added removed changed written'.split())
    for task,start,end in steps:
        data = sp.check_output([sys.executable,'tools/loc.py',start,end,'--by-backend'],text=True)
        for line in data.splitlines()[4:]:
            name,*cols = line.split()
            if name in ('Renderer','CPU+CLI','GPU','Build'):
                w.writerow([task,start,end,name,*cols])

times = collections.defaultdict(list)
variants = ['mega-sw','mega-rt','wave-sw','wave-rt']
with (out/'benchmark.csv').open() as f:
    for row in csv.DictReader(f):
        times[row['scene'],row['algorithm'],row['variant']].append(float(row['ms_per_iteration']))
assert len(times)==120 and all(len(v)==5 and min(v)>0 for v in times.values())
medians = {k:stats.median(v) for k,v in times.items()}
with (out/'timings.csv').open('w') as f:
    w = csv.writer(f,lineterminator='\n')
    w.writerow(['scene','algorithm',*variants])
    for s,a in sorted(set((s,a) for s,a,v in times)):
        w.writerow([s,a,*[medians[s,a,v] for v in variants]])
    for label,subset in [('Cornell','0123'),('Torus','T'),('All','0123T')]:
        geo = [stats.geometric_mean(t for (s,a,v),t in medians.items()
                                    if s in subset and v==variant) for variant in variants]
        w.writerow([label,'geomean',*geo])
        print(label,*[round(x,4) for x in geo])
