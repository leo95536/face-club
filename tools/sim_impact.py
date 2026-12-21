#!/usr/bin/env python3
"""
보드 임팩트 감지 확인 (12/22 D39)

레오가 실제로 휘두른 기록(블루투스 약 17Hz, 헤드 쿼터니언)을 1kHz로 이어 붙여 "진짜 움직임"으로 삼고,
보정된 가상 센서에 넣어 FaceBLE02.ino(맥에서 컴파일, 루프 3.3ms = 약 300Hz)를 돌린다.
보드가 보낸 임팩트(19b10008)를, 같은 규칙을 1kHz 진짜 움직임에 적용한 값과 비교한다.
앱 방식(17Hz 샘플 중 어드레스에 가장 가까운 것)도 같이 적어 차이를 본다.

주의: 샘플 사이 움직임은 구면 보간이라 "진짜"도 추정이다. 이 검사는 보드 코드가 규칙대로
움직임을 잡는지(놓침·헛잡음·각도 계산)를 보는 것이고, 실제 정확도는 슬로모션 영상과 비교해야 한다.

실행: python3 tools/sim_impact.py [기록.json ...]
"""
import math
import os
import struct
import subprocess
import sys
import tempfile
import json

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
files = [a for a in sys.argv[1:] if a.endswith(".json")]
sys.argv = sys.argv[:1]
import sim_axis_cal as S  # noqa: E402
import fw_host_check as F  # noqa: E402

# 펌웨어와 같은 상수 (FaceBLE02.ino 스윙·임팩트)
SW_START_DPS, SW_ADDR_DPS, SW_ADDR_AGE, SW_QUIET_DPS, SW_QUIET, SW_TOP_QUIET, SW_MAX = 80.0, 10.0, 1.0, 30.0, 0.5, 2.0, 8.0
IMP_FAR, IMP_AXIS_DEG, IMP_AXIS_MIN, IMP_NEAR, IMP_MIN_DPS, IMP_HOLD = 120.0, 90.0, 0.2, 45.0, 60.0, 0.2
LOOP_US = 3300

DEFAULT = [os.path.join(HERE, "data", "app", "rec_20261221_221038.json"),
           os.path.join(HERE, "data", "swings_20261221_ble.json")]


def qslerp(a, b, u):
    d = float(np.dot(a, b))
    if d < 0: b, d = -b, -d
    if d > 0.9995:
        return S.qnorm(a + u * (b - a))
    th = math.acos(d)
    return (math.sin((1 - u) * th) * a + math.sin(u * th) * b) / math.sin(th)


def qangle(a, b):
    return 2 * math.degrees(math.acos(min(1.0, abs(float(np.dot(a, b))))))


def shaft_dist(h):
    w, x = h[0], h[1]
    return 2 * math.degrees(math.acos(min(1.0, math.sqrt(w * w + x * x))))


def head_track(path):
    """기록의 헤드 쿼터니언 → 이어진 헤드 좌표 자세 G(t) (보정·어드레스 다시 잡기로 튄 곳은 건너뜀)"""
    r = json.load(open(path))
    Q = np.array(r["q"])
    t, q = Q[:, 0], Q[:, 1:]
    # 시각은 앱이 받은 시각이라 두 개씩 몰려 옴 (간격 5ms 다음 110ms) → 5개 이동 평균으로 고르게
    ts = np.convolve(np.pad(t, 2, mode="edge"), np.ones(5) / 5, mode="valid")
    for i in range(1, len(ts)): ts[i] = max(ts[i], ts[i - 1] + 0.02)
    t = ts
    G = [S.qnorm(q[0])]
    skipped = 0
    for i in range(1, len(q)):
        step = S.qmul(S.qconj(q[i - 1]), q[i])
        if step[0] < 0: step = -step
        ang = 2 * math.degrees(math.acos(min(1.0, step[0])))
        if ang > 100:                               # 한 샘플에 100° 넘게 = 기준이 바뀐 것 (보정·어드레스 다시 잡기)
            step = np.array([1.0, 0, 0, 0]); skipped += 1
        G.append(S.qnorm(S.qmul(G[-1], step)))
    return t - t[0], np.array(G), skipped


def upsample(t, G, fs=1000.0):
    n = int(t[-1] * fs)
    out = np.empty((n, 4))
    k = 0
    for i in range(n):
        tt = i / fs
        while k + 1 < len(t) - 1 and t[k + 1] <= tt: k += 1
        u = (tt - t[k]) / (t[k + 1] - t[k])
        out[i] = qslerp(G[k], G[k + 1], min(max(u, 0.0), 1.0))
    return out


