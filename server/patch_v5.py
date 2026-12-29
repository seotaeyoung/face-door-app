"""Unknown 수집 기준 완화 (얼굴만 보이면 거의 다 저장). 여러 번 실행해도 안전."""
import re, shutil
from pathlib import Path

BASE = Path(__file__).resolve().parent
p = BASE / "recognize.py"
s = p.read_text()
shutil.copy(p, BASE / "recognize_before_v5.py")

CAPTURE = '''def maybe_capture(img, f, e, w, k):
    """Unknown 얼굴 저장 (앱 방문자 탭에서 지정용). 점수와 상관없이, 얼굴로 보이면 저장"""
    if f.det_score < 0.45: return
    now, today = time.time(), time.strftime("%Y%m%d")
    if cap["day"] != today: cap.update(day=today, n=0)
    if now - cap["t"] < 2 or cap["n"] >= 300: return
    D = denied_embs()
    if len(D) and float((D @ e).max()) >= 0.45: return      # '계속 Unknown'으로 지정된 사람
    crop = eng.crop(img, f)
    if eng.sharpness(crop) < 5: return                      # 완전히 뭉개진 것만 제외
    stem, pd = time.strftime("%Y%m%d_%H%M%S"), VIS / "pending"
    cv2.imwrite(str(pd / f"{stem}.jpg"), crop); np.save(pd / f"{stem}.npy", e)
    r = 640 / img.shape[1]; fr = cv2.resize(img, (640, int(img.shape[0] * r)))
    x1, y1, x2, y2 = (f.bbox * r).astype(int); cv2.rectangle(fr, (x1, y1), (x2, y2), (0, 0, 255), 2)
    cv2.imwrite(str(pd / f"{stem}_frame.jpg"), fr, [cv2.IMWRITE_JPEG_QUALITY, 80])
    cap.update(t=now, n=cap["n"] + 1)
    log(f"[Unknown 저장] 얼굴폭 {w:.0f}px, 검출 {f.det_score:.2f} (오늘 {cap['n']}장)")

'''

if "def maybe_capture" in s:
    s, n = re.subn(r"def maybe_capture\(img, f, e, w, k\):\n.*?\n\n(?=\S)", CAPTURE, s, count=1, flags=re.S)
    assert n == 1, "maybe_capture를 못 찾음"
    print("recognize.py: Unknown 수집 기준 완화 (기존 기능 교체)")
else:
    head = '''VIS = BASE / "visitors"
(VIS / "pending").mkdir(parents=True, exist_ok=True); (VIS / "denied").mkdir(parents=True, exist_ok=True)
cap = {"t": 0.0, "day": "", "n": 0, "den": None, "den_t": 0.0}
def denied_embs():
    if cap["den"] is None or time.time() - cap["den_t"] > 30:
        fs = list((VIS / "denied").glob("*.npy"))
        cap["den"] = np.array([np.load(f) for f in fs], np.float32) if fs else np.zeros((0, 512), np.float32)
        cap["den_t"] = time.time()
    return cap["den"]
'''
    a1 = "armed, last_seen, last_print, shown, last_check = True, 0.0, 0.0, False, time.time()\n"
    assert a1 in s, "recognize.py: 시작 위치를 못 찾음"
    s = s.replace(a1, head + CAPTURE + a1, 1)
    a2 = next((a for a in ('        if labels and now - globals().get("last_snap", 0) > 5:',
                           '        if labels and now - last_print > 0.5:') if a in s), None)
    assert a2, "recognize.py: 호출 위치를 못 찾음"
    s = s.replace(a2, '''        for f_, e_, who_, w_ in seen:                # Unknown 얼굴 모으기 (앱에서 지정)
            if who_ == "Unknown": maybe_capture(img, f_, e_, w_, k)
''' + a2, 1)
    print("recognize.py: Unknown 수집이 빠져 있어서 새로 추가")

p.write_text(s)
