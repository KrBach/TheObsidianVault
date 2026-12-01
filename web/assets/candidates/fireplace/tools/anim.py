"""anim.py base.png outdir: fireplace frames from the flame animation (anim/dl/f1..f6, a 40x40 crop),
with the back wall lit by the fire (stepped, dithered, pulsing with the flame), ornaments, cells and masks."""
import sys, zlib, struct, subprocess, os, math
S='/private/tmp/claude-502/-Users-dkkribac/293c8f9b-6823-4f67-98dd-e42065dd252a/scratchpad/fire'; sys.path.insert(0,S); from zoom import read
def write(p, w, h, px):
    def ch(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
    raw=b''.join(b'\x00'+bytes(v for q in r for v in q) for r in px)
    open(p,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,6,0,0,0))+ch(b'IDAT',zlib.compress(raw,9))+ch(b'IEND',b''))
base,outdir=sys.argv[1],sys.argv[2]; FIRE_DX=int(sys.argv[3]) if len(sys.argv)>3 else 0; os.makedirs(outdir,exist_ok=True)
W,H,B=read(base); X0,Y0=38,47; DARK=(26,15,10)
def cls(q):
    if not q[3]: return ' '
    return 'F' if q[0]>180 and q[2]<120 else '#' if sum(q[:3])<90 else 'b' if q[0]>q[2]+30 else '.'
start=next((x,y) for y in range(60,70) for x in range(X0+4,X0+30) if cls(B[y][x])=='F')
seen={start}; st=[start]
while st:
    x,y=st.pop()
    for nx,ny in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
        if (nx,ny) not in seen and X0<=nx<X0+40 and Y0<=ny<Y0+40 and cls(B[ny][nx]) in 'F#b':
            seen.add((nx,ny)); st.append((nx,ny))
LEVELS=[DARK,(58,26,14),(96,40,16),(140,58,18),(186,80,22)]
BAYER=[[0,2],[3,1]]
# grey ash specks on the logs and in the opening belong to the fire area too (else they stay behind)
for _ in range(3):
    add=set()
    for y in range(Y0,Y0+40):
        for x in range(X0,X0+40):
            q=B[y][x]
            if (x,y) in seen or not q[3] or not (max(q[:3])-min(q[:3])<28 or sum(q[:3])<130): continue  # grey ash, or a stray dark pixel
            n=sum((x+dx,y+dy) in seen for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)))
            if n>=2: add.add((x,y))
    seen|=add
names={'w':'fireplace_side','mid':'fireplace','e':'fireplace_side_e'}
fire_counts=[]
frames=[]
for i in range(7):
    P=[r[:] for r in B]
    if i:
        _,_,F=read(f'{S}/anim/dl/f{i}.png')
        for x,y in seen:
            q=F[y-Y0][x-X0]
            if q[3]: P[y][x]=q
    # the fire (flames, logs, embers) slides FIRE_DX px sideways inside the opening, y unchanged, so it
    # sits deeper in; what would land on the arch is hidden by it
    def grey(q): return max(q[:3])-min(q[:3])<28 and sum(q[:3])>150  # stone-coloured specks the animation left
    layer={(x,y):P[y][x] for x,y in seen if cls(P[y][x])!='#' and P[y][x][3] and not grey(P[y][x]) and sum(P[y][x][:3])>=130}
    for x,y in seen: P[y][x]=DARK+(255,)
    for (x,y),q in layer.items():
        if (x+FIRE_DX,y) in seen: P[y][x+FIRE_DX]=q
    fire=[(x,y) for x,y in seen if cls(P[y][x])=='F']
    frames.append((P,fire))
allfire=[p for _,f in frames for p in f]
CX=sum(x for x,_ in allfire)/len(allfire); CY=sum(y for _,y in allfire)/len(allfire)
DROP=[0,1,0,1,0,2,1]  # whole shades the back wall dims by, per frame: it breathes, the pattern stays put
def shade(x,y):
    d=math.hypot(x-CX,(y-CY)*1.3)
    return int(max(0.0,1-d/19)*4.6 + BAYER[y%2][x%2]/4.0 - 0.3)
for i,(P,fire) in enumerate(frames):
    for x,y in seen:
        if P[y][x][:3]!=DARK: continue
        k=shade(x,y)
        if k>0: k=max(1,k-DROP[i])
        P[y][x]=LEVELS[max(0,min(4,k))]+(255,)
    full=f'{S}/anim/full{i}.png'; write(full,W,H,P)
    subprocess.run([sys.executable,f'{S}/mantel.py',full,'ornaments1.png',f'{S}/anim/m{i}.png'],check=True,capture_output=True)
    suffix='' if i==0 else f'_f{i}'
    for c,n in names.items():
        os.replace(f'{S}/anim/m{i}_cell_{c}.png', f'{outdir}/{n}{suffix}.png')
        g=f'{S}/anim/m{i}_cell_{c}_glow.png'
        if os.path.exists(g): os.replace(g, f'{outdir}/{n}{suffix}_glow.png')
    os.replace(f'{S}/anim/m{i}.png', f'{S}/anim/m{i}_full.png')
