#!/usr/bin/env python3
"""ble_read.py - FaceClub 보드에 블루투스로 붙어 정해진 시간만 각도·상태·배터리를 읽고 끝남
사용법: python3 ble_read.py [초(기본15)]   (USB 없이 배터리로 켠 보드 확인용)
준비: python3 -m venv ~/.faceclub-ble && ~/.faceclub-ble/bin/pip install bleak
      → ~/.faceclub-ble/bin/python ble_read.py 30
주의: 맥이 연결하는 동안 아이폰은 연결 못 함. 끝나면 자동으로 끊음.
"""
import asyncio, struct, sys, time
from bleak import BleakScanner, BleakClient

SVC = '19b10000-e8f2-537e-4f6c-d104768a1214'
ANG = '19b10001-e8f2-537e-4f6c-d104768a1214'
STA = '19b10002-e8f2-537e-4f6c-d104768a1214'
BAT = '19b10003-e8f2-537e-4f6c-d104768a1214'

async def main():
    dur = float(sys.argv[1]) if len(sys.argv) > 1 else 15
    print('# 찾는 중 (10초)')
    dev = await BleakScanner.find_device_by_filter(
        lambda d, ad: (d.name == 'FaceClub') or (SVC in [u.lower() for u in ad.service_uuids]),
        timeout=10)
    if not dev:
        print('# FaceClub을 못 찾음 (보드 꺼짐·절전, 또는 다른 기기에 연결 중)')
        return
    print('# 찾음:', dev.name, dev.address)
    t0 = time.time()
    last = {'print': 0}
    st = {'v': None}

    def on_ang(_, data):
        x, y, z = struct.unpack('<3f', data[:12])
        now = time.time()
        if now - last['print'] >= 0.5:
            last['print'] = now
            s = {1: '정지', 0: '이동'}.get(st['v'], '?')
            print(f'{now - t0:5.1f}s  각도 {x:7.1f} / {y:7.1f} / {z:7.1f}  {s}')

    def on_sta(_, data):
        st['v'] = data[0]

    async with BleakClient(dev, timeout=15) as c:
        print('# 연결됨')
        try:
            b = await c.read_gatt_char(BAT)
            print(f'# 배터리 {struct.unpack("<f", b[:4])[0]:.2f}V')
        except Exception as e:
            print('# 배터리 읽기 실패', e)
        try:
            st['v'] = (await c.read_gatt_char(STA))[0]
        except Exception:
            pass
        await c.start_notify(STA, on_sta)
        await c.start_notify(ANG, on_ang)
        await asyncio.sleep(dur)
        try:
            b = await c.read_gatt_char(BAT)
            print(f'# 배터리 {struct.unpack("<f", b[:4])[0]:.2f}V')
        except Exception:
            pass
    print('# 연결 끊음')

asyncio.run(main())
