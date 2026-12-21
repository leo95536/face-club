#!/usr/bin/env python3
"""
FaceBLE02 축 보정 시뮬레이터 (v0.4.0)

펌웨어(FaceBLE02/FaceBLE02.ino)와 같은 수식으로 합성 자이로·가속도 데이터를 처리해
보정이 맞는지 확인한다. 함수 이름 옆 [FW: ...]는 대응하는 펌웨어 함수다.
수식을 바꾸면 양쪽을 같이 고친다.

실행: python3 tools/sim_axis_cal.py        (numpy 필요)
      python3 tools/sim_axis_cal.py -v     (단계별 보정 로그)

좌표 (월드): X = 타깃 방향, Z = 위, Y = Z × X.
오른손 골퍼는 +Y 쪽에 서서 -Y를 본다. 토우는 -Y.
"""
import math
import sys
import numpy as np

VERBOSE = "-v" in sys.argv
D2R = math.pi / 180.0
R2D = 180.0 / math.pi

# ---------------- 펌웨어 상수 (FaceBLE02.ino와 같게 유지) ----------------
GYRO_LSB_DPS = 0.07          # ±2000dps 범위 1 LSB
SAT_THRESHOLD = 1950.0
RMS_ALPHA = 0.02
STILL_ENTER_DPS = 3.0
STILL_EXIT_DPS = 8.0
STILL_ENTER_MS = 500
BIAS_TAU_S = 10.0            # 정지 중 바이어스 따라가기 시간 상수 [s] (FaceBLE01은 샘플당 0.005 — 느린 회전을 흡수해서 바꿈)
DEADZONE_DPS = 1.5
BIAS_GATE_DPS = 2.0          # 이보다 빠르게 도는 순간은 바이어스를 따라가지 않음 (12/22 D39)

TILT_KP = 0.2                # 정지 중 기울기 보정 세기 [1/s] (시간 상수 5초)
TILT_ACC_TOL = 0.05          # 1g ± 5%

# 12/21 D35: 2단계(멈춤 → 열기·닫기)로 줄이고 느슨하게
CAL_STILL_HOLD_MS = 1500
CAL_STILL_TIMEOUT_MS = 15000
CAL_QUIET_DPS = 8.0
CAL_MOTION_MIN_DPS = 10.0
CAL_FIRST_SAMPLES = 20       # 부호를 정하는 "첫 움직임" 샘플 수
CAL_END_STILL_MS = 800
CAL_STEP_TIMEOUT_MS = 20000
CAL_MIN_TOTAL_DEG = 30.0
CAL_RATIO_FAIL = 6.0
CAL_RATIO_WARN = 15.0
CAL_SG_MIN_DEG = 10.0
CAL_ORTHO_TOL_DEG = 20.0
CAL_LOFT_GOOD_DEG = 10.0
CAL_LOFT_WARN_DEG = 20.0
REATTACH_WARN_DEG = 30.0

FS = 1000.0                  # 시뮬레이션 샘플링 [Hz] (실기기 루프 속도는 미측정)
DT = 1.0 / FS
GYRO_NOISE_DPS = 0.2         # 백색 잡음 rms (LSM6DS3TR-C 데이터시트 약 0.1dps보다 크게)
ACC_NOISE_G = 0.01

# 상태·사유 코드 (펌웨어 enum과 같음)
CAL_NONE, CAL_STILL, CAL_OPENCLOSE, CAL_TOE, CAL_LOFT, CAL_DONE, CAL_FAIL = range(7)
STATE_NAME = ["NONE", "STILL", "OPENCLOSE", "TOE", "LOFT", "DONE", "FAIL"]
FAIL_NAME = {0: "-", 1: "정지 안 됨", 2: "다른 방향 회전이 많이 섞임", 3: "동작이 작음",
             4: "너무 빠름", 5: "샤프트 축이 수직에 가까움", 6: "로프트 검증 실패",
             7: "시간 초과", 8: "취소"}
WARN_MIXED, WARN_LOFT, WARN_SIGN, WARN_REATTACH, WARN_ADDR_PENDING = 1, 2, 4, 8, 0x80


# ---------------- 쿼터니언 (w, x, y, z), 센서 → 기준 ----------------
def qmul(a, b):
    aw, ax, ay, az = a
    bw, bx, by, bz = b
    return np.array([aw*bw - ax*bx - ay*by - az*bz,
                     aw*bx + ax*bw + ay*bz - az*by,
                     aw*by - ax*bz + ay*bw + az*bx,
                     aw*bz + ax*by - ay*bx + az*bw])

def qconj(q):
    return np.array([q[0], -q[1], -q[2], -q[3]])

def qnorm(q):
    return q / np.linalg.norm(q)

def qrot(q, v):
    """R(q)·v"""
    return qmul(qmul(q, np.array([0.0, *v])), qconj(q))[1:]

def qfrom_axis_angle(axis, ang):
    axis = np.asarray(axis, float) / np.linalg.norm(axis)
    return np.array([math.cos(ang / 2), *(axis * math.sin(ang / 2))])

