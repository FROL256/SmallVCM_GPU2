"""Generate a closed z-up test mesh with 147456 triangles, no external assets."""
import math
import sys

n = int(sys.argv[1]) if len(sys.argv)>1 else 384
m = n//2
if m < 3:
    raise ValueError('Need at least six segments')
for i in range(n):
    u = math.tau*i/n
    for j in range(m):
        v = math.tau*j/m
        r = .38+.135*math.cos(v)
        print('v', r*math.cos(u), -.55-.135*math.sin(v), .4+r*math.sin(u))

def index(i,j):
    return 1+(i%n)*m+j%m

for i in range(n):
    for j in range(m):
        print('f',index(i,j),index(i+1,j),index(i+1,j+1),index(i,j+1))
