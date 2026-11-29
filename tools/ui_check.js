// face_monitor.html 화면 확인 (jsdom + @napi-rs/canvas). 준비: 빈 폴더에서 npm install jsdom@24.1.3 @napi-rs/canvas@0.1.65 --legacy-peer-deps
// 실행: NODE_PATH=<그 폴더>/node_modules node tools/ui_check.js face_monitor.html docs
const fs = require('fs'), path = require('path');
const { JSDOM, VirtualConsole } = require('jsdom');
const { createCanvas } = require('@napi-rs/canvas');
const [htmlPath, outDir] = process.argv.slice(2);
const html = fs.readFileSync(htmlPath, 'utf8');
const sleep = ms => new Promise(r => setTimeout(r, ms));
let fails = 0;
function check(name, cond, extra) { console.log((cond ? 'OK  ' : 'FAIL') + ' ' + name + (extra !== undefined ? ' → ' + extra : '')); if (!cond) fails++; }

// home = true: 연습 고리 홈 화면 그대로. 아니면 예전 기능 확인을 위해 모니터 화면으로 옮김 (11/29부터 첫 화면 = 홈)
function makeDom(query, bluetooth, home) {
  const errors = [];
  const vc = new VirtualConsole();
  vc.on('jsdomError', e => errors.push(String(e.stack || e)));
  vc.on('error', e => errors.push(String(e)));
  const dom = new JSDOM(html, {
    url: 'file://' + path.resolve(htmlPath) + query, runScripts: 'dangerously', pretendToBeVisual: true, virtualConsole: vc,
    beforeParse(w) {
      w.HTMLCanvasElement.prototype.getContext = function () {
        if (!this._c || this._c.width !== this.width || this._c.height !== this.height) this._c = createCanvas(this.width || 1, this.height || 1);
        return this._c.getContext('2d');
      };
      Object.defineProperty(w.HTMLCanvasElement.prototype, 'clientWidth', { get() { return 380; } });
      Object.defineProperty(w.HTMLCanvasElement.prototype, 'clientHeight', { get() { return 340; } });
      w.devicePixelRatio = 2;
      w.confirm = () => true;
      if (bluetooth) Object.defineProperty(w.navigator, 'bluetooth', { value: bluetooth(w) });
    },
  });
  if (!home) dom.window.setMode('monitor');
  return { dom, w: dom.window, d: dom.window.document, errors };
}
const vis = (d, id) => { let e = d.getElementById(id); while (e) { if (e.hidden) return false; e = e.parentElement; } return true; };
const txt = (d, id) => d.getElementById(id).textContent.trim();
function savePng(d, name) {
  const cv = d.getElementById('view3d');
  if (!cv._c) return false;
  fs.writeFileSync(path.join(outDir, name), cv._c.toBuffer('image/png'));
  return true;
}

// 가짜 Web Bluetooth: FaceBLE01(헤드 특성 없음) 또는 FaceBLE02
function fakeBT(withHead) {
  return function (w) {
    const chars = {};
    function ch(uuid, valueFn) {
      const c = new w.EventTarget();
      c.value = valueFn();
      c.startNotifications = async () => c;
      c.readValue = async () => valueFn();
      c.writeValueWithResponse = async (buf) => { c.lastWrite = Array.from(buf); };
      c.push = (dv) => { c.value = dv; c.dispatchEvent(new w.Event('characteristicvaluechanged')); };
      chars[uuid] = c;
      return c;
    }
    const f32 = (arr, bytes = []) => { const dv = new DataView(new ArrayBuffer(bytes.length + arr.length * 4)); bytes.forEach((b, i) => dv.setUint8(i, b)); arr.forEach((v, i) => dv.setFloat32(bytes.length + i * 4, v, true)); return dv; };
    ch('19b10001-e8f2-537e-4f6c-d104768a1214', () => f32([1.5, -2.5, 4.0]));
    ch('19b10002-e8f2-537e-4f6c-d104768a1214', () => new DataView(new Uint8Array([1]).buffer));
    ch('19b10003-e8f2-537e-4f6c-d104768a1214', () => f32([3.95]));
    if (withHead) {
      ch('19b10004-e8f2-537e-4f6c-d104768a1214', () => f32([1, 0, 0, 0]));
      ch('19b10005-e8f2-537e-4f6c-d104768a1214', () => f32([NaN, NaN, NaN]));
      ch('19b10006-e8f2-537e-4f6c-d104768a1214', () => f32([NaN, NaN, 0, 0, 0], [0, 0]));
      ch('19b10007-e8f2-537e-4f6c-d104768a1214', () => new DataView(new Uint8Array([0]).buffer));
    }
    w._chars = chars; w._f32 = f32;
    const service = { getCharacteristic: async (u) => { if (!chars[u]) throw new Error('NotFoundError ' + u); return chars[u]; } };
    const device = new w.EventTarget();
    device.gatt = { connected: true, connect: async () => ({ getPrimaryService: async () => service }), disconnect() {} };
    return { requestDevice: async () => device };
  };
}