def qfrom_two_vectors(a, b):
    """a를 b로 돌리는 최소 회전  [FW: quatFromTwoVectors]"""
    a = a / np.linalg.norm(a); b = b / np.linalg.norm(b)
    d = a @ b
    if d < -0.999999:
        ax = np.cross([1, 0, 0], a)
        if np.linalg.norm(ax) < 1e-6: ax = np.cross([0, 1, 0], a)
        return qfrom_axis_angle(ax, math.pi)
    c = np.cross(a, b)
    return qnorm(np.array([1 + d, *c]))

def quat_integrate(q, w_rad, dt):
    """회전 벡터 방식: dq = [cos(|ω|dt/2), ω̂ sin(|ω|dt/2)], q = q ⊗ dq  [FW: quatIntegrate]"""
    wn = np.linalg.norm(w_rad)
    th = wn * dt
    if th < 1e-6:
        dq = np.array([1.0, *(0.5 * dt * w_rad)])   # 1차 근사
    else:
        dq = np.array([math.cos(th / 2), *(w_rad / wn * math.sin(th / 2))])
    return qnorm(qmul(q, dq))

def tilt_correct(q, acc_g, dt):
    """정지 중 가속도로 기울기만 보정 (Mahony 비례항)  [FW: tiltCorrect]
    acc_g: 센서 좌표 가속도[g] (정지 중이면 위쪽 +1g)"""
    an = np.linalg.norm(acc_g)
    if abs(an - 1.0) > TILT_ACC_TOL:
        return q
    a = acc_g / an
    up_est = qrot(qconj(q), np.array([0, 0, 1.0]))   # 기준 좌표의 위(+Z)를 센서 좌표로
    e = np.cross(a, up_est)
    return quat_integrate(q, TILT_KP * e, dt)


# ---------------- 고유벡터 (거듭제곱법) [FW: powerIterTop] ----------------
def power_iter_top(M, iters=60):
    v = np.array([1.0, 0.7, 0.3])
    # 시작 벡터가 우연히 수직이 되는 것을 막으려고 대각 성분이 큰 열에서 시작
    v = M[:, int(np.argmax(np.diag(M)))].copy() + 1e-9
    v /= np.linalg.norm(v)
    for _ in range(iters):
        w = M @ v
        n = np.linalg.norm(w)
        if n < 1e-12: return v, 0.0
        v = w / n
    return v, float(v @ M @ v)

def top_two_eigs(M):
    v1, l1 = power_iter_top(M)
    M2 = M - l1 * np.outer(v1, v1)
    _, l2 = power_iter_top(M2)
    return v1, l1, max(l2, 0.0)

def line_angle_deg(a, b):
    """두 축(방향 무시) 사이 각도 0~90°"""
    c = abs(a @ b) / (np.linalg.norm(a) * np.linalg.norm(b))
    return math.degrees(math.acos(min(1.0, c)))

def vec_angle_deg(a, b):
    c = (a @ b) / (np.linalg.norm(a) * np.linalg.norm(b))
    return math.degrees(math.acos(max(-1.0, min(1.0, c))))


# ---------------- 헤드 각도 [FW: computeHeadAngles] ----------------
def head_quat(C, q_addr, q_now):
    """q_rel = q_addr⁻¹ ⊗ q_now (센서 좌표 상대 회전).
    H = C·R_rel·Cᵀ 의 쿼터니언은 (w_rel, C·v_rel)."""
    qr = qmul(qconj(q_addr), q_now)
    if qr[0] < 0: qr = -qr
    return np.array([qr[0], *(C @ qr[1:])])

def swing_twist_angles(qH):
    """헤드 좌표 x축(= s) 둘레 트위스트 = open. 나머지(스윙)의 l·n 성분 = loft·lie. [도]"""
    w, x, y, z = qH
    if w < 0: w, x, y, z = -w, -x, -y, -z
    k = math.hypot(w, x)
    if k < 1e-9:
        return 180.0, float('nan'), float('nan')   # 트위스트 정의 불가 (s축이 180° 뒤집힘)
    open_deg = 2 * math.atan2(x, w) * R2D
    c, s0 = w / k, x / k
    # swing = qH ⊗ twist⁻¹ = (k, 0, c·y − s0·z, c·z + s0·y)
    sy, sz = c * y - s0 * z, c * z + s0 * y
    vn = math.hypot(sy, sz)
    ang = 2 * math.atan2(vn, k)
    if vn < 1e-12:
        return open_deg, 0.0, 0.0
    return open_deg, ang * sy / vn * R2D, ang * sz / vn * R2D


