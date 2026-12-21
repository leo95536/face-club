"""새 규칙: 어드레스에서 120° 넘게 멀어졌다가 빠르게(초당 200°+) 45° 안으로 돌아오면 임팩트. 임팩트 0.8초 뒤 끝. 임팩트 없으면 버림"""
import json, math, sys
import numpy as np
r=json.load(open(sys.argv[1]))
Q=np.array(r['q']); t=Q[:,0]; q=Q[:,1:]
def ang(a,b): return 2*math.degrees(math.acos(min(1,abs(float(np.dot(a,b))))))
DT=0.05
out=[]; recent=[]; rec=None
for i in range(len(q)):
    prev=recent[-1] if recent else None
    recent.append(i); recent=recent[-20:]
    if prev is None: continue
    spd=ang(q[prev],q[i])/DT
    if rec is None:
        if spd>2500: recent=[i]; continue
        if spd<80: continue
        k=len(recent)-2
        while k>0 and ang(q[recent[k-1]],q[recent[k]])/DT>=10: k-=1
        rec=recent[k:]; quiet=0; far=0; imp=None; continue
    rec.append(i); quiet=quiet+DT if spd<30 else 0
    d=ang(q[rec[0]],q[i]); far=max(far,d)
    if imp is None and far>=120 and d<=60 and spd>=200: imp=len(rec)-1
    end = quiet>=0.5 or (imp is not None and (len(rec)-1-imp)*DT>=0.8) or len(rec)*DT>6
    if end:
        out.append((rec,imp,far)); rec=None
for n,(s,imp,far) in enumerate(out):
    print('%2d %6.1f~%6.1fs 샘플%3d 최대거리 %4.0f° → %s'%(n+1,t[s[0]],t[s[-1]],len(s),far,
          '스윙 (임팩트 %.2fs, 어드레스와 %.0f°)'%(t[s[imp]],ang(q[s[0]],q[s[imp]])) if imp is not None else '버림'))
