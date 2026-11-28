# 사파리 자동화로 3D 탭 스크린샷 (사파리 Settings > Developer > Allow remote automation 필요)
# 준비: pip install selenium==4.27.1, 이 폴더를 http://127.0.0.1:8799 로 서빙 (python3 -m http.server 8799)
# 사용: python3 tools/safari_shots.py <저장폴더> [접두사]
import sys, time, os
from selenium import webdriver
from selenium.webdriver.common.by import By
out = sys.argv[1]; pre = sys.argv[2] if len(sys.argv) > 2 else "s"
os.makedirs(out, exist_ok=True)
d = webdriver.Safari()
try:
    d.set_window_size(500, 1000)
    d.get("http://127.0.0.1:8799/face_monitor.html?sim=1")
    time.sleep(1.0)
    js = d.execute_script
    def click(el): js("arguments[0].click();", el)   # 사파리 자동화에서 일반 클릭이 막힐 때가 있어 JS로
    click(d.find_element(By.ID, "connectBtn")); time.sleep(0.5)
    js("simCal(CAL_DONE, 0, 3.2, 28.0); calResultShown = true; renderCal();"); time.sleep(0.8)
    click(d.find_element(By.CSS_SELECTOR, '[data-mode="view3d"]'))
    for _ in range(50):
        st = js("return gl3State;")
        if st in ("ready", "failed"): break
        time.sleep(0.2)
    for _ in range(50):
        if js("return headReady();"): break
        time.sleep(0.2)
    print("gl3State:", st, "| headReady:", js("return headReady();"))
    def pose(o, l, li):
        js(f"simGoal = {{open:{o}, loft:{l}, lie:{li}}};"); time.sleep(1.6)
    def view(v):
        click(d.find_element(By.CSS_SELECTOR, f'[data-view="{v}"]')); time.sleep(0.5)
    def shot(name):
        el = d.find_element(By.CSS_SELECTOR, ".view3d-wrap")
        el.screenshot(os.path.join(out, f"{pre}_{name}.png"))
    plan = [((0, 0, 0), "golfer"), ((0, 0, 0), "top"), ((0, 0, 0), "front"),
            ((10, 0, 0), "golfer"), ((10, 0, 0), "top"), ((0, 10, 0), "front"), ((0, 0, 10), "front")]
    for (o, l, li), v in plan:
        pose(o, l, li); view(v); shot(f"o{o}_l{l}_i{li}_{v}")
    # 보기 좋은 각도 (뒤-옆 위에서)
    pose(0, 0, 0); view("golfer")
    js("gl3Orbit = {theta: Math.atan2(0.7, -gl3.faceSign), phi: 0.3, r: 2.6};"); time.sleep(0.5); shot("beauty_back")
    js("gl3Orbit = {theta: Math.atan2(-0.7, gl3.faceSign), phi: 0.25, r: 2.8};"); time.sleep(0.5); shot("beauty_face")
    # 두께·오프셋 확인용 근접 (보조선 끔)
    js("gl3Helpers = false;")
    js("gl3Orbit = {theta: -Math.PI / 2, phi: 1.52, r: 1.9};"); time.sleep(0.5); shot("detail_top")
    js("gl3Orbit = {theta: Math.PI / 2, phi: 0.12, r: 2.0};"); time.sleep(0.5); shot("detail_toe")
    js("gl3Orbit = {theta: Math.atan2(-1.0, gl3.faceSign), phi: 0.9, r: 2.2};"); time.sleep(0.5); shot("detail_offset")
    js("gl3Helpers = true;")
    # 풀스윙 → 스윙 필름
    js("gl3Orbit = null;"); view("golfer")
    click(d.find_element(By.CSS_SELECTOR, '[data-sim="swing"]')); time.sleep(3.0)
    d.find_element(By.ID, "filmBox").screenshot(os.path.join(out, f"{pre}_film.png"))
    cells = d.find_elements(By.CSS_SELECTOR, "#filmStrip .film-cell")
    if len(cells) > 5:
        click(cells[5]); time.sleep(0.6); shot("film_impact_selected")
    d.save_screenshot(os.path.join(out, f"{pre}_page.png"))
    print("errors:", js("return window.__errs || null;"))
finally:
    d.quit()
print("done")