# ---------------- 펌웨어 루프 재현 ----------------
class Firmware:
    """FaceBLE02 loop()의 센서 처리 부분만 재현"""
    def __init__(self, bias_true):
        self.bias = np.zeros(3)
        self.angle = np.zeros(3)          # 축별 적분 (19b10001, 기존 방식)
        self.q = np.array([1.0, 0, 0, 0])
        self.rms_avg = 100.0
        self.still = False
        self.still_timer = None
        self.t_ms = 0.0
        self.cal_state = CAL_NONE
        self.fail = 0
        self.warn = 0
        self.C = None
        self.q_addr = None
        self.addr_pending = False
        self.log = []

    # [FW: calibrateGyro] 시작할 때 2초 평균 + 가속도로 q 초기화
    def boot(self, raw_samples, acc_samples):
        self.bias = raw_samples.mean(axis=0)
        self.q = qfrom_two_vectors(acc_samples.mean(axis=0), np.array([0, 0, 1.0]))

    # [FW: calStart]
    def cal_start(self):
        self.cal_state = CAL_STILL
        self.fail = 0; self.warn = 0
        self.C = None; self.q_addr = None; self.addr_pending = False
        self.step_t0 = self.t_ms
        self.still_since = None
        self.acc_sum = np.zeros(3); self.acc_n = 0
        self.results = {}

    def _motion_reset(self):
        self.M = np.zeros((3, 3))
        self.first = np.zeros(3); self.first_n = 0
        self.total_deg = 0.0
        self.moved = False
        self.step_t0 = self.t_ms
        self.end_still_since = None

    def _fail(self, code):
        self.cal_state = CAL_FAIL
        self.fail = code
        self.log.append(f"{self.t_ms/1000:6.2f}s FAIL {FAIL_NAME[code]}")

    # [FW: calFinishMotionStep] 공분산 → 축, 품질
    def _finish_motion(self):
        v, l1, l2 = top_two_eigs(self.M)
        ratio = l1 / l2 if l2 > 1e-12 else 1e9
        if v @ self.first < 0: v = -v
        return v, ratio

    # [FW: calProcessSample]
    def cal_sample(self, w_dps, raw_dps, acc_g):
        st = self.cal_state
        quiet = np.linalg.norm(w_dps) < CAL_QUIET_DPS
        if st == CAL_STILL:
            if quiet:
                if self.still_since is None:
                    self.still_since = self.t_ms
                    self.acc_sum[:] = 0; self.acc_n = 0
                self.acc_sum += acc_g; self.acc_n += 1
                if self.t_ms - self.still_since >= CAL_STILL_HOLD_MS:
                    self.g_s = -self.acc_sum / np.linalg.norm(self.acc_sum)   # [수정 C]
                    self.cal_state = CAL_OPENCLOSE
                    self._motion_reset()
                    self.log.append(f"{self.t_ms/1000:6.2f}s STILL ok g_s={np.round(self.g_s,3)}")
            elif not quiet:
                self.still_since = None
            if self.cal_state == CAL_STILL and self.t_ms - self.step_t0 > CAL_STILL_TIMEOUT_MS:
                self._fail(1)
            return
        if st != CAL_OPENCLOSE:
            return
        if np.any(np.abs(raw_dps) >= SAT_THRESHOLD):
            self._fail(4); return
        wn = np.linalg.norm(w_dps)
        if wn > CAL_MOTION_MIN_DPS:
            w = w_dps * D2R
            self.M += np.outer(w, w)
            self.moved = True
            if self.first_n < CAL_FIRST_SAMPLES:
                self.first += w; self.first_n += 1
                self.total_deg += wn * DT
            else:
                f = self.first / np.linalg.norm(self.first)
                self.total_deg += abs(w_dps @ f) * DT     # [수정 N] Σ|ω·ŝ|dt (ŝ ≈ 첫 움직임 방향)
        # 끝 판정: 누적 30° 넘게 움직인 뒤 멈춤 0.8초. 모자라면 실패 없이 더 기다림 (D35)
        if self.moved and quiet and self.total_deg >= CAL_MIN_TOTAL_DEG:
            if self.end_still_since is None: self.end_still_since = self.t_ms
            if self.t_ms - self.end_still_since >= CAL_END_STILL_MS:
                self._end_motion_step()
                return
        else:
            self.end_still_since = None
        if self.cal_state == CAL_OPENCLOSE and self.t_ms - self.step_t0 > CAL_STEP_TIMEOUT_MS:
            self._fail(3 if self.moved else 7)

    def _end_motion_step(self):
        """열기·닫기 한 단계로 끝 (D35). n = ±(중력 × s): 오른손(s·중력>0) +, 왼손 −"""
        v, ratio = self._finish_motion()
        self.results["OPENCLOSE_ratio"] = ratio
        self.log.append(f"{self.t_ms/1000:6.2f}s OPENCLOSE 축={np.round(v,3)} 비율={ratio:.1f} 누적={self.total_deg:.0f}°")
        if ratio < CAL_RATIO_FAIL:
            self._fail(2); return
        if ratio < CAL_RATIO_WARN:
            self.warn |= WARN_MIXED
        self.s = v
        self.results["s_g_deg"] = vec_angle_deg(self.s, self.g_s)
        if line_angle_deg(self.s, self.g_s) < CAL_SG_MIN_DEG:
            self._fail(5); return
        n = np.cross(self.g_s, self.s)
        if self.s @ self.g_s < 0: n = -n
        self.n = n / np.linalg.norm(n)
        self.l = np.cross(self.n, self.s)                    # [수정 A] l = n × s
        self.C = np.vstack([self.s, self.l, self.n])
        self.results["det"] = float(np.linalg.det(self.C))
        self.results["quality"] = math.degrees(math.atan(1 / math.sqrt(ratio)))
        self.cal_state = CAL_DONE
        self.addr_pending = True
        self.log.append(f"{self.t_ms/1000:6.2f}s DONE 흔들림={self.results['quality']:.1f}° s-중력={self.results['s_g_deg']:.1f}°")

    # [FW: captureAddress]
    def capture_address(self, acc_g=None):
        self.q_addr = self.q.copy()
        self.addr_pending = False
        if acc_g is not None and self.C is not None:
            g_now = -acc_g / np.linalg.norm(acc_g)
            if vec_angle_deg(g_now, self.g_s) > REATTACH_WARN_DEG:
                self.warn |= WARN_REATTACH

    # loop() 한 번 [FW: loop 1)~5)]
    def step(self, raw_dps, acc_g):
        self.t_ms += DT * 1000
        g = raw_dps - self.bias
        mag_sq = g @ g
        self.rms_avg = self.rms_avg * (1 - RMS_ALPHA) + mag_sq * RMS_ALPHA
        rms = math.sqrt(self.rms_avg)
        if not self.still:
            if rms < STILL_ENTER_DPS:
                if self.still_timer is None: self.still_timer = self.t_ms
                if self.t_ms - self.still_timer >= STILL_ENTER_MS: self.still = True
            else:
                self.still_timer = None
        elif rms > STILL_EXIT_DPS:
            self.still = False; self.still_timer = None
        if self.still and np.linalg.norm(g) < BIAS_GATE_DPS:
            self.bias += (DT / BIAS_TAU_S) * (raw_dps - self.bias)
            g = raw_dps - self.bias
            g = np.where(np.abs(g) > DEADZONE_DPS, g, 0.0)
        self.angle += g * DT
        self.q = quat_integrate(self.q, g * D2R, DT)
        if self.still:
            self.q = tilt_correct(self.q, acc_g, DT)
        self.cal_sample(g, raw_dps, acc_g)
        if self.cal_state == CAL_DONE and self.addr_pending and self.still:
            self.capture_address()

    def head_angles(self):
        if self.C is None or self.q_addr is None: return None
        return swing_twist_angles(head_quat(self.C, self.q_addr, self.q))