def smooth_track(Gs, fs=1000.0, win_ms=41):
    """구면 보간은 샘플마다 회전 속도가 계단처럼 바뀜 (실제 자이로는 매끈함) → 몸통 각속도를 41ms 평균해서 다시 적분"""
    W = np.zeros((len(Gs), 3))
    for i in range(1, len(Gs)):
        d = S.qmul(S.qconj(Gs[i - 1]), Gs[i])
        if d[0] < 0: d = -d
        n = np.linalg.norm(d[1:])
        if n > 1e-12: W[i] = d[1:] / n * 2 * math.atan2(n, d[0]) * fs
    k = np.ones(win_ms) / win_ms
    Ws = np.column_stack([np.convolve(W[:, j], k, mode="same") for j in range(3)])
    out = np.empty_like(Gs)
    out[0] = Gs[0]
    for i in range(1, len(Gs)):
        out[i] = S.quat_integrate(out[i - 1], Ws[i], 1.0 / fs)
    return out


def rates_dps(Gs, fs=1000.0):
    """머리 좌표 몸통 각속도 크기 (°/s)"""
    sp = np.zeros(len(Gs))
    for i in range(1, len(Gs)):
        sp[i] = qangle(Gs[i - 1], Gs[i]) * fs
    return sp


def shaft_dir(H):
    w, a, b, c = H
    return np.array([1 - 2 * (b * b + c * c), 2 * (a * b + w * c), 2 * (a * c - w * b)])


def rule_impacts(Gs, sp, fs=1000.0):
    """펌웨어 규칙을 1kHz 진짜 움직임에 그대로 (Python 짝). 돌려주는 값: ((자세, 샤프트 차이, 속도, 시각), 어드레스, 꼭대기, 시작, 면 통과 여부)"""
    out = []
    on = False; quiet_ok = False; tq = 0; qq = None
    for i in range(len(Gs)):
        tt = i / fs
        s = sp[i]
        if not on:
            if s < SW_ADDR_DPS:
                qq, tq, quiet_ok = Gs[i], tt, True
                continue
            if s < SW_START_DPS or not quiet_ok or tt - tq > SW_ADDR_AGE: continue
            on, A, t0, qs, far = True, qq, tt, None, 0.0
            axis = np.zeros(3); sent = False; mn = None; prev = None
        H = S.qmul(S.qconj(A), Gs[i])
        x = shaft_dir(H)
        d = math.degrees(math.acos(max(-1.0, min(1.0, x[0]))))
        far = max(far, d)
        down = far >= IMP_FAR and not sent
        if down and prev is not None and d <= IMP_AXIS_DEG:
            axis = axis + np.cross(prev[1], x)
        face_ok = abs(H[1]) < abs(H[0])
        s_now = None
        if down and d <= IMP_NEAR and s >= IMP_MIN_DPS and np.linalg.norm(axis) >= IMP_AXIS_MIN:
            n = axis / np.linalg.norm(axis)
            c = np.array([1.0, 0, 0]) - n[0] * n
            if np.linalg.norm(c) > 1e-6:
                c = c / np.linalg.norm(c)
                s_now = float(np.dot(x, np.cross(n, c)))
                if face_ok and prev is not None and prev[2] is not None and prev[2] < 0 <= s_now:
                    u = -prev[2] / (s_now - prev[2])
                    pq = prev[0] if np.dot(prev[0], Gs[i]) >= 0 else -prev[0]
                    qi = S.qnorm((1 - u) * pq + u * Gs[i])
                    sent = True
                    out.append(((qi, None, s, tt - (1 - u) / fs), A, far, t0, True))
        if down and not sent and face_ok and d <= IMP_NEAR and s >= IMP_MIN_DPS and (mn is None or d < mn[1]):
            mn = (Gs[i], d, s, tt)
        if mn is not None and not sent and tt - mn[3] >= IMP_HOLD:
            sent = True; out.append((mn, A, far, t0, False))
        prev = (Gs[i], x, s_now)
        qs = (qs if qs is not None else tt) if s < SW_QUIET_DPS else None
        need = SW_TOP_QUIET if far >= IMP_FAR and not sent and mn is None else SW_QUIET
        if (qs is not None and tt - qs >= need) or tt - t0 >= SW_MAX:
            if mn is not None and not sent: out.append((mn, A, far, t0, False))
            on, quiet_ok = False, False
    return out


