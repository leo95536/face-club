# 잔상 화면 촬영 (사파리 자동화). 타이머 없이 가짜 스윙을 직접 넣고 draw3d()를 불러서, 맥 화면이 꺼져 있어도 찍힘
# 준비: 사파리 Settings > Developer > Allow remote automation, pip install selenium==4.27.1, 이 폴더를 127.0.0.1:8799로 서빙
# 사용: python3 tools/safari_ghost_shots.py <저장폴더>
import time, os, sys
from selenium import webdriver
from selenium.webdriver.common.by import By
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
d = webdriver.Safari()
try:
    d.set_window_size(470, 1100)
    d.get("http://127.0.0.1:8799/face_monitor.html?sim=1"); time.sleep(1.0)
    js = d.execute_script
    js("simConnect(); simCal(CAL_DONE, 0, 3.2, 28.0); calResultShown = true; renderCal(); setMode('view3d');")
    for _ in range(50):
        if js("return gl3State") in ("ready", "failed"): break
        time.sleep(0.2)
    print("gl3:", js("return gl3State"))
    js("""
      const sm = [];
      for (let t = 0; t <= 1.62; t += 0.05) { const p = simSwingPose(t); sm.push({ t: t * 1000, q: simQuat(p), open: p.open, loft: p.loft, lie: p.lie }); }
      lastFilm = analyzeFilm(sm); filmGhost = true; ghostPlay = null; gl3Helpers = false;
      headFresh = true; renderFilm();
    """)
    w = d.find_element(By.CSS_SELECTOR, ".view3d-wrap")
    js("arguments[0].scrollIntoView({block:'start'});", w)
    def shot(name, gm, step):
        js(f"ghostMode = '{gm}'; ghostPlay = null; ghostStep = {step}; gl3Orbit = null; renderFilm(); raf3d = null; draw3d(); raf3d = null; draw3d();")
        time.sleep(0.3)
        w.screenshot(os.path.join(out, name))
    shot("all_full.png", "all", 7)
    shot("all_step5.png", "all", 5)
    shot("back_full.png", "back", 3)
    shot("down_full.png", "down", 7)
    print("film auto:", js("return lastFilm.auto"), "cuts:", js("return lastFilm.cuts.map(c => c.i).join(',')"))
finally:
    d.quit()
print("done")