# ---------------- 합성 데이터 ----------------
class World:
    """실제 자세(센서→월드)를 들고 있다가 몸통 좌표 각속도로 움직인다"""
    def __init__(self, R_mount, bias_dps, rng):
        self.q = qnorm(R_mount)            # 어드레스 때 센서→월드
        self.bias = np.asarray(bias_dps, float)
        self.rng = rng
        self.fw = Firmware(self.bias)

    def sense(self, w_body_dps):
        raw = w_body_dps + self.bias + self.rng.normal(0, GYRO_NOISE_DPS, 3)
        raw = np.clip(np.round(raw / GYRO_LSB_DPS) * GYRO_LSB_DPS, -2000, 2000)
        acc = qrot(qconj(self.q), np.array([0, 0, 1.0])) + self.rng.normal(0, ACC_NOISE_G, 3)
        return raw, acc

    def run(self, w_body_dps_fn, secs):
        n = int(round(secs * FS))
        for i in range(n):
            w = w_body_dps_fn(i * DT)
            raw, acc = self.sense(w)
            self.q = quat_integrate(self.q, w * D2R, DT)
            self.fw.step(raw, acc)

    def hold(self, secs):
        self.run(lambda t: np.zeros(3), secs)

    def boot(self):
        raws, accs = [], []
        for _ in range(800):
            r, a = self.sense(np.zeros(3)); raws.append(r); accs.append(a)
        self.fw.boot(np.array(raws), np.array(accs))
        self.hold(1.0)

    def rotate_world_axis(self, axis_w, profile_deg, secs, mix=None):
        """월드 고정 축 둘레로 각도 프로파일 θ(t)를 따라 돈다 (축은 현재 자세에서 몸통 좌표로 바꿔서 줌)
        mix: (축_w, 프로파일) — 다른 축 회전을 더함"""
        axis_w = np.asarray(axis_w, float) / np.linalg.norm(axis_w)
        h = 1e-4
        def wfn(t):
            rate = (profile_deg(t + h) - profile_deg(t - h)) / (2 * h)
            w_w = axis_w * rate
            if mix is not None:
                ax2, prof2 = mix
                w_w = w_w + np.asarray(ax2) / np.linalg.norm(ax2) * (prof2(t + h) - prof2(t - h)) / (2 * h)
            return qrot(qconj(self.q), w_w)    # 월드 각속도 → 몸통 좌표
        self.run(wfn, secs)

    def rotate_body_to(self, q_target_w, secs):
        """현재 자세에서 목표 자세까지 일정 속도로 (몸통 좌표 고정 축)"""
        d = qmul(qconj(self.q), q_target_w)
        if d[0] < 0: d = -d
        ang = 2 * math.acos(min(1.0, d[0]))
        if ang < 1e-9: return
        ax = d[1:] / np.linalg.norm(d[1:])
        rate = ax * ang / secs * R2D
        self.run(lambda t: rate, secs)


