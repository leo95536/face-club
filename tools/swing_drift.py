import json, math, sys
import numpy as np
r=json.load(open(sys.argv[1]))
Q=np.array(r['q']); H=np.array(r['h']); A=np.array(r['ax'])
t=Q[:,0]; q=Q[:,1:]
def ang(a,b): return 2*math.degrees(math.acos(min(1,abs(float(np.dot(a,b))))))
spd=np.array([0]+[ang(q[i-1],q[i])/max(t[i]-t[i-1],0.02) for i in range(1,len(q))])
# 1초 단위 요약
for s in range(0,int(t[-1])+1,2):
    m=(t>=s)&(t<s+2)
    if not m.any(): continue
    hm=(H[:,0]>=s)&(H[:,0]<s+2)
    h=H[hm][-1,1:] if hm.any() else [np.nan]*3
    am=(A[:,0]>=s)&(A[:,0]<s+2)
    a=A[am][-1,1:] if am.any() else [np.nan]*3
    print('%5.0fs 최대 %5.0f°/s 중간 %5.0f | open %7.1f loft %7.1f lie %7.1f | 축별 %7.0f %7.0f %7.0f'%(s,spd[m].max(),np.median(spd[m]),*h,*a))
