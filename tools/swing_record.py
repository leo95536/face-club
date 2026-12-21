"""보정은 건드리지 않고 헤드 쿼터니언·각도·정지 상태를 그대로 기록 (스윙 분석용). 실행: swing_record.py <초> <out.json>"""
import asyncio, struct, sys, time, json, math
from bleak import BleakScanner, BleakClient
B='19b1000%d-e8f2-537e-4f6c-d104768a1214'; SVC=B%0
async def main():
    dur=float(sys.argv[1]); out=sys.argv[2]
    dev=None; tw=time.time()
    while not dev and time.time()-tw<300:
        dev=await BleakScanner.find_device_by_filter(lambda d,ad: d.name=='FaceClub' or SVC in [u.lower() for u in ad.service_uuids], timeout=15)
    print('# 보드 찾음' if dev else '# 5분 동안 못 찾음', flush=True)
    if not dev: print('# 광고 안 보임 (아이폰 앱이 연결 중이면 앱에서 연결 끊기)'); return
    rec={'q':[], 'h':[], 'sta':[], 'cal':[], 'ax':[]}
    async with BleakClient(dev,timeout=20) as c:
        t0=time.time()
        last=[None]
        def on_q(_,d):
            t=time.time()-t0; q=struct.unpack('<4f',d[:16]); rec['q'].append((t,)+q)
        def on_h(_,d): rec['h'].append((time.time()-t0,)+struct.unpack('<3f',d[:12]))
        def on_a(_,d): rec['ax'].append((time.time()-t0,)+struct.unpack('<3f',d[:12]))
        def on_s(_,d):
            t=time.time()-t0; rec['sta'].append((t,d[0])); print('%6.1fs %s'%(t,'정지' if d[0]==1 else '움직임'), flush=True)
        def on_c(_,d):
            t=time.time()-t0; rec['cal'].append((t,d[0],d[1])); print('%6.1fs 보정 상태 %d / 0x%02x'%(t,d[0],d[1]), flush=True)
        for k,f in [(4,on_q),(5,on_h),(2,on_s),(6,on_c),(1,on_a)]: await c.start_notify(B%k,f)
        try:
            cs=await c.read_gatt_char(B%6); rec['cal0']=list(cs); print('# 보정 상태', cs[0], '0x%02x'%cs[1], flush=True)
        except Exception as e: print('# 보정 상태 읽기 실패', e)
        print('# 기록 시작', flush=True)
        await asyncio.sleep(dur)
    json.dump(rec, open(out,'w'))
    print('# 끝: 쿼터니언 %d개, 각도 %d개'%(len(rec['q']),len(rec['h'])))
asyncio.run(main())