def min_jerk(amp_deg, T):
    """사람 손 동작에 가까운 0→amp 이동 (T초, 최대 속도 1.875·amp/T)"""
    return lambda t: amp_deg * (lambda x: 10*x**3 - 15*x**4 + 6*x**5)(min(max(t / T, 0.0), 1.0))


def cycles(amp_deg, n_cycles, period, first_sign=+1):
    """먼저 first_sign 쪽으로 가는 왕복 (0에서 시작해 0으로 끝남)"""
    return lambda t: first_sign * amp_deg * math.sin(2 * math.pi * t / period) * (t < n_cycles * period)


# 오른손 골퍼 어드레스의 실제 헤드 축 (월드)
LIE = 62.0
SHAFT_UP_R = np.array([0, math.cos(LIE * D2R), math.sin(LIE * D2R)])
TRUE_R = {
    "s": -SHAFT_UP_R,                       # 열림(+) 회전축: 샤프트 아래쪽
    "n": np.array([-1.0, 0, 0]),            # 토우 올림(+) 회전축
    "loft": np.array([0, -1.0, 0]),         # 페이스가 하늘(+): 수평 힐-토우선
}
TRUE_R["l"] = np.cross(TRUE_R["n"], TRUE_R["s"])


def random_mount(rng):
    q = rng.normal(size=4)
    return qnorm(q)


def calibrate(world, axes=TRUE_R, oc=None, oc_mix=None, oc_first=+1, amp=25.0, period=2.0, n_cyc=2.5, still_fn=None):
    """2단계 보정 (D35): 멈춤 → 열기·닫기. still_fn: 멈춤 단계 손떨림 (몸통 각속도 함수)"""
    fw = world.fw
    fw.cal_start()
    if still_fn is None:
        world.hold(3.0)
    else:
        world.run(still_fn, 3.0)
    world.rotate_world_axis(axes["s"] if oc is None else oc, cycles(amp, n_cyc, period, oc_first), n_cyc * period, mix=oc_mix)
    world.hold(2.5)
    if VERBOSE:
        for line in fw.log: print("    ", line)
    return fw


def true_in_sensor(world_q_addr, v_w):
    return qrot(qconj(world_q_addr), v_w)


# ---------------- 시나리오 ----------------
def scenario1(rng):
    worst_s = worst_n = 0.0
    fails = 0
    for k in range(20):
        mount = random_mount(rng)
        w = World(mount, rng.uniform(-3, 3, 3), rng)
        w.boot()
        fw = calibrate(w)
        if fw.cal_state != CAL_DONE:
            fails += 1; continue
        s_true = true_in_sensor(mount, TRUE_R["s"])
        n_true = true_in_sensor(mount, TRUE_R["n"])
        worst_s = max(worst_s, vec_angle_deg(fw.s, s_true))
        worst_n = max(worst_n, vec_angle_deg(fw.n, n_true))
    ok = fails == 0 and worst_s <= 2.0 and worst_n <= 2.0
    return ok, f"20개 장착 방향: 실패 {fails}회, s 최대 오차 {worst_s:.2f}°, n 최대 오차 {worst_n:.2f}° (기준 2°)"


def calibrated_world(rng, first=+1):
    mount = random_mount(rng)
    w = World(mount, rng.uniform(-3, 3, 3), rng)
    w.boot()
    fw = calibrate(w, oc_first=first)
    assert fw.cal_state == CAL_DONE, f"보정 실패: {FAIL_NAME[fw.fail]}"
    w.hold(1.0)
    assert fw.q_addr is not None
    return w, fw


def scenario2(rng):
    errs = []
    for _ in range(5):
        w, fw = calibrated_world(rng)
        w.rotate_world_axis(TRUE_R["s"], min_jerk(10.0, 1.0), 1.2)
        w.hold(1.5)
        o, l, n = fw.head_angles()
        errs.append(o - 10.0)
    worst = max(abs(e) for e in errs)
    return worst <= 0.5, f"1초에 10° 열기 5회: open = {', '.join(f'{10+e:.2f}' for e in errs)}° (최대 오차 {worst:.2f}°, 기준 0.5°)"


