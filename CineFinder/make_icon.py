#!/usr/bin/env python3
"""Generate the CineFinder cinematic app icon as a 1024px RGBA PNG."""
import math, os, struct, sys, zlib
S = 1024
out = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)

def clamp(v): return max(0, min(255, int(v)))
def mix(a, b, t): return a + (b-a)*t
rows=[]
cx=cy=S/2
for y in range(S):
    row=bytearray()
    for x in range(S):
        # Midnight-indigo background with a soft violet/cyan cinematic glow.
        dx=(x-cx)/S; dy=(y-cy)/S
        glow=max(0,1-math.sqrt((dx*1.25)**2+(dy*1.25)**2))**2
        t=(x+y)/(2*S)
        r=mix(7,22,t)+38*glow
        g=mix(10,17,t)+24*glow
        b=mix(28,66,t)+100*glow
        # Rounded-square inset border and subtle lens rings.
        d=math.hypot(x-cx,y-cy)
        if abs(d-414)<5:
            r,g,b=mix(r,130,.72),mix(g,112,.72),mix(b,255,.72)
        if abs(d-355)<3:
            r,g,b=mix(r,90,.32),mix(g,105,.32),mix(b,205,.32)
        # Film sprocket marks around the lens ring.
        angle=math.atan2(y-cy,x-cx)
        segment=(angle+math.pi)/(2*math.pi)*24
        if abs(d-414)<17 and abs(segment-round(segment))<.17:
            r,g,b=9,11,30
        # A soft-edged, luminous play glyph.
        px=x-(cx+12); py=y-cy
        if -150 <= px <= 190:
            edge=190*(1-(px+150)/340)
            if abs(py)<=edge:
                alpha=min(1,(edge-abs(py))/5+.5)
                q=(px+150)/340
                pr=mix(255,165,q); pg=mix(255,190,q); pb=255
                r,g,b=mix(r,pr,alpha),mix(g,pg,alpha),mix(b,pb,alpha)
        row.extend((clamp(r),clamp(g),clamp(b),255))
    rows.append(b"\x00"+bytes(row))
def chunk(tag,data):
    body=struct.pack(">I",len(data))+tag+data
    return body+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
png=b"\x89PNG\r\n\x1a\n"
png+=chunk(b"IHDR",struct.pack(">IIBBBBB",S,S,8,6,0,0,0))
png+=chunk(b"IDAT",zlib.compress(b"".join(rows),7))
png+=chunk(b"IEND",b"")
with open(out,"wb") as f: f.write(png)
print("wrote",out,len(png))
