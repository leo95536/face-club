// three.js 헤드 모델 방향 검사 (렌더링 없이 행렬만). 준비: tools/ui_check.js와 같은 node_modules(jsdom)
// 실행: NODE_PATH=<node_modules 폴더> node tools/three_check.js face_monitor.html vendor/three-r149.min.js
const fs = require('fs');
const { JSDOM, VirtualConsole } = require('jsdom');
const [htmlPath, threePath] = process.argv.slice(2);
const T = require(require('path').resolve(threePath));
const vc = new VirtualConsole(); const errs = []; vc.on('jsdomError', e => errs.push(String(e)));
const dom = new JSDOM(fs.readFileSync(htmlPath, 'utf8'), { runScripts: 'dangerously', pretendToBeVisual: true, virtualConsole: vc,
  beforeParse(w) { w.THREE = T; w.HTMLCanvasElement.prototype.getContext = function () {   // 어떤 2D 호출이든 받아주는 가짜 (모양 검사에는 그림이 필요 없음)
    const noop = function () { return { addColorStop() {} }; };
    return new Proxy({}, { get: function () { return noop; }, set: function () { return true; } });
  }; } });
const w = dom.window;
let fails = 0;
const check = (n, c, x) => { console.log((c ? 'OK  ' : 'FAIL') + ' ' + n + (x !== undefined ? ' → ' + x : '')); if (!c) fails++; };
const d = Math.PI / 180;
function run(hand, gH) {
  const out = w.eval(`(function(){
    const T = window.THREE;
    gHead = ${JSON.stringify(gH)};
    gl3 = { T: T, scene: new T.Scene(), root: new T.Group(), pivot: new T.Group(), model: new T.Group(), built: null, targetArrow: null };
    gl3.root.matrixAutoUpdate = false; gl3.model.matrixAutoUpdate = false;
    gl3.root.add(gl3.pivot); gl3.pivot.add(gl3.model); gl3.scene.add(gl3.root);
    gl3Key = '';
    const M = headModel();
    rebuild3d(M);
    function at(q) {
      gl3.pivot.quaternion.set(q[1], q[2], q[3], q[0]);
      gl3.scene.updateMatrixWorld(true);
      const mw = gl3.model.matrixWorld;
      const L = Math.tan(30 * Math.PI / 180);
      const dir = v => new T.Vector3(v[0], v[1], v[2]).transformDirection(mw).toArray();
      const pt = v => new T.Vector3(v[0], v[1], v[2]).applyMatrix4(mw).toArray();
      // 2D 그림과 같은 계산: 헤드 좌표에서 회전 → 세계로
      const rootLin = v => new T.Vector3(v[0], v[1], v[2]).transformDirection(gl3.root.matrix).toArray();
      return { faceFlat: dir([0, 0, 1]), faceLoft: dir([0, L, 1]), toe: pt([0.5, 0.3, 0]), heel: pt([-0.47, 0.3, 0]),
               shaft: (function(){ const c = new T.Vector3(); return null; })(),
               expFace: rootLin(qrotate(q, M.zf)), expShaft: rootLin(qrotate(q, M.shaftUp)), det: mw.determinant(), fs: gl3.faceSign,
               shaftModel: (function(){ const v = new T.Vector3(v3dot(M.shaftUp, M.edge), v3dot(M.shaftUp, M.up), v3dot(M.shaftUp, M.zf)).normalize(); return v.transformDirection(mw).toArray(); })() };
    }
    return JSON.stringify({ zero: at([1,0,0,0]), open10: at(simQuat({open:10,loft:0,lie:0})), lie10: at(simQuat({open:0,loft:0,lie:10})), loft10: at(simQuat({open:0,loft:10,lie:0})), h: M.h });
  })()`);
  const r = JSON.parse(out);
  const ang = (a, b) => Math.acos(Math.max(-1, Math.min(1, (a[0]*b[0]+a[1]*b[1]+a[2]*b[2]) / Math.hypot(...a) / Math.hypot(...b)))) / d;
  const z = r.zero;
  console.log(`--- ${hand} (h=${r.h}, 페이스 쪽 Z=${z.fs}, 모델 행렬식 ${z.det.toFixed(2)})`);
  check(`${hand} 어드레스: 페이스(평면 기준)가 수평 타깃 방향`, ang(z.faceFlat, [0, 0, z.fs]) < 0.5, ang(z.faceFlat, [0, 0, z.fs]).toFixed(2) + '°');
  check(`${hand} 어드레스: 로프트 면이 하늘 쪽 30°`, z.faceLoft[1] > 0 && Math.abs(ang(z.faceLoft, [0, 0, z.fs]) - 30) < 0.5, z.faceLoft.map(v => v.toFixed(2)).join(','));
  check(`${hand} 어드레스: 토우 +X, 힐 −X`, z.toe[0] > 0.3 && z.heel[0] < -0.3);
  check(`${hand} 어드레스: 샤프트 위·힐 쪽, 2D 계산과 같음`, z.shaftModel[1] > 0.8 && z.shaftModel[0] < 0 && ang(z.shaftModel, z.expShaft) < 0.5, ang(z.shaftModel, z.expShaft).toFixed(2) + '°');
  for (const k of ['open10', 'lie10', 'loft10']) {
    const s = r[k];
    check(`${hand} ${k}: 모델 페이스 방향 = 2D 계산(헤드 좌표 회전)`, ang(s.faceFlat, s.expFace) < 0.5, ang(s.faceFlat, s.expFace).toFixed(2) + '°');
    check(`${hand} ${k}: 모델 샤프트 = 2D 계산`, ang(s.shaftModel, s.expShaft) < 0.5, ang(s.shaftModel, s.expShaft).toFixed(2) + '°');
  }
  check(`${hand} open +10°: 페이스가 토우 쪽(+X, 골퍼에게서 먼 쪽)으로 돎`, r.open10.faceFlat[0] > 0.1, r.open10.faceFlat.map(v => v.toFixed(3)).join(','));
  check(`${hand} lie +10°: 토우가 올라감`, r.lie10.toe[1] > z.toe[1] + 0.05, (r.lie10.toe[1] - z.toe[1]).toFixed(3));
  check(`${hand} loft +10°: 페이스가 더 하늘을 봄`, r.loft10.faceLoft[1] > z.faceLoft[1], r.loft10.faceLoft[1].toFixed(3) + ' > ' + z.faceLoft[1].toFixed(3));
}
const s62 = Math.sin(62 * d), c62 = Math.cos(62 * d);
run('오른손', [s62, -c62, 0]);
// 왼손: s = 샤프트 위쪽(0,−cos62,sin62), n = +X → l = n × s = (0,−sin62,−cos62) → g=(0,0,−1)이면 (s·g, l·g, n·g) = (−sin62, +cos62, 0)
run('왼손', [-s62, c62, 0]);
check('스크립트 오류 없음', errs.length === 0, errs.join(' | ').slice(0, 300));
console.log(fails ? `\n실패 ${fails}개` : '\n전부 통과');
process.exit(fails ? 1 : 0);