def extra_slow(rng):
    """참고: 10° 여는 데 걸린 시간별 open (느리면 바이어스로 흡수됨)"""
    res = []
    for T in (0.5, 1.0, 2.0, 4.0):
        w, fw = calibrated_world(rng)
        w.rotate_world_axis(TRUE_R["s"], min_jerk(10.0, T), T + 0.2)
        w.hold(1.5)
        res.append(f"{T:g}초 {fw.head_angles()[0]:.2f}°")
    return None, "10° 열기: " + ", ".join(res)


def big_swing(w):
    """A +150° → B +90° → A −150° → B −90° (월드 축) → 목표 자세(어드레스 + 5° 열림)로 복귀"""
    q_addr_w = w.q.copy()
    A = np.array([0.3, 1.0, 0.2])     # 스윙 면에 가까운 축
    B = np.array([1.0, -0.2, 0.4])
    for ax, deg in [(A, 150), (B, 90), (A, -150), (B, -90)]:
        w.rotate_world_axis(ax, lambda t, d=deg: d * min(t / 0.4, 1.0), 0.45)
    q_target = qmul(qfrom_axis_angle(TRUE_R["s"], 5 * D2R), q_addr_w)   # 월드에서 s축 5° 회전
    w.rotate_body_to(q_target, 0.6)
    w.hold(1.0)


def per_axis_open(fw, angle_before):
    """기존 방식: 축별 적분 각도(센서 좌표)를 헤드 좌표로 바꾼 s 성분"""
    return float((fw.C @ (fw.angle - angle_before))[0])


def scenario3_7(rng):
    errs, old_errs = [], []
    for _ in range(5):
        w, fw = calibrated_world(rng)
        a0 = fw.angle.copy()
        big_swing(w)
        o, l, n = fw.head_angles()
        errs.append(o - 5.0)
        old_errs.append(per_axis_open(fw, a0) - 5.0)
    worst = max(abs(e) for e in errs)
    worst_old = max(abs(e) for e in old_errs)
    r3 = (worst <= 1.0, f"큰 회전 후 5° 열고 복귀 5회: open = {', '.join(f'{5+e:.2f}' for e in errs)}° (최대 오차 {worst:.2f}°, 기준 1°)")
    r7 = (worst > 0 and worst_old > 5 * worst,
          f"같은 경로 축별 적분(기존): open = {', '.join(f'{5+e:.1f}' for e in old_errs)}° (최대 오차 {worst_old:.1f}° vs 쿼터니언 {worst:.2f}°)")
    return r3, r7


def scenario4(rng):
    out = []
    other = np.cross(TRUE_R["s"], TRUE_R["n"]); other /= np.linalg.norm(other)
    # (a) 따로 섞임: 다른 박자 30%
    for frac in (0.30, 0.15, 0.08):
        res_a = []
        for _ in range(3):
            w = World(random_mount(rng), rng.uniform(-3, 3, 3), rng); w.boot()
            fw = calibrate(w, oc_mix=(other, lambda t, f=frac: f * 25 * math.sin(2 * math.pi * t / 1.21 + 1.0) * (t < 5.0)))
            r = fw.results.get("OPENCLOSE_ratio", float('nan'))
            tag = "FAIL" if fw.cal_state == CAL_FAIL else ("WARN" if fw.warn & WARN_MIXED else "GOOD")
            res_a.append((r, tag))
        msg = f"(a) 따로 {frac*100:.0f}%: " + ", ".join(f"비율 {r:.1f}→{t}" for r, t in res_a)
        if frac == 0.30:
            out.append((all(t != "GOOD" for _, t in res_a), msg))
        else:
            out.append((None, msg + " (기준 확인용, 출력만)"))
    # (b) 같은 박자 30%: 축 자체가 기울어짐
    res_b = []
    for _ in range(3):
        mount = random_mount(rng)
        w = World(mount, rng.uniform(-3, 3, 3), rng); w.boot()
        tilted = TRUE_R["s"] + 0.3 * other
        fw = calibrate(w, oc=tilted)
        if fw.cal_state == CAL_DONE:
            s_err = vec_angle_deg(fw.s, true_in_sensor(mount, TRUE_R["s"]))
            tag = "WARN" if fw.warn else "GOOD"
            res_b.append(f"비율 {fw.results['OPENCLOSE_ratio']:.0f}, s 오차 {s_err:.1f}° →{tag}")
        else:
            res_b.append("FAIL:" + FAIL_NAME[fw.fail])
    out.append((None, "(b) 같은 박자 30% (원리상 비율로 못 잡음, 출력만): " + " | ".join(res_b)))
    return out


def scenario5(rng):
    """샤프트 축을 수직으로 세워 돌림 → 토우 축을 못 구하니 FAIL(5)"""
    w = World(random_mount(rng), rng.uniform(-3, 3, 3), rng); w.boot()
    fw = calibrate(w, axes={"s": np.array([0, 0.05, -1.0])})
    ok = fw.cal_state == CAL_FAIL and fw.fail == 5
    return ok, f"수직 축 둘레로 돌림: 상태 {STATE_NAME[fw.cal_state]}, 사유 '{FAIL_NAME[fw.fail]}', s-중력 {fw.results.get('s_g_deg', float('nan')):.1f}°"


