"""Measure committed snapshots, including new Slang files. Run at repository root."""
import json
from pathlib import Path
import subprocess as sp
import sys
import tempfile

def group(path):
    name = Path(path).stem
    if path == 'Makefile':
        return 'Build'
    if path.startswith('tests/'):
        return 'Tests'
    if path.startswith('tools/'):
        return 'Tools'
    if name in ('eyelight', 'preview'):
        return 'EL'
    if '--by-backend' in sys.argv:
        return 'CPU+CLI' if path.startswith('src/') else 'GPU'
    if name in ('pathtracer', 'pt'):
        return 'PT'
    if name in ('vertexcm', 'hashgrid', 'vcm', 'lightpath', 'merge', 'reset'):
        return 'VertexCM'
    if name in ('smallvcm', 'config', 'framebuffer', 'html_writer'):
        return 'Host'
    if name in ('vulkan', 'dispatch', 'rayquery'):
        return 'Vulkan'
    return 'Shared'

def snapshot(ref, root):
    sha = sp.check_output(['git', 'rev-parse', '--verify', ref+'^{commit}'], text=True).strip()
    print(sha)
    files = sp.check_output(['git', 'ls-tree', '-r', '--name-only', sha, '--',
                             'src', 'gpu', 'tools', 'tests', 'Makefile'], text=True)
    for name in files.splitlines():
        dest = root / group(name) / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(sp.check_output(['git', 'show', sha+':'+name]))

def count(left, right):
    cmd = ['cloc', '--quiet', '--json', '--skip-uniqueness', '--force-lang=HLSL,slang']
    if not left.exists() or not right.exists():
        n = json.loads(sp.check_output(cmd+[left if left.exists() else right]))['SUM']['code']
        return [n,0,0,0,n,n,0] if left.exists() else [0,n,0,n,0,n,n]
    stats = json.loads(sp.check_output(cmd+['--diff', left, right]))['SUM']
    s,m,a,d = (stats[key]['code'] for key in ('same','modified','added','removed'))
    return [s+m+d,s+m+a,m,a,d,m+a+d,m+a]

with tempfile.TemporaryDirectory() as tmp:
    left, right = Path(tmp)/'old', Path(tmp)/'new'
    snapshot(sys.argv[1] if len(sys.argv)>1 else 'a13690f', left)
    snapshot(sys.argv[2] if len(sys.argv)>2 else 'HEAD', right)
    print('cloc', sp.check_output(['cloc','--version'],text=True).strip())
    print('group original final modified added removed changed written')
    total = [0]*7
    for part in sorted({p.name for root in (left,right) for p in root.iterdir()}):
        row = count(left/part, right/part)
        print(part, *row)
        if part not in ('EL','Build','Tools','Tests'):
            total = [x+y for x,y in zip(total,row)]
    print('Renderer', *total)
