"""mantel.py base.png orn.png out.png: set the ornaments on the mantel, then cut out.png into the three cells (+ glow masks)."""
import sys, zlib, struct; sys.path.insert(0, '/private/tmp/claude-502/-Users-dkkribac/293c8f9b-6823-4f67-98dd-e42065dd252a/scratchpad/fire'); from zoom import read
def write(p, w, h, px):
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    raw=b''.join(b'\x00'+bytes(v for q in r for v in q) for r in px)
    open(p,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,6,0,0,0))+ch(b'IDAT',zlib.compress(raw,9))+ch(b'IEND',b''))
base,orn,out=sys.argv[1:4]
W,H,P=read(base); w,h,O=read(orn)
PLATE=(203,206,208)
groups=[(3,13),(18,29),(34,43),(48,57),(63,74),(79,92)]   # cat, teapot, candlestick, candle, clock, plant
place={0:16, 1:30, 4:46, 3:60, 2:72, 5:86}                 # sprite group -> x centre on the mantel
def edge(x): return 21+(x-8)//2                            # first mantel-wood row at x
for gi,cx in place.items():
    a,b=groups[gi]
    pix=[(x,y) for y in range(h) for x in range(a,b+1) if O[y][x][3] and O[y][x][:3]!=PLATE]
    bot=max(y for x,y in pix); mid=(a+b)//2
    for x,y in pix:
        X=cx+x-mid; Y=edge(cx)-3-(bot-y)
        if 0<=X<W and 0<=Y<H: P[Y][X]=O[y][x]
write(out,W,H,P)
stem=out[:-4]
EMBER=set()
for name,i in (('w',0),('mid',1),('e',2)):
    cx,cy=32*i,16*i
    cell=[[P[cy+y][cx+x] if cy+y<H else (0,0,0,0) for x in range(64)] for y in range(66)]
    write(f'{stem}_cell_{name}.png',64,66,cell)
    GLOWC={(58,26,14),(96,40,16),(140,58,18),(186,80,22)}  # the back wall's firelight (anim.py)
    hot=[[(255,255,255,255) if q[3] and ((q[0]>=200 and q[1]>=70 and q[2]<=140 and q[0]-q[2]>90) or q[:3] in GLOWC) else (0,0,0,0) for q in r] for r in cell]
    n=sum(1 for r in hot for q in r if q[3])
    if n: write(f'{stem}_cell_{name}_glow.png',64,66,hot)
    print(name,'glow px',n)