def scenario9(rng):
    """쉬운 보정: 느린 동작·작은 동작·중간에 멈춤·손떨림에도 통과하고 10° 열기가 맞는가"""
    out = []
    def check(name, **kw):
        mount = random_mount(rng)
        w = World(mount, rng.uniform(-3, 3, 3), rng); w.boot()
        pause = kw.pop("pause", False)
        fw = w.fw
        if pause:
            fw.cal_start(); w.hold(3.0)
            w.rotate_world_axis(TRUE_R["s"], cycles(15, 0.5, 2.0), 1.0)   # 반 왕복(15°)만 하고
            w.hold(3.0)                                                    # 3초 멈춤 → 실패하면 안 됨
            mid = STATE_NAME[fw.cal_state]
            w.rotate_world_axis(TRUE_R["s"], cycles(15, 2.0, 2.0), 4.0)    # 이어서 왕복
            w.hold(2.5)
            name += f" (멈춤 중 상태 {mid})"
        else:
            fw = calibrate(w, **kw)
        if fw.cal_state != CAL_DONE:
            out.append((False, f"{name}: FAIL {FAIL_NAME[fw.fail]}")); return
        w.hold(1.0)
        w.rotate_world_axis(TRUE_R["s"], min_jerk(10.0, 1.0), 1.2); w.hold(1.5)
        o = fw.head_angles()[0]
        n_err = vec_angle_deg(fw.n, true_in_sensor(mount, TRUE_R["n"]))
        out.append((abs(o - 10) <= 0.5 and n_err <= 2.0,
                    f"{name}: 비율 {fw.results['OPENCLOSE_ratio']:.0f}, 10° 열기 → {o:.2f}°, n 오차 {n_err:.2f}°"))
    check("느리게 ±15° 4초 왕복 2번 (최대 초당 24°)", amp=15, period=4.0, n_cyc=2.0)
    check("작게 ±10° 1초 왕복 2번", amp=10, period=1.0, n_cyc=2.0)
    check("반 왕복 → 3초 멈춤 → 이어서", pause=True)
    trem_ax = rng.normal(size=3)
    check("멈춤 단계 손떨림 초당 4° (6Hz)", still_fn=lambda t: 4.0 * math.sin(2 * math.pi * 6 * t) * trem_ax / np.linalg.norm(trem_ax))
    return out


def scenario6(rng):
    w, fw = calibrated_world(rng, first=-1)   # 닫기 먼저
    w.rotate_world_axis(TRUE_R["s"], min_jerk(10.0, 1.0), 1.2)   # 실제로는 10° 열기
    w.hold(1.5)
    o, l, n = fw.head_angles()
    ok = abs(o + 10.0) < 0.5
    return ok, f"닫기 먼저 보정 후 실제 10° 열기: open = {o:.2f}° (부호 반대가 의도대로, 처음엔 먼저 열기로 안내)"


def extra_drift(rng):
    """참고: 보정 후 정지 1분·3분 open 변화 (잡음과 바이어스 EMA, 데드존만 — 실제 드리프트는 실기기에서)"""
    w, fw = calibrated_world(rng)
    o0 = fw.head_angles()[0]
    w.hold(60.0); o1 = fw.head_angles()[0]
    w.hold(120.0); o3 = fw.head_angles()[0]
    return None, f"정지 1분 {o1-o0:+.3f}°, 3분 {o3-o0:+.3f}° (시뮬레이션 잡음 모델 기준, 실기기 측정 필요)"


def extra_lefty(rng):
    """참고: 왼손 골퍼 축으로 보정 → s-중력 각도와 부호"""
    shaft_up = np.array([0, -math.cos(LIE * D2R), math.sin(LIE * D2R)])
    axes = {"s": shaft_up, "n": np.array([1.0, 0, 0]), "loft": np.array([0, -1.0, 0])}
    w = World(random_mount(rng), rng.uniform(-3, 3, 3), rng); w.fw_mount = w.q.copy(); w.boot()
    fw = calibrate(w, axes=axes)
    if fw.cal_state != CAL_DONE:
        return False, f"왼손 보정 실패: {FAIL_NAME[fw.fail]}"
    n_err = vec_angle_deg(fw.n, true_in_sensor(w.fw_mount, axes["n"])) if hasattr(w, "fw_mount") else float("nan")
    ok = fw.results["s_g_deg"] > 90 and fw.results["det"] > 0.99 and n_err <= 2.0
    return ok, f"왼손 골퍼: s-중력 {fw.results['s_g_deg']:.1f}°, det {fw.results['det']:.3f}, n 오차 {n_err:.2f}°"


