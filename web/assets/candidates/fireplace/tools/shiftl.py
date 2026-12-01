"""shiftl.py in.png out.png: move the opening (x 44..78, face rows v 23..60) 6 px left along the front;
the strip it leaves on the right takes the stone 12 px to its right."""
import sys, zlib, struct; sys.path.insert(0, '/private/tmp/claude-502/-Users-dkkribac/293c8f9b-6823-4f67-98dd-e42065dd252a/scratchpad/fire'); from zoom import read
def write(p, w, h, px):
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    raw=b''.join(b'\x00'+bytes(v for q in r for v in q) for r in px)
    open(p,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,6,0,0,0))+ch(b'IDAT',zlib.compress(raw,9))+ch(b'IEND',b''))
w,h,P=read(sys.argv[1]); N=[r[:] for r in P]
U0,U1,V0,V1,DU=44,78,23,60,6
def v(x,y): return y-x//2
for y in range(h):
    for x in range(U0-DU,U1+1):
        if not V0<=v(x,y)<=V1: continue
        if x<=U1-DU: sx,sy=x+DU,y+DU//2
        else: sx,sy=x+12,y+6
        if 0<=sx<w and 0<=sy<h: N[y][x]=P[sy][sx]
write(sys.argv[2],w,h,N)
