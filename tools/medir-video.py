# Mide el ancho y alto de la forma negra del notch en cada cuadro de un video.
# Uso: ffprobe -v error -select_streams v -show_entries frame=pts_time -of csv=p=0 VIDEO > pts.txt
#      python3 -I tools/medir-video.py VIDEO pts.txt salida.csv
# Ajustar W/H y el recorte (X0, X1, Y1) al tamaño del video.

import numpy as np, subprocess, sys
vid, ptsf, out = sys.argv[1:4]
W,H=1398,804; X0,X1,Y1=100,1300,560
pts=[float(l.strip().rstrip(',')) for l in open(ptsf) if l.strip()]
p=subprocess.Popen(['ffmpeg','-v','error','-i',vid,'-fps_mode','passthrough','-vf',f'crop={X1-X0}:{Y1}:{X0}:0','-f','rawvideo','-pix_fmt','rgb24','-'],stdout=subprocess.PIPE)
fs=(X1-X0)*Y1*3; rows=[]; i=0
while True:
    b=p.stdout.read(fs)
    if len(b)<fs: break
    a=np.frombuffer(b,np.uint8).reshape(Y1,X1-X0,3).max(axis=2)
    blk=a<=12
    cnt=blk.sum(axis=1)
    ys=np.where(cnt>=40)[0]
    h=int(ys.max())+1 if len(ys) else 0
    def width(y):
        xs=np.where(blk[y])[0]
        return (int(xs.min())+X0,int(xs.max())+X0) if len(xs) else (0,0)
    l,r=width(40)
    rows.append((pts[i] if i<len(pts) else None,h,l,r,r-l))
    i+=1
with open(out,'w') as f:
    f.write('t,h,left,right,w\n')
    for t,h,l,r,w in rows: f.write(f'{t:.4f},{h},{l},{r},{w}\n')
print(i,'frames')
