#!/usr/bin/env python3
"""XIAO 시리얼을 정해진 시간만 읽고 끝나는 스크립트 (절대 멈춰 있지 않음).

사용법:
  python3 serial_read.py [포트] [읽을 초] [보낼 명령]
예:
  python3 serial_read.py /dev/cu.usbmodem101 10 3
  python3 serial_read.py /dev/cu.usbmodem101 15 z
명령을 안 보내려면 세 번째 값에 "" 를 준다.
"""
import sys
import time

try:
    import serial  # pyserial
except ImportError:
    print("pyserial이 없습니다: python3 -m pip install --user pyserial", file=sys.stderr)
    sys.exit(1)

port = sys.argv[1] if len(sys.argv) > 1 else "/dev/cu.usbmodem101"
secs = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
cmd = sys.argv[3] if len(sys.argv) > 3 else "3"

try:
    # pyserial은 포트를 non-blocking으로 열기 때문에 여는 단계에서 멈추지 않는다
    ser = serial.Serial(port, 115200, timeout=0.5, write_timeout=1)
except Exception as e:
    print(f"포트를 열 수 없습니다 ({port}): {e}", file=sys.stderr)
    print("아두이노 IDE의 Serial Monitor/Plotter가 열려 있으면 닫으세요.", file=sys.stderr)
    sys.exit(2)

try:
    ser.dtr = True
    time.sleep(0.5)
    ser.reset_input_buffer()
    if cmd:
        ser.write((cmd + "\n").encode())
        ser.flush()
    end = time.time() + secs
    got = 0
    while time.time() < end:
        line = ser.readline()  # 최대 0.5초만 기다림
        if line:
            got += 1
            print(line.decode("utf-8", errors="replace").rstrip(), flush=True)
    if got == 0:
        print(f"# {secs:.0f}초 동안 받은 줄이 없습니다. 보드를 리셋하거나 케이블을 다시 꽂아보세요.", file=sys.stderr)
finally:
    ser.close()