(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  // ===== 1. 시뮬레이션 모드 =====
  let { w, d, errors } = makeDom('?sim=1');
  await sleep(100);
  check('시뮬레이션 막대 보임', vis(d, 'simBar'));
  d.getElementById('connectBtn').click(); await sleep(200);
  check('연결 후 "보정 필요" 표시', vis(d, 'calNeed') && !vis(d, 'heroBox'));
  check('3D 탭 보임', vis(d, 'tab3d'));
  check('디버그(X/Y/Z) 접힘', d.getElementById('debugBox').open === false);
  d.getElementById('calStartBtn').click(); await sleep(300);
  check('보정 1단계 안내', vis(d, 'calCard') && txt(d, 'calText').includes('어드레스'), txt(d, 'calText'));
  await sleep(2200);
  check('보정 2단계 안내', txt(d, 'calText').includes('열고'), txt(d, 'calText'));
  await sleep(4000);
  check('보정 3단계 안내', txt(d, 'calText').includes('토우'), txt(d, 'calText'));
  await sleep(4000);
  check('보정 4단계 안내', txt(d, 'calText').includes('하늘'), txt(d, 'calText'));
  await sleep(4200);
  check('보정 완료 + 어드레스 대기 문구', txt(d, 'calText') === '보정 완료' && txt(d, 'calSub').includes('어드레스 자세로 멈추면'), txt(d, 'calGrade'));
  await sleep(1300);
  check('품질 GOOD 표시', txt(d, 'calGrade') === 'GOOD', txt(d, 'calSub').slice(0, 60));
  check('큰 숫자 = Face Open (헤드 기준)', vis(d, 'heroBox') && txt(d, 'heroLabel').includes('헤드'), txt(d, 'heroValue'));
  d.getElementById('calCloseBtn').click(); await sleep(100);
  check('결과 카드 닫기', !vis(d, 'calCard'));
  d.querySelector('[data-sim="pose-open"]').click(); await sleep(1500);
  check('open +10° → 큰 숫자 +10.0°, 오픈', txt(d, 'heroValue') === '+10.0°' && txt(d, 'heroJudge') === '오픈', txt(d, 'heroValue') + ' ' + txt(d, 'heroJudge'));
  check('로프트·라이 작은 숫자', vis(d, 'heroSub') && txt(d, 'heroSub').includes('로프트'), txt(d, 'heroSub'));
  const swingsBefore = d.querySelectorAll('#swingList .swing-item').length;
  check('pose 이동이 스윙 기록으로 남음 (+10)', swingsBefore >= 1, d.querySelector('#swingList').textContent.slice(0, 40));
  // 3D
  d.querySelector('[data-mode="view3d"]').click(); await sleep(400);
  check('3D 탭 그림 (안내 문구 숨김)', !vis(d, 'view3dMsg') && txt(d, 'view3dNums').includes('open'), txt(d, 'view3dNums'));
  for (const v of ['golfer', 'top', 'front']) {
    d.querySelector(`[data-view="${v}"]`).click(); await sleep(150);
    check('3D 저장 open+10 ' + v, savePng(d, `v040_3d_open10_${v}.png`));
  }
  d.querySelector('[data-sim="pose-zero"]').click(); await sleep(1500);
  d.querySelector('[data-view="top"]').click(); await sleep(150); savePng(d, 'v040_3d_zero_top.png');
  d.querySelector('[data-view="golfer"]').click(); await sleep(150); savePng(d, 'v040_3d_zero_golfer.png');
  d.querySelector('[data-sim="pose-loft"]').click(); await sleep(1500); savePng(d, 'v040_3d_loft10_golfer.png');
  d.querySelector('[data-view="front"]').click(); await sleep(150); savePng(d, 'v040_3d_loft10_front.png');
  d.querySelector('[data-sim="pose-lie"]').click(); await sleep(1500); savePng(d, 'v040_3d_lie10_front.png');
  d.querySelector('[data-sim="pose-zero"]').click(); await sleep(1500); savePng(d, 'v040_3d_zero_front.png');
  d.querySelector('[data-mode="monitor"]').click(); await sleep(100);
  // 스윙
  d.querySelector('[data-sim="pose-zero"]').click(); await sleep(1500);
  const n0 = d.querySelectorAll('#swingList .swing-item').length;
  d.querySelector('[data-sim="wiggle"]').click(); await sleep(3000);
  const items = d.querySelectorAll('#swingList .swing-item');
  const rec = items[0] ? parseFloat(items[0].querySelector('.swing-angle').textContent) : NaN;
  check('스윙 1번 → 기록 추가 (0에서 출발, 약 3° 열린 채 끝)', items.length > n0 && rec > 2 && rec < 3.5, items[0] && items[0].textContent);
  // 풀스윙 → 스윙 필름
  d.querySelector('[data-mode="view3d"]').click(); await sleep(200);
  d.querySelector('[data-sim="swing"]').click(); await sleep(2600);
  const cells = d.querySelectorAll('#filmStrip .film-cell');
  check('풀스윙 → 필름 8컷', vis(d, 'filmBox') && cells.length === 8, cells.length);
  check('회전량으로 단계 구분 (자동)', txt(d, 'filmInfo').includes('회전량'), txt(d, 'filmInfo'));
  const names = Array.from(cells).map(c => c.querySelector('.film-name').textContent);
  check('컷 이름: 어드레스 … 톱 … 임팩트 … 피니시', names[0] === '어드레스' && names[3] === '톱' && names[5].startsWith('임팩트') && names[7] === '피니시', names.join(' / '));
  const vals = Array.from(cells).map(c => parseFloat(c.querySelector('.film-val').textContent));
  check('톱에서 열림(+), 임팩트 근처 작음, 피니시 닫힘(−)', vals[3] > 20 && Math.abs(vals[5]) < 12 && vals[7] < -30, vals.join(', '));
  savePng(d, 'film_main.png');
  cells[5].click(); await sleep(300);
  check('임팩트 컷 누르면 3D가 그 자세로 멈춤', txt(d, 'view3dNums').includes('필름 임팩트'), txt(d, 'view3dNums').slice(0, 40));
  d.getElementById('filmPlayBtn').click(); await sleep(400);
  check('슬로 재생 표시', txt(d, 'view3dNums').includes('재생'), txt(d, 'view3dNums').slice(0, 30));
  d.getElementById('filmLiveBtn').click(); await sleep(200);
  d.querySelector('[data-mode="monitor"]').click(); await sleep(100);
  d.querySelector('[data-sim="pose-zero"]').click(); await sleep(1500);
  // 영점(어드레스 다시)
  d.getElementById('zeroBtn').click(); await sleep(1200);
  check('영점 → 어드레스 다시 잡고 0°', txt(d, 'heroValue') === '0.0°' || txt(d, 'heroValue') === '-0.0°', txt(d, 'heroValue'));
  // 실패
  d.querySelector('[data-sim="fail"]').click(); await sleep(200);
  check('보정 실패 카드 + 사유', txt(d, 'calGrade') === 'FAIL' && txt(d, 'calSub').includes('섞였'), txt(d, 'calSub'));
  d.getElementById('calCloseBtn').click(); await sleep(100);
  check('실패 닫으면 "보정 필요"', vis(d, 'calNeed'));
  // 레퍼런스·연습 탭이 깨지지 않는지
  d.querySelector('[data-mode="reference"]').click(); await sleep(100);
  check('레퍼런스 탭 열림', vis(d, 'panel-reference'));
  d.querySelector('[data-mode="practice"]').click(); await sleep(100);
  check('연습 탭 열림', vis(d, 'panel-practice'));
  check('시뮬레이션 중 스크립트 오류 없음', errors.length === 0, errors.join(' | ').slice(0, 300));
  w.close();

  // ===== 2. FaceBLE01에 연결 (새 특성 없음) =====
  ({ w, d, errors } = makeDom('', fakeBT(false)));
  await sleep(100);
  d.getElementById('connectBtn').click(); await sleep(400);
  w._chars['19b10001-e8f2-537e-4f6c-d104768a1214'].push(w._f32([1.5, -2.5, 4.0])); await sleep(50);
  check('[FaceBLE01] 큰 숫자 = Z (+4.0°)', vis(d, 'heroBox') && txt(d, 'heroValue') === '+4.0°' && txt(d, 'heroLabel') === 'Face Angle', txt(d, 'heroValue'));
  check('[FaceBLE01] 3D 탭·보정 UI 숨김', !vis(d, 'tab3d') && !vis(d, 'calNeed') && !vis(d, 'calCard'));
  check('[FaceBLE01] X/Y 보임 (디버그 펼침)', d.getElementById('debugBox').open === true && txt(d, 'ax') === '1.5°');
  check('[FaceBLE01] 배터리 표시', txt(d, 'batLabel') === '3.95V');
  check('[FaceBLE01] 오류 없음', errors.length === 0, errors.join(' | ').slice(0, 300));
  w.close();

  // ===== 3. FaceBLE02에 연결 (가짜 장치) =====
  ({ w, d, errors } = makeDom('', fakeBT(true)));
  await sleep(100);
  d.getElementById('connectBtn').click(); await sleep(400);
  check('[FaceBLE02] 보정 전 "보정 필요"', vis(d, 'calNeed'));
  d.getElementById('calStartBtn').click(); await sleep(100);
  const ctl = w._chars['19b10007-e8f2-537e-4f6c-d104768a1214'];
  check('[FaceBLE02] 보정 시작 → 제어 특성에 1 쓰기', ctl.lastWrite && ctl.lastWrite[0] === 1, JSON.stringify(ctl.lastWrite));
  const cal = w._chars['19b10006-e8f2-537e-4f6c-d104768a1214'];
  cal.push(w._f32([4.5, 151.8, -0.88, 0.47, 0], [5, 0x04 | 0x80])); await sleep(50);
  check('[FaceBLE02] 완료+부호 경고 표시', txt(d, 'calSub').includes('반대로'), txt(d, 'calGrade'));
  cal.push(w._f32([4.5, 151.8, -0.88, 0.47, 0], [5, 0x04])); await sleep(50);
  w._chars['19b10005-e8f2-537e-4f6c-d104768a1214'].push(w._f32([-3.25, 1, 2])); await sleep(50);
  check('[FaceBLE02] 헤드 각도 수신 → 큰 숫자 -3.3° 클로즈', txt(d, 'heroValue') === '-3.3°' && txt(d, 'heroJudge') === '클로즈', txt(d, 'heroValue'));
  d.getElementById('zeroBtn').click(); await sleep(50);
  check('[FaceBLE02] 영점 → 제어 특성에 3 쓰기', ctl.lastWrite[0] === 3);
  check('[FaceBLE02] 오류 없음', errors.length === 0, errors.join(' | ').slice(0, 300));
  w.close();

  // ===== 4. 연습 고리 (홈 → 실험 → 치는 중 → 확인 → 일지 → 홈) =====
  ({ w, d, errors } = makeDom('?sim=1', null, true));
  await sleep(200);
  const pvTxt = id => d.getElementById(id).textContent;
  const clickText = (root, t) => { const b = Array.from(d.querySelectorAll('#' + root + ' button')).find(x => x.textContent.includes(t)); if (b) b.click(); return !!b; };
  check('[연습] 첫 화면 = 홈, 예전 탭 줄 숨김', vis(d, 'pv-home') && !vis(d, 'legacyTabs') && !vis(d, 'panel-monitor'));
  check('[연습] 홈: 아래 고정 [새 실험 · 그냥 치기] + 필터 토글', !!d.querySelector('#pv-home .pv-dock') && pvTxt('pv-home').includes('새 실험') && pvTxt('pv-home').includes('그냥 치기') && d.querySelectorAll('#pv-home .pv-fbar button').length === 7);
  check('[연습] 홈: 기록 없으면 안내', pvTxt('pv-home').includes('아직 기록이 없어요'));
  check('[연습] 홈: 연결 안 됐을 땐 보정 줄 없음', pvTxt('pvSensor') === '');
  w.simConnect(); w.eval('simCal(CAL_DONE, 0, 3.2, 28.0); calResultShown = true; renderCal();'); await sleep(1700);
  check('[연습] 연결·보정 후 보정 줄 사라짐', pvTxt('pvSensor') === '', pvTxt('pvSensor'));
  clickText('pv-home', '새 실험'); await sleep(50);
  check('[연습] 실험 만들기 화면: 입력 + 시작만', vis(d, 'pv-exp') && !!d.getElementById('pvExpText') && d.querySelectorAll('#pv-exp .pv-btn').length === 1);
  clickText('pv-exp', '시작'); await sleep(50);
  check('[연습] 빈 실험 문장은 시작 안 됨', vis(d, 'pv-exp'));
  d.getElementById('pvExpText').value = '왼손 등을 덜 돌려 본다';
  clickText('pv-exp', '시작'); await sleep(50);
  check('[연습] 치는 중 화면 + 실험 문장', vis(d, 'pv-hit') && pvTxt('pv-hit').includes('왼손 등을 덜 돌려 본다') && pvTxt('pv-hit').includes('스윙하세요'));
  const swing = async off => { w.eval('simPose={open:0,loft:0,lie:0};simGoal={open:0,loft:0,lie:0};simOff=' + off + ';simSwing={start:performance.now()+500};'); await sleep(3000); };
  await swing(1.0);
  check('[연습] 스윙 → "방금 페이스는?"', pvTxt('pv-hit').includes('방금 페이스는?'), pvTxt('pv-hit').slice(0, 80));
  check('[연습] 예측 버튼은 3개만 (확신도·건너뛰기 없음)', d.querySelectorAll('#pv-hit .pv-pred button').length === 3 && !d.querySelector('#pv-hit .pv-skip'));
  clickText('pv-hit', '열림'); await sleep(30);
  const s1 = w.eval('pvData.swings[pvData.swings.length-1]');
  const huge = d.querySelector('#pv-hit .pv-huge');
  check('[연습] 공개: 큰 숫자 = 기록된 임팩트', huge && huge.textContent === w.pvFmt(s1.imp) && s1.pred === 'o' && s1.shown, huge && huge.textContent);
  check('[연습] 곡선 40점 저장', s1.curve.length === 40 && s1.ti > 0.3 && s1.ti < 0.9, s1.ti);
  w.eval("pvData.set.fb = 'five'");
  await swing(-3.0);
  clickText('pv-hit', '닫힘'); await sleep(30);
  check('[연습] 5번마다: 결과 숨김 🙈', pvTxt('pv-hit').includes('이번엔 숨김'));
  check('[연습] 숨긴 스윙은 확인 전까지 가림', w.eval('pvMasked(pvData.swings[pvData.swings.length-1])') === true);
  check('[연습] 숨김: 이유 한 줄', pvTxt('pv-hit').includes('5번마다'));
  clickText('pv-hit', '닫힘'); // (없는 버튼이면 무시)
  d.querySelector('#pv-hit .pv-more').click(); await sleep(30);
  check('[연습] 이번 기록 펼치기: 2줄, 숨긴 값은 🙈', d.querySelectorAll('#pv-hit .pv-line').length === 2 && pvTxt('pv-hit').includes('🙈'));
  clickText('pv-hit', '끝내고 확인'); await sleep(30);
  check('[연습] 확인: 흩어짐·예측 한 줄', d.getElementById('pv-confirm').textContent.includes('흩어짐'));
  check('[연습] 확인 화면: 그래프 + 평균 한 줄 + 판단 3개', vis(d, 'pv-confirm') && !!d.getElementById('pvCmp') && pvTxt('pv-confirm').includes('평균') && d.querySelectorAll('#pvVerdict button').length === 3);
  clickText('pv-confirm', '좋았음'); d.getElementById('pvExpMemo').value = '손목보다 몸이 먼저';
  clickText('pv-confirm', '저장'); await sleep(30);
  const e1 = w.eval('pvData.exps[0]');
  check('[연습] 실험 끝: 판단·메모 저장', !!e1.ended && e1.verdict === 'ok' && e1.memo === '손목보다 몸이 먼저');
  check('[연습] 일지: 끝난 실험은 숨긴 값도 공개', vis(d, 'pv-journal') && !pvTxt('pv-journal').includes('🙈') && pvTxt('pv-journal').includes('좋았음'));
  const ta = d.getElementById('pvNext'); ta.value = '템포를 빠르게 해도 되는지'; ta.dispatchEvent(new w.Event('change'));
  clickText('pv-journal', '홈으로'); await sleep(30);
  check('[연습] 홈 = 날짜별 기록 (그래프는 토글)', d.querySelectorAll('#pv-home .pv-day').length === 1 && !d.getElementById('pvGrowth'));
  clickText('pv-home', '그래프'); await sleep(30);
  check('[연습] 그래프 토글 켜기', !!d.getElementById('pvGrowth'));
  clickText('pv-home', '실험'); await sleep(30);
  check('[연습] 실험 토글: 실험 가지', d.querySelectorAll('#pv-home .pv-node').length === 1);
  clickText('pv-home', '새 실험'); await sleep(30);
  check('[연습] 실험 만들기: 일지의 "다음에 해 볼 것" 제안', pvTxt('pv-exp').includes('템포를 빠르게 해도 되는지'));
  d.querySelector('#pv-exp .pv-past').click(); await sleep(30);
  check('[연습] 제안 누르면 문장 채움', d.getElementById('pvExpText').value === '템포를 빠르게 해도 되는지');
  w.setMode('settings'); await sleep(30);
  check('[연습] 설정: 빈도 4개 + 예전 기능', d.querySelectorAll('#pv-settings .pv-seg')[0].querySelectorAll('button').length === 4 && d.querySelectorAll('#pv-settings .pv-seg')[1].querySelectorAll('button').length === 2 && pvTxt('pv-settings').includes('연습 (8구간)'));
  clickText('pv-settings', '모니터'); await sleep(30);
  check('[연습] 예전 기능 → 탭 줄 + ⌂ 홈', vis(d, 'panel-monitor') && vis(d, 'legacyTabs') && pvTxt('legacyTabs').includes('홈'));
  check('[연습] 오류 없음', errors.length === 0, errors.join(' | ').slice(0, 400));
  w.close();

  ({ w, d, errors } = makeDom('?sim=1&demo=practice', null, true));
  await sleep(300);
  check('[연습 시연] 가짜 기록 → 홈에 날짜 카드', w.eval('pvData.swings.length') > 80 && d.querySelectorAll('#pv-home .pv-day').length === 8, d.querySelectorAll('#pv-home .pv-day').length);
  clickText('pv-home', '2주'); await sleep(30);
  clickText('pv-home', '실험'); await sleep(30);
  check('[연습 시연] 실험 가지 들여쓰기', d.querySelectorAll('#pv-home .pv-node').length === 7 && pvTxt('pv-home').includes('↳'));
  w.pvOpenDay(w.pvDay(Date.now())); await sleep(30);
  check('[연습 시연] 오늘 일지: 점 흐름 + 실험 줄', !!d.getElementById('pvDay') && d.querySelectorAll('#pv-journal .pv-exps .r').length >= 1);
  check('[연습 시연] 일지: 스윙 목록은 접혀 있음', d.querySelectorAll('#pv-journal .pv-line').length === 0);
  d.querySelector('#pv-journal .pv-more').click(); await sleep(30);
  const nLines = d.querySelectorAll('#pv-journal .pv-line').length;
  check('[연습 시연] 스윙 N개 › 펼치기', nLines > 5, nLines);
  d.querySelector('#pv-journal .pv-line').click(); await sleep(30);
  const baseBtn = Array.from(d.querySelectorAll('#pv-journal button')).find(b => b.textContent.includes('기준'));
  baseBtn.click(); await sleep(30);
  const baseId = w.eval('pvData.set.base');
  check('[연습 시연] 📌 기준 지정', !!baseId && w.eval('pvData.swings[pvData.swings.length-1].id') === baseId);
  d.querySelectorAll('#pv-journal .pv-line input')[1].click(); d.querySelectorAll('#pv-journal .pv-line input')[2].click(); await sleep(30);
  check('[연습 시연] 곡선 겹치기', !!d.getElementById('pvOverlay'));
  // 새 실험: 지난 실험 이어 쓰기 → 치는 중: 확신도(설정), 📌 기준 대비
  const film = open => 'pvOnFilm((function(){ const n=36, sm=[]; for(let i=0;i<n;i++) sm.push({open: simPoseOff(1.55*i/(n-1), ' + (open - 3) + ').open});' +
    ' const cuts=[0,1,2,3,4,5,6,7].map(()=>({open:0,loft:0,lie:0,i:0,t:0})); cuts[5]={open:' + open + ',loft:0,lie:0,i:25,t:1100}; return {auto:true,impactIdx:5,cuts:cuts,samples:sm,peak:1300,dur:1550}; })())';
  w.pvNewExp(''); await sleep(30);
  d.querySelector('#pv-exp .pv-more').click(); await sleep(30);
  const pasts = d.querySelectorAll('#pv-exp .pv-past');
  pasts[pasts.length - 1].click(); await sleep(30);
  check('[연습 시연] 지난 실험 이어 쓰기 → 부모 연결', !!w.eval('pvExpDraft.parent') && txt(d, 'pvExpParent').includes('이어 쓰는 실험'));
  w.pvCreateExp(); await sleep(30);
  check('[연습 시연] 이어 쓴 실험 저장', !!w.eval('pvActiveExp().parent'));
  w.eval("pvData.set.fb = 'every'; pvData.set.conf = true"); w.eval(film(1.5)); await sleep(30);
  clickText('pv-hit', '스퀘어'); await sleep(30);
  check('[연습 시연] 설정에서 켜면 확신도 묻기', d.querySelectorAll('#pv-hit .pv-conf button').length === 2);
  clickText('pv-hit', '애매'); await sleep(30);
  const sl = w.eval('pvData.swings[pvData.swings.length-1]');
  check('[연습 시연] 확신도 저장 + 공개', sl.conf === 'unsure' && sl.pred === 's' && !!d.querySelector('#pv-hit .pv-huge'));
  check('[연습 시연] 📌 기준 대비 한 줄 + 곡선', pvTxt('pv-hit').includes('기준 대비') && !!d.getElementById('pvBaseCv'));
  check('[연습 시연] 오류 없음', errors.length === 0, errors.join(' | ').slice(0, 400));
  w.close();

  console.log(fails ? `\n실패 ${fails}개` : '\n전부 통과');
  process.exit(fails ? 1 : 0);
})();
