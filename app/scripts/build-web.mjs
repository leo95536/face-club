// 앱용 웹 파일 만들기: ../face_monitor.html → www/index.html (+ ble-shim.js 끼워 넣기), three.js 복사
// 원본은 하나(../face_monitor.html)만 고친다. www/는 만들어지는 결과물이라 git에 넣지 않음.
import { readFileSync, writeFileSync, mkdirSync, copyFileSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';

const here = dirname(fileURLToPath(import.meta.url));
const app = join(here, '..'), src = join(app, '..');
const www = join(app, 'www');
rmSync(www, { recursive: true, force: true });
mkdirSync(join(www, 'vendor'), { recursive: true });

let html = readFileSync(join(src, 'face_monitor.html'), 'utf8');
const i = html.indexOf('<script');
if (i < 0) throw new Error('face_monitor.html에 <script>가 없음');
html = html.slice(0, i) + '<script src="ble-shim.js"></script>\n' + html.slice(i);   // 페이지 코드보다 먼저 실행
writeFileSync(join(www, 'index.html'), html);
copyFileSync(join(src, 'vendor', 'three-r149.min.js'), join(www, 'vendor', 'three-r149.min.js'));

await build({ entryPoints: [join(app, 'src', 'ble-shim.js')], bundle: true, format: 'iife', target: 'safari15', outfile: join(www, 'ble-shim.js'), logLevel: 'warning' });
console.log('www/ 준비됨: index.html, ble-shim.js, vendor/three-r149.min.js');