def mat_to_quat(R):
    """회전 행렬(열 = 센서 축의 월드 방향) → 쿼터니언 [w, x, y, z]"""
    t = R[0, 0] + R[1, 1] + R[2, 2]
    if t > 0:
        w = math.sqrt(1 + t) / 2
        return qnorm(np.array([w, (R[2, 1] - R[1, 2]) / (4 * w), (R[0, 2] - R[2, 0]) / (4 * w), (R[1, 0] - R[0, 1]) / (4 * w)]))
    i = int(np.argmax([R[0, 0], R[1, 1], R[2, 2]]))
    j, k = (i + 1) % 3, (i + 2) % 3
    v = math.sqrt(1 + R[i, i] - R[j, j] - R[k, k]) / 2
    q = np.zeros(4); q[1 + i] = v
    q[0] = (R[k, j] - R[j, k]) / (4 * v); q[1 + j] = (R[j, i] + R[i, j]) / (4 * v); q[1 + k] = (R[k, i] + R[i, k]) / (4 * v)
    return qnorm(q)


def back_mount(turn_deg, tilt_deg=0.0):
    """헤드 뒷면에 평평하게 붙인 보드 (보드 수직 Z = 타깃선 방향, 보드 X = 샤프트 위쪽)를
    보드 면 안에서 turn_deg만큼 돌려 붙임. tilt_deg = 뒷면이 평평하지 않아 비스듬히 붙은 양 (보드 X축 둘레)"""
    x = SHAFT_UP_R / np.linalg.norm(SHAFT_UP_R)
    z = np.array([1.0, 0, 0])
    y = np.cross(z, x)
    base = mat_to_quat(np.column_stack([x, y, z]))
    q = qmul(base, qfrom_axis_angle(np.array([0, 0, 1.0]), turn_deg * D2R))
    return qmul(q, qfrom_axis_angle(np.array([1.0, 0, 0]), tilt_deg * D2R))


def scenario8(rng):
    """센서를 90°씩 돌려 다시 붙이고 다시 보정 → 10° 열기가 매번 10° ± 0.5°, 서로 차이 0.5° 이내"""
    res = []
    for turn, tilt in [(0, 0), (90, 0), (180, 0), (270, 0), (90, 15)]:
        mount = back_mount(turn, tilt)
        w = World(mount, rng.uniform(-3, 3, 3), rng); w.boot()
        fw = calibrate(w)
        if fw.cal_state != CAL_DONE:
            res.append((turn, tilt, float('nan'), "FAIL:" + FAIL_NAME[fw.fail])); continue
        w.hold(1.0)
        w.rotate_world_axis(TRUE_R["s"], min_jerk(10.0, 1.0), 1.2)
        w.hold(1.5)
        res.append((turn, tilt, fw.head_angles()[0], "GOOD" if not fw.warn else f"경고 {fw.warn:#x}"))
    opens = [o for _, _, o, _ in res]
    ok = all(math.isfinite(o) and abs(o - 10) <= 0.5 for o in opens) and max(opens) - min(opens) <= 0.5
    msg = ", ".join(f"{t}°{'+기울기 ' + str(k) + '°' if k else ''} {o:.2f}° ({g})" for t, k, o, g in res)
    return ok, f"뒷면에 붙이고 돌린 방향별 10° 열기: {msg} (기준 10 ± 0.5°, 서로 차이 {max(opens) - min(opens):.2f}°)"


def main():
    rng = np.random.default_rng(20261128)
    rows = []
    rows.append(("1", "무작위 장착 20가지 → s, n 2° 이내", *scenario1(rng)))
    rows.append(("2", "보정 후 10° 열기 → 10° ± 0.5°", *scenario2(rng)))
    r3, r7 = scenario3_7(rng)
    rows.append(("3", "큰 회전 후 5° 열고 복귀 → 5° ± 1°", *r3))
    for ok, msg in scenario4(rng):
        rows.append(("4", "보정 동작에 다른 축 30% 섞음", ok, msg))
    rows.append(("5", "샤프트 축이 수직 → FAIL", *scenario5(rng)))
    rows.append(("6", "닫기 먼저 → 부호 반대", *scenario6(rng)))
    rows.append(("7", "축별 적분(기존) 오차 비교", *r7))
    rows.append(("8", "센서를 90°씩 돌려 다시 붙이고 다시 보정 → 10° ± 0.5°", *scenario8(rng)))
    for ok, msg in scenario9(rng):
        rows.append(("9", "쉬운 보정 (느림·작음·멈춤·손떨림)", ok, msg))
    rows.append(("참고", "왼손 골퍼", *extra_lefty(rng)))
    rows.append(("참고", "10° 여는 속도별", *extra_slow(rng)))
    rows.append(("참고", "고정 기준 정지 드리프트", *extra_drift(rng)))

    print("| # | 시나리오 | 결과 | 수치 |")
    print("|---|---|---|---|")
    all_ok = True
    for num, name, ok, msg in rows:
        mark = "통과" if ok else ("출력만" if ok is None else "실패")
        if ok is False: all_ok = False
        print(f"| {num} | {name} | {mark} | {msg} |")
    print()
    print("전체:", "통과" if all_ok else "실패 있음")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
