#!/usr/bin/env python3
"""
FaceBLE02.ino 자체를 맥에서 컴파일해서(보드 라이브러리는 tools/fw_host/mock의 가짜)
시뮬레이터와 같은 합성 센서 기록을 넣고, 결과가 Python(sim_axis_cal.py)과 같은지 본다.
보드 없이 "펌웨어 C++ 코드가 시뮬레이터와 같은 수식으로 동작하는가"를 확인하는 용도.
BLE, I2C 타이밍, 실제 루프 속도는 확인하지 못한다.

실행: python3 tools/fw_host_check.py
필요: clang++ (Xcode 명령줄 도구), numpy
"""
import os
import struct
import subprocess
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.argv = sys.argv[:1]
import sim_axis_cal as S  # noqa: E402


class RecWorld(S.World):
    """센서 값을 int16 레지스터 값으로 기록하고, 양자화된 값을 Python 펌웨어에도 준다"""
    def __init__(self, *a, **k):
        super().__init__(*a, **k)
        self.trace = []

    def sense(self, w_body_dps):
        raw, acc = super().sense(w_body_dps)
        gi = np.clip(np.round(raw / S.GYRO_LSB_DPS), -32768, 32767).astype(int)
        ai = np.clip(np.round(acc / 0.000488), -32768, 32767).astype(int)
        self.trace.append((*gi, *ai))
        return gi * S.GYRO_LSB_DPS, ai * 0.000488


def build(tmp):
    exe = os.path.join(tmp, "fw_harness")
    cmd = ["clang++", "-std=c++17", "-O1", "-Wall", "-Wno-unused-function",
           "-I", os.path.join(HERE, "fw_host", "mock"), os.path.join(HERE, "fw_host", "harness.cpp"), "-o", exe]
    subprocess.run(cmd, check=True)
    return exe


def run_case(exe, tmp, seed, first=+1, mount=None, ble_log=None):
    rng = np.random.default_rng(seed)
    mount = S.random_mount(rng) if mount is None else mount
    w = RecWorld(mount, rng.uniform(-3, 3, 3), rng)
    w.boot()
    w.hold(1.2)                       # 펌웨어 setup()(영점 2.1초)이 끝날 때까지 정지
    k_ms = len(w.trace)
    fw = S.calibrate(w, oc_first=first)
    w.hold(1.0)
    w.rotate_world_axis(S.TRUE_R["s"], S.min_jerk(10.0, 1.0), 1.2)
    w.hold(1.5)
    chk1 = len(w.trace) - 1
    py1 = fw.head_angles()
    S.big_swing(w)
    chk2 = len(w.trace) - 1
    py2 = fw.head_angles()
    w.hold(0.5)

    path = os.path.join(tmp, f"trace_{seed}.bin")
    with open(path, "wb") as f:
        for row in w.trace:
            f.write(struct.pack("<6h", *row))
    env = dict(os.environ)
    if ble_log: env["FW_BLE_LOG"] = ble_log      # 연결된 것으로 치고 보낸 값을 파일로 (앱 수신 테스트용)
    out = subprocess.run([exe, path, str(k_ms), str(chk1), str(chk2)], capture_output=True, text=True, check=True, env=env).stdout
    chks = [l.split() for l in out.splitlines() if l.startswith("CHK")]
    axes = [l.split() for l in out.splitlines() if l.startswith("AXES")][0]
    cal = [l.split() for l in out.splitlines() if l.startswith("CAL")][0]
    events = [l for l in out.splitlines() if l.startswith("# 보정") or l.startswith("# 단계") or l.startswith("# 어드레스")]
    fw_open = [float(c[2]) for c in chks]
    s_c = np.array([float(x) for x in axes[1:4]])
    n_c = np.array([float(x) for x in axes[4:7]])
    return {
        "chk_ms": [chk1, chk2],
        "py_open": [py1[0], py2[0]], "fw_open": fw_open,
        "s_err": S.vec_angle_deg(s_c, fw.s) if fw.cal_state == S.CAL_DONE else float('nan'),
        "n_err": S.vec_angle_deg(n_c, fw.n) if fw.cal_state == S.CAL_DONE else float('nan'),
        "py_state": S.STATE_NAME[fw.cal_state], "fw_state": S.STATE_NAME[int(cal[1])],
        "py_q": fw.results.get("quality", float('nan')), "fw_q": float(cal[3]),
        "py_sg": fw.results.get("s_g_deg", float('nan')), "fw_sg": float(cal[4]),
        "events": events,
    }


