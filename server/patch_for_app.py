"""앱 연동을 위해 common.py / recognize.py를 고친다. 여러 번 실행해도 안전."""
from pathlib import Path

BASE = Path(__file__).resolve().parent

# 1) common.py: 미리보기 화면을 /dev/shm에도 저장 (앱 실시간 화면용, 초당 3장)
p = BASE / "common.py"; s = p.read_text()
old = "        with self.lock: self.jpg = buf.tobytes()\n"
new = """        with self.lock: self.jpg = buf.tobytes()
        if time.time() - getattr(self, "_lw", 0) > 0.3:          # 앱 실시간 화면용
            self._lw = time.time()
            tmp = "/dev/shm/face_door_live.tmp.jpg"
            with open(tmp, "wb") as fh: fh.write(self.jpg)
            os.replace(tmp, "/dev/shm/face_door_live.jpg")
"""
if "face_door_live" not in s:
    assert old in s, "common.py: 자리를 못 찾음"
    s = s.replace(old, new, 1); p.write_text(s)
print("common.py: 앱 실시간 화면 OK")

# 2) recognize.py: Unknown 얼굴 저장 (앱에서 지정용)
p = BASE / "recognize.py"; s = p.read_text()
anchor1 = "armed, last_seen, last_print, shown, last_check = True, 0.0, 0.0, False, time.time()\n"
add1 = '''VIS = BASE / "visitors"
(VIS / "pending").mkdir(parents=True, exist_ok=True); (VIS / "denied").mkdir(parents=True, exist_ok=True)
cap = {"t": 0.0, "day": "", "n": 0, "den": None, "den_t": 0.0}
def denied_embs():
    if cap["den"] is None or time.time() - cap["den_t"] > 30:
        fs = list((VIS / "denied").glob("*.npy"))
        cap["den"] = np.array([np.load(f) for f in fs], np.float32) if fs else np.zeros((0, 512), np.float32)
        cap["den_t"] = time.time()
    return cap["den"]
def maybe_capture(img, f, e, w, k):
    if w < 20 * k or f.det_score < 0.6: return
    now, today = time.time(), time.strftime("%Y%m%d")
    if cap["day"] != today: cap.update(day=today, n=0)
    if now - cap["t"] < 3 or cap["n"] >= 200: return
    D = denied_embs()
    if len(D) and float((D @ e).max()) >= 0.45: return
    crop = eng.crop(img, f)
    if eng.sharpness(crop) < 15: return
    stem, pd = time.strftime("%Y%m%d_%H%M%S"), VIS / "pending"
    cv2.imwrite(str(pd / f"{stem}.jpg"), crop); np.save(pd / f"{stem}.npy", e)
    r = 640 / img.shape[1]; fr = cv2.resize(img, (640, int(img.shape[0] * r)))
    x1, y1, x2, y2 = (f.bbox * r).astype(int); cv2.rectangle(fr, (x1, y1), (x2, y2), (0, 0, 255), 2)
    cv2.imwrite(str(pd / f"{stem}_frame.jpg"), fr, [cv2.IMWRITE_JPEG_QUALITY, 80])
    cap.update(t=now, n=cap["n"] + 1)

'''
anchor2 = '        if labels and now - globals().get("last_snap", 0) > 5:'
add2 = '''        for f_, e_, who_, w_ in seen:                # Unknown 얼굴 모으기 (앱에서 지정)
            if who_ == "Unknown": maybe_capture(img, f_, e_, w_, k)
'''
if "def maybe_capture" not in s:
    assert anchor1 in s and anchor2 in s, "recognize.py: 자리를 못 찾음 (20단계 진단 기능을 먼저 넣어 주세요)"
    s = s.replace(anchor1, add1 + anchor1, 1).replace(anchor2, add2 + anchor2, 1)
    p.write_text(s)
print("recognize.py: Unknown 수집 OK")
