"""앱 규칙으로 스윙을 나누고, 임팩트 근처 샘플마다: 직전 어드레스 기준 열림, 자세 차이, 샤프트 방향 차이"""
import json, math, sys
import numpy as np
r=json.load(open(sys.argv[1])); Q=np.array(r['q']); t=Q[:,0]; q=Q[:,1:]
def mul(a,b):
    aw,ax,ay,az=a; bw,bx,by,bz=b
    return np.array([aw*bw-ax*bx-ay*by-az*bz, aw*bx+ax*bw+ay*bz-az*by, aw*by-ax*bz+ay*bw+az*bx, aw*bz+ax*by-ay*bx+az*bw])
def conj(a): return np.array([a[0],-a[1],-a[2],-a[3]])
def ang(a,b): return 2*math.degrees(math.acos(min(1,abs(float(np.dot(a,b))))))
def rot(qq,v): return mul(mul(qq,np.array([0,*v])),conj(qq))[1:]
def twist(qr):
    w,x,y,z=qr
    if w<0: w,x=-w,-x
    return 2*math.degrees(math.atan2(x,w))
DT=0.05; segs=[]; recent=[]; rec=None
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
    if quiet>=0.5 or (imp is not None and (len(rec)-1-imp)*DT>=0.8) or len(rec)*DT>6:
        if imp is not None: segs.append(rec)
        rec=None
for n,s in enumerate(segs):
    a=q[s[0]]; dist=[ang(a,q[j]) for j in s]
    iFar=next(k for k,d in enumerate(dist) if d>=120)
    ki=min(range(iFar,len(s)-1),key=lambda k:dist[k])
    print('스윙 %d (%.1fs)'%(n+1,t[s[ki]]))
    for k in range(ki-2,ki+3):
        if 0<=k<len(s):
            rel=mul(conj(a),q[s[k]]); sh=math.degrees(math.acos(max(-1,min(1,rot(rel,[1,0,0])[0]))))
            sp=ang(q[s[k-1]],q[s[k]])/DT if k>0 else 0
            print('   %s 열림 %6.1f | 자세 차이 %5.1f° | 샤프트 방향 차이 %5.1f° | 속도 %4.0f°/s'%('▶' if k==ki else ' ',twist(rel),dist[k],sh,sp))