FIXTURES = os.path.join(HERE, "..", "FaceClubApp", "FaceClubDemoTests", "fixtures")


def decode_log(path):
    """펌웨어가 보낸 값(헤드 각도 05, 보정 상태 06) 읽기 — 앱 SensorLink와 같은 형식"""
    last_open, cal = {}, None
    for line in open(path):
        ms, ch, hx = line.split()
        b = bytes.fromhex(hx)
        if ch == "05": last_open[int(ms)] = struct.unpack("<3f", b)[0]
        if ch == "06": cal = (b[0], b[1], struct.unpack("<f", b[2:6])[0])
    return last_open, cal


def main():
    ok_all = True
    with tempfile.TemporaryDirectory() as tmp:
        exe = build(tmp)
        print("| 경우 | 보정 상태 (Py/FW) | s·n 축 차이 | 10° 열기 open (Py/FW) | 이어서 큰 회전 후 +5° = 15° (Py/FW) | 품질 (Py/FW) | s-중력 (Py/FW) |")
        print("|---|---|---|---|---|---|---|")
        for seed, first, name in [(11, +1, "장착 A"), (22, +1, "장착 B"), (33, +1, "장착 C"), (44, -1, "닫기 먼저")]:
            r = run_case(exe, tmp, seed, first)
            d_open = max(abs(a - b) for a, b in zip(r["py_open"], r["fw_open"]))
            ok = (r["py_state"] == r["fw_state"] == "DONE" and d_open < 0.2
                  and r["s_err"] < 0.5 and r["n_err"] < 0.5)
            ok_all &= ok
            print(f"| {name} | {r['py_state']}/{r['fw_state']} | {r['s_err']:.3f}° / {r['n_err']:.3f}° | "
                  f"{r['py_open'][0]:.2f} / {r['fw_open'][0]:.2f} | {r['py_open'][1]:.2f} / {r['fw_open'][1]:.2f} | "
                  f"{r['py_q']:.2f} / {r['fw_q']:.2f} | {r['py_sg']:.1f} / {r['fw_sg']:.1f} | {'같음' if ok else '다름'}")
            if seed == 11:
                print()
                print("펌웨어 시리얼 메시지 (장착 A):")
                for e in r["events"]:
                    print("    " + e)
                print()
        # 센서를 90° 돌려 붙인 경우: 펌웨어 C++로 보정 → 10° 열기. 보낸 값은 앱 테스트용으로 저장
        print()
        print("| 뒷면 장착 방향 | 보정 (FW) | 10° 열기 open (Py/FW) | 앱으로 보낸 마지막 open (10° 열기 확인 시각) | 보낸 보정 상태 |")
        print("|---|---|---|---|---|")
        os.makedirs(FIXTURES, exist_ok=True)
        for turn in (0, 90):
            log = os.path.join(FIXTURES, f"fw_ble_turn{turn}.txt")
            r = run_case(exe, tmp, 55, +1, mount=S.back_mount(turn), ble_log=log)
            sent, cal = decode_log(log)
            t1 = r["chk_ms"][0]
            before = [v for ms, v in sent.items() if ms <= t1]
            sent_open = before[-1] if before else float('nan')
            ok = (r["fw_state"] == "DONE" and abs(r["fw_open"][0] - 10) <= 0.5 and abs(sent_open - r["fw_open"][0]) < 0.2
                  and cal is not None and cal[0] == 5)
            ok_all &= ok
            print(f"| {turn}° | {r['fw_state']} | {r['py_open'][0]:.2f} / {r['fw_open'][0]:.2f} | {sent_open:.2f}° | "
                  f"상태 {cal[0] if cal else '-'}, 경고 {cal[1] if cal else '-':#x}, 품질 {cal[2] if cal else float('nan'):.1f}° | {'통과' if ok else '실패'}")
            # 테스트 파일에 확인 시각을 같이 남김 (첫 줄)
            body = open(log).read()
            with open(log, "w") as f:
                f.write(f"# chk {r['chk_ms'][0]} {r['fw_open'][0]:.4f} {r['chk_ms'][1]} {r['fw_open'][1]:.4f}\n" + body)
    print("전체:", "펌웨어와 시뮬레이터 일치" if ok_all else "차이 있음")
    sys.exit(0 if ok_all else 1)


if __name__ == "__main__":
    main()
