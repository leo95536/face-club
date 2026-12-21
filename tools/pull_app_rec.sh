#!/bin/zsh
# 아이폰 데모 앱이 저장한 실기기 헤드 기록(Documents/rec_*.csv)을 맥으로 꺼내고, swing_record.py와 같은 JSON으로 바꾼다
# 실행: zsh tools/pull_app_rec.sh <출력 폴더>
set -e
DEV=00008120-001455D03AE1A01E
APP=com.leo95536.faceclub.demo
OUT=${1:-tools/data/app}
mkdir -p $OUT
for f in $(xcrun devicectl device info files --device $DEV --domain-type appDataContainer --domain-identifier $APP 2>/dev/null | awk '{print $1}' | grep '^Documents/rec_.*\.csv$'); do
  xcrun devicectl device copy from --device $DEV --domain-type appDataContainer --domain-identifier $APP --source $f --destination $OUT/${f:t} >/dev/null
  python3 - $OUT/${f:t} <<'PY'
import csv, json, sys
p = sys.argv[1]; q = []; h = []
for r in csv.DictReader(open(p)):
    t = float(r['t']); q.append([t, float(r['w']), float(r['x']), float(r['y']), float(r['z'])])
    h.append([t, float(r['open']), float(r['loft']), float(r['lie'])])
json.dump({'q': q, 'h': h, 'sta': [], 'cal': [], 'ax': []}, open(p[:-4] + '.json', 'w'))
print(p[:-4] + '.json', len(q), '샘플')
PY
done