def angles(h):
    return S.swing_twist_angles(h if h[0] >= 0 else -h)


def app_way(t, G, t0, t1):
    """앱 방식: 17Hz 샘플 중 (자세 기준) 어드레스에서 120° 멀어진 뒤 가장 가까운 샘플"""
    idx = [i for i in range(len(t)) if t0 - 0.05 <= t[i] <= t1]
    if not idx: return None
    a = G[idx[0]]
    dist = [qangle(a, G[i]) for i in idx]
    far = next((k for k, d in enumerate(dist) if d >= 120), None)
    if far is None: return None
    k = min(range(far, len(idx)), key=lambda k: dist[k])
    return t[idx[k]], angles(S.qmul(S.qconj(a), G[idx[k]]))


def run(path, exe, tmp, save_log=None):
    t, G, skipped = head_track(path)
    Gs = smooth_track(upsample(t, G))
    sp = rates_dps(Gs)
    truth = rule_impacts(Gs, sp)

    rng = np.random.default_rng(7)
    mount = S.back_mount(0)
    w = F.RecWorld(mount, rng.uniform(-3, 3, 3), rng)
    w.boot()
    w.hold(1.2)
    k_ms = len(w.trace)
    S.calibrate(w)
    w.hold(1.5)
    t_rep = len(w.trace)                           # 기록 재생 시작 (ms)
    qM = S.mat_to_quat(np.column_stack([S.TRUE_R["s"], S.TRUE_R["l"], S.TRUE_R["n"]]))
    q0 = w.q.copy()
    g0inv = S.qconj(Gs[0])
    for i in range(1, len(Gs)):
        Hrel = S.qmul(g0inv, Gs[i])
        Rw = S.qmul(S.qmul(qM, Hrel), S.qconj(qM))
        target = S.qnorm(S.qmul(Rw, q0))
        d = S.qmul(S.qconj(w.q), target)
        if d[0] < 0: d = -d
        ang = 2 * math.acos(min(1.0, d[0]))
        wb = np.zeros(3) if ang < 1e-12 else d[1:] / np.linalg.norm(d[1:]) * ang / S.DT * S.R2D
        w.sense(wb)
        w.q = S.quat_integrate(w.q, wb * S.D2R, S.DT)
    w.hold(1.0)

    tr = os.path.join(tmp, "trace.bin")
    with open(tr, "wb") as f:
        for row in w.trace: f.write(struct.pack("<6h", *row))
    log = os.path.join(tmp, "ble.txt")
    env = dict(os.environ, FW_BLE_LOG=log, FW_LOOP_US=str(LOOP_US))
    out = subprocess.run([exe, tr, str(k_ms)], capture_output=True, text=True, check=True, env=env).stdout
    if save_log:
        # 앱 테스트용: 헤드(04·05)·보정 상태(06)·임팩트(08)만, 첫 줄에 보드가 보낸 임팩트 열림
        keep = [l for l in open(log) if l.split()[1] in ("04", "05", "06", "08")]
        opens = []
        for l in keep:
            ms, ch, hx = l.split()
            if ch == "08" and struct.unpack("<H", bytes.fromhex(hx)[:2])[0] > 0:
                opens.append("%.4f" % struct.unpack("<f", bytes.fromhex(hx)[4:8])[0])
        with open(save_log, "w") as f:
            f.write("# impacts %d %s\n" % (len(opens), " ".join(opens)))
            f.writelines(keep)
    fw = []
    for line in open(log):
        ms, ch, hx = line.split()
        b = bytes.fromhex(hx)
        if ch != "08": continue
        seq, ago = struct.unpack("<HH", b[:4])
        if seq == 0: continue
        o, l, e = struct.unpack("<3f", b[4:16])
        d100, spd = struct.unpack("<hH", b[16:20])
        fw.append(((int(ms) - ago - t_rep) / 1000.0, o, l, e, d100 / 100, spd))
    cal_line = [l for l in out.splitlines() if l.startswith("CAL")][0].split()
    if os.environ.get("FW_SW_TRACE"):
        for tt0 in [float(x) for x in os.environ["FW_SW_TRACE"].split(",")]:
            A = next(A for best, A, far, t0, _ in truth if abs(best[3] - tt0) < 0.05)
            rows = [l.split() for l in out.splitlines() if l.startswith("SW ")]
            for r in rows:
                ms = float(r[1]) - t_rep
                if abs(ms - tt0 * 1000) <= 30:
                    H = S.qmul(S.qconj(A), Gs[min(int(ms), len(Gs) - 1)])
                    print("  %+7.0fms 보드 d %.2f open %.1f s %s 축 %s | 진짜 d %.2f open %.1f | 상태 %s" % (ms - tt0 * 1000, float(r[2]), float(r[3]), r[5], r[6:9], shaft_dist(H), angles(H)[0], r[4]))
    if os.environ.get("IMP_DEBUG"):
        for l in out.splitlines():
            if l.startswith("# 임팩트"): print(l, "| 재생 시작", t_rep)
        for best, A, far, t0, plane in truth: print("규칙: 시작 %.3f 임팩트 %.3f 꼭대기 %.0f 면 통과 %s" % (t0, best[3], far, plane))

    print(f"\n### {os.path.basename(path)} — 기록 {t[-1]:.0f}초, 건너뛴 기준 바뀜 {skipped}번, 보정 상태 {S.STATE_NAME[int(cal_line[1])]}")
    print("| # | 진짜 시각 | 진짜 열림 / 로프트 / 라이 | 보드 (300Hz) | 보드 차이 | 앱 방식 (17Hz) | 앱 차이 | 샤프트 차이 (진짜/보드) | 속도 |")
    print("|---|---|---|---|---|---|---|---|---|")
    used = set()
    worst = 0.0
    for n, (best, A, far, t0, plane) in enumerate(truth):
        qi, _, s, tt = best
        Hi = S.qmul(S.qconj(A), qi)
        dmin = shaft_dist(Hi)
        o, l, e = angles(Hi)
        m = min((k for k in range(len(fw)) if k not in used), key=lambda k: abs(fw[k][0] - tt), default=None)
        if m is not None and abs(fw[m][0] - tt) < 0.1:
            used.add(m)
            fo, fl, fe = fw[m][1:4]
            diff = max(abs((fo - o + 180) % 360 - 180), abs(fl - l), abs(fe - e))
            worst = max(worst, diff)
            fws = f"{fo:+.1f} / {fl:+.1f} / {fe:+.1f}"
            fwd = f"{diff:.1f}° ({(fw[m][0] - tt) * 1000:+.0f}ms)"
            fdist = f"{fw[m][4]:.1f}" + ("" if fw[m][4] >= 0 else " (가장 가까운)")
        else:
            fws, fwd, fdist, worst = "놓침", "-", "-", 99
        aw = app_way(t, G, t0, tt + 0.8)
        aws = f"{aw[1][0]:+.1f}" if aw else "-"
        awd = f"{abs(aw[1][0] - o):.1f}° ({(aw[0] - tt) * 1000:+.0f}ms)" if aw else "-"
        print(f"| {n + 1}{'' if plane else ' (가장 가까운)'} | {tt:.2f}s | {o:+.1f} / {l:+.1f} / {e:+.1f} | {fws} | {fwd} | {aws} | {awd} | {dmin:.1f} / {fdist} | {s:.0f}°/s |")
    extra = [fw[k] for k in range(len(fw)) if k not in used]
    for x in extra:
        print(f"| 헛잡음 | {x[0]:.2f}s | - | {x[1]:+.1f} / {x[2]:+.1f} / {x[3]:+.1f} | - | - | - | - / {x[4]:.1f} | {x[5]}°/s |")
    return len(truth), len(fw), len(extra), worst


def main():
    paths = files or DEFAULT
    ok_all = True
    with tempfile.TemporaryDirectory() as tmp:
        exe = F.build(tmp)
        for p in paths:
            fixture = os.path.join(F.FIXTURES, "fw_ble_impact.txt") if p == DEFAULT[0] else None
            n_truth, n_fw, n_extra, worst = run(p, exe, tmp, fixture)
            ok = n_truth == n_fw and n_extra == 0 and worst <= 2.0
            ok_all &= ok
            print(f"규칙 임팩트 {n_truth}번, 보드 {n_fw}번, 헛잡음 {n_extra}번, 가장 큰 각도 차이 {worst:.1f}° → {'통과' if ok else '실패'}")
    print("\n전체:", "통과" if ok_all else "실패")
    sys.exit(0 if ok_all else 1)


if __name__ == "__main__":
    main()
