"""현관 앱용 API 서버 (소형 PC에서 실행, Tailscale 주소에만 열림)

실행:  venv/bin/python api.py            서버 시작 (포트 8000)
       venv/bin/python api.py setpin     문 열기 PIN 설정
       venv/bin/python api.py token      앱에 넣을 접속 토큰 보기/만들기
"""
import os, re, sys, json, time, shutil, hashlib, secrets, threading, subprocess
from pathlib import Path
from datetime import datetime

import numpy as np, cv2, requests
from dotenv import load_dotenv, set_key

BASE = Path(__file__).resolve().parent
ENV = BASE / ".env"
load_dotenv(ENV)
FACES, VIS, LOGS = BASE / "faces", BASE / "visitors", BASE / "logs"
PEND, DEN, STATE = VIS / "pending", VIS / "denied", VIS / "state.json"
SNAPS, LIVE = LOGS / "snaps", Path("/dev/shm/face_door_live.jpg")
for d in (PEND, DEN, LOGS):
    d.mkdir(parents=True, exist_ok=True)
SIM, KEEP_DAYS = 0.45, 14
DIGEST_HOUR = int(os.getenv("DIGEST_HOUR", "21"))
NAME_RE = re.compile(r"[a-z][a-z0-9_]{1,19}")
lock = threading.RLock()


# ---------------------------------------------------------------- 공통
def log_event(text):
    with open(LOGS / "events.log", "a") as f:
        f.write(datetime.now().strftime("%m-%d %H:%M:%S ") + text + "\n")

def family():
    return sorted(d.name for d in FACES.iterdir() if d.is_dir() and not d.name.startswith("_")) if FACES.exists() else []

def load_state():
    try:
        return json.loads(STATE.read_text())
    except Exception:
        return {"clusters": {}, "next": 1, "notified": "", "acked": ""}

def save_state(st):
    STATE.write_text(json.dumps(st, ensure_ascii=False, indent=1))

def stem_time(stem):
    return f"{stem[0:4]}-{stem[4:6]}-{stem[6:8]} {stem[9:11]}:{stem[11:13]}:{stem[13:15]}"


# ---------------------------------------------------------------- 방문자(Unknown) 묶기
def move(stem, dest):
    for suf in (".npy", ".jpg"):
        src = PEND / f"{stem}{suf}"
        if src.exists():
            shutil.move(str(src), dest / f"v_{stem}{suf}")
    fr = PEND / f"{stem}_frame.jpg"
    if fr.exists():
        fr.unlink()

def drop(stem):
    for suf in (".npy", ".jpg", "_frame.jpg"):
        f = PEND / f"{stem}{suf}"
        if f.exists():
            f.unlink()

def refresh_clusters():
    """새로 찍힌 Unknown을 사람별로 묶어 state에 추가. 지정 안 된 오래된 사진은 정리."""
    with lock:
        st = load_state()
        lim = time.time() - KEEP_DAYS * 86400
        for f in PEND.glob("*"):
            if f.stat().st_mtime < lim:
                f.unlink()
        for cid in list(st["clusters"]):
            st["clusters"][cid]["stems"] = [s for s in st["clusters"][cid]["stems"] if (PEND / f"{s}.npy").exists()]
            if not st["clusters"][cid]["stems"]:
                del st["clusters"][cid]
        taken = {s for c in st["clusters"].values() for s in c["stems"]}
        D = [np.load(f) for f in DEN.glob("*.npy")]
        D = np.array(D) if D else None
        groups = []
        for f in sorted(PEND.glob("*.npy")):
            s = f.stem
            if s in taken:
                continue
            e = np.load(f)
            if D is not None and float((D @ e).max()) >= SIM:
                move(s, DEN)
                continue
            # 기존 묶음과 비슷하면 거기에 합치기
            for cid, c in st["clusters"].items():
                m = np.mean([np.load(PEND / f"{x}.npy") for x in c["stems"][-5:]], axis=0)
                if float((m / np.linalg.norm(m)) @ e) >= SIM:
                    c["stems"].append(s)
                    break
            else:
                for g in groups:
                    if float((g["sum"] / np.linalg.norm(g["sum"])) @ e) >= SIM:
                        g["stems"].append(s); g["sum"] += e
                        break
                else:
                    groups.append({"stems": [s], "sum": e.copy()})
        for g in groups:
            st["clusters"][str(st["next"])] = {"stems": g["stems"]}
            st["next"] += 1
        save_state(st)
        return st

def card_jpg(stems):
    fr = cv2.imread(str(PEND / f"{stems[len(stems) // 2]}_frame.jpg"))
    if fr is None:
        fr = np.zeros((360, 640, 3), np.uint8)
    crops = [cv2.imread(str(PEND / f"{s}.jpg")) for s in stems]
    crops = [cv2.resize(c, (128, 128)) for c in crops if c is not None][:5]
    strip = np.full((128, 640, 3), 45, np.uint8)
    for i, c in enumerate(crops):
        strip[:, i * 128:(i + 1) * 128] = c
    return cv2.imencode(".jpg", np.vstack([fr, strip]), [cv2.IMWRITE_JPEG_QUALITY, 85])[1].tobytes()

rebuild_state = {"running": False, "last": ""}
def rebuild(msg):
    def run():
        rebuild_state["running"] = True
        try:
            r = subprocess.run([sys.executable, str(BASE / "build_db.py")], capture_output=True, text=True)
            line = [l for l in r.stdout.splitlines() if "저장 완료" in l]
            rebuild_state["last"] = f"{msg} / {line[0] if line else '오류'}"
            log_event(f"[앱 지정] {msg}")
        finally:
            rebuild_state["running"] = False
    threading.Thread(target=run, daemon=True).start()


# ---------------------------------------------------------------- 기록(이벤트)
EV_PATTERNS = [
    ("open", re.compile(r"\[문 열림\] (\S+) ([\d.]+)")),
    ("remote", re.compile(r"\[원격 열기\] (.*)")),
    ("fail", re.compile(r"\[실패\] (.*)")),
    ("warn", re.compile(r"\[경고\] (.*)")),
    ("learn", re.compile(r"\[학습 수집\] (\S+)")),
    ("assign", re.compile(r"\[앱 지정\] (.*)")),
]

def read_events(limit=100):
    f = LOGS / "events.log"
    if not f.exists():
        return []
    lines = f.read_text(errors="ignore").splitlines()[-5000:]
    year = datetime.now().year
    snaps = sorted(p.name for p in SNAPS.glob("*.jpg")) if SNAPS.exists() else []
    out = []
    for line in reversed(lines):
        m0 = re.match(r"(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d) (.*)", line)
        if not m0:
            continue
        rest = m0.group(6)
        for kind, pat in EV_PATTERNS:
            m = pat.search(rest)
            if not m:
                continue
            mo, dd, hh, mi, ss = map(int, m0.groups()[:5])
            t = datetime(year, mo, dd, hh, mi, ss)
            if t > datetime.now():
                t = t.replace(year=year - 1)
            ev = {"time": t.strftime("%Y-%m-%d %H:%M:%S"), "kind": kind, "text": rest.strip()}
            if kind == "open":
                ev["who"], ev["score"] = m.group(1), float(m.group(2))
            # 가까운 시각의 진단 화면 연결 (앞뒤 8초)
            def gap(sn):
                try:
                    return abs((datetime.strptime(sn[:15], "%Y%m%d_%H%M%S").replace(year=t.year) - t).total_seconds())
                except ValueError:
                    return 1e9
            near = [sn for sn in snaps if gap(sn) <= 8]
            if near:
                ev["snap"] = min(near, key=gap)
            out.append(ev)
            break
        if len(out) >= limit:
            break
    return out


# ---------------------------------------------------------------- 문 열기 (PIN)
pin_state = {"fails": 0, "locked_until": 0.0}

def pin_hash(pin, salt):
    return hashlib.pbkdf2_hmac("sha256", pin.encode(), bytes.fromhex(salt), 200_000).hex()

def check_pin(pin):
    salt, h = os.getenv("DOOR_PIN_SALT", ""), os.getenv("DOOR_PIN_HASH", "")
    if not salt or not h:
        return False, "소형 PC에서 먼저 PIN을 설정하세요: python api.py setpin"
    now = time.time()
    if now < pin_state["locked_until"]:
        return False, f"PIN을 여러 번 틀려 잠겼어요. {int(pin_state['locked_until'] - now) // 60 + 1}분 뒤 다시 시도하세요."
    if not secrets.compare_digest(pin_hash(pin, salt), h):
        pin_state["fails"] += 1
        if pin_state["fails"] >= 5:
            pin_state.update(fails=0, locked_until=now + 600)
            log_event("[경고] 앱 PIN 5회 오류 - 10분 잠금")
            return False, "PIN 5번 오류로 10분 동안 잠겼어요."
        return False, f"PIN이 틀렸어요. ({pin_state['fails']}/5)"
    pin_state["fails"] = 0
    return True, ""

def send_open():
    url = os.environ["NODEMCU_URL"].rstrip("/") + "/open"
    for n in range(1, 4):
        try:
            r = requests.get(url, params={"key": os.environ["OPEN_KEY"]}, timeout=2)
            return True, f"{n}번째 시도, NodeMCU {r.status_code}: {r.text.strip()[:40]}"
        except Exception as e:
            last = type(e).__name__
    return False, f"NodeMCU 응답 없음 ({last})"


# ---------------------------------------------------------------- 상태
_ping = {"t": 0.0, "ok": None}
def nodemcu_ok():
    if time.time() - _ping["t"] > 30:
        host = os.environ.get("NODEMCU_URL", "").split("//")[-1].split("/")[0].split(":")[0]
        try:
            _ping["ok"] = bool(host) and subprocess.call(["ping", "-c", "1", "-W", "2", host],
                                                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) == 0
        except Exception:
            _ping["ok"] = None
        _ping["t"] = time.time()
    return _ping["ok"]

def service_active(name):
    try:
        return subprocess.run(["systemctl", "is-active", name], capture_output=True, text=True).stdout.strip() == "active"
    except Exception:
        return None


# ---------------------------------------------------------------- 웹 서버
def make_app():
    from fastapi import FastAPI, Header, HTTPException, Depends, Body
    from fastapi.responses import Response, FileResponse

    TOKEN = os.environ.get("API_TOKEN", "")
    app = FastAPI(title="face-door")

    def auth(x_token: str = Header(default="")):
        if not TOKEN or not secrets.compare_digest(x_token, TOKEN):
            raise HTTPException(401, "토큰이 맞지 않아요")

    A = [Depends(auth)]

    @app.get("/api/ping")
    def ping():
        return {"ok": True, "name": "face-door"}

    @app.get("/api/status", dependencies=A)
    def status():
        st = refresh_clusters()
        age = time.time() - LIVE.stat().st_mtime if LIVE.exists() else None
        today = datetime.now().strftime("%Y-%m-%d")
        opens = [e for e in read_events(300) if e["kind"] in ("open", "remote") and e["time"].startswith(today)]
        return {
            "recognizer": service_active("face-door"),
            "camera_age": age,
            "camera_ok": age is not None and age < 5,
            "nodemcu": nodemcu_ok(),
            "family": family(),
            "visitors_pending": len(st["clusters"]),
            "opens_today": len(opens),
            "rebuilding": rebuild_state["running"],
            "rebuild_last": rebuild_state["last"],
            "pin_set": bool(os.getenv("DOOR_PIN_HASH")),
        }

    @app.get("/api/live.jpg", dependencies=A)
    def live():
        if not LIVE.exists():
            raise HTTPException(404, "카메라 화면 없음 (인식 프로그램이 꺼져 있나요?)")
        return Response(LIVE.read_bytes(), media_type="image/jpeg", headers={"Cache-Control": "no-store"})

    @app.get("/api/events", dependencies=A)
    def events(limit: int = 100):
        return read_events(min(limit, 500))

    @app.get("/api/snap/{name}", dependencies=A)
    def snap(name: str):
        f = SNAPS / Path(name).name
        if not f.exists():
            raise HTTPException(404)
        return FileResponse(f, media_type="image/jpeg")

    @app.get("/api/family", dependencies=A)
    def fam():
        out = []
        for n in family():
            m = sorted((FACES / n / "manual").glob("*.jpg"))
            a = list((FACES / n / "auto").glob("*.jpg"))
            out.append({"name": n, "manual": len(m), "auto": len(a)})
        return out

    @app.get("/api/family/{name}/thumb.jpg", dependencies=A)
    def fam_thumb(name: str):
        if name not in family():
            raise HTTPException(404)
        m = sorted((FACES / name / "manual").glob("*.jpg"))
        if not m:
            raise HTTPException(404)
        return FileResponse(m[len(m) // 2], media_type="image/jpeg")

    def _stem_time(stem):
        m = re.search(r"(\d{8})_(\d{6})", stem)
        return stem_time(m.group(1) + "_" + m.group(2)) if m else ""

    @app.get("/api/family/{name}/photos", dependencies=A)
    def fam_photos(name: str):
        if name not in family():
            raise HTTPException(404, "등록된 가족이 아니에요")
        mf = sorted((FACES / name / "manual").glob("*.npy"))
        af = sorted((FACES / name / "auto").glob("*.npy"))
        M = np.array([np.load(x) for x in mf], np.float32) if mf else None
        out = []
        for kind, fs in (("manual", mf), ("auto", af)):
            for i, x in enumerate(fs):
                if not x.with_suffix(".jpg").exists():
                    continue
                sc = None
                if M is not None:
                    s = M @ np.load(x)
                    if kind == "manual":
                        s = np.delete(s, i)              # 자기 자신 제외
                    sc = round(float(s.max()), 3) if s.size else None
                out.append({"kind": kind, "file": x.stem, "score": sc, "time": _stem_time(x.stem),
                            "from_visitor": x.stem.startswith("v_")})
        out.sort(key=lambda d: (d["kind"] != "manual", d["time"]), reverse=False)
        return {"name": name, "manual": len(mf), "auto": len(af), "photos": out}

    def _photo_path(name, kind, file):
        if name not in family() or kind not in ("manual", "auto") or not re.fullmatch(r"[\w\-]+", file):
            raise HTTPException(404)
        return FACES / name / kind / file

    @app.get("/api/family/{name}/photo/{kind}/{file}", dependencies=A)
    def fam_photo(name: str, kind: str, file: str):
        f = _photo_path(name, kind, file).with_suffix(".jpg")
        if not f.exists():
            raise HTTPException(404)
        return FileResponse(f, media_type="image/jpeg")

    @app.post("/api/family/{name}/photo/{kind}/{file}/delete", dependencies=A)
    def fam_photo_delete(name: str, kind: str, file: str):
        base = _photo_path(name, kind, file)
        if not base.with_suffix(".npy").exists():
            raise HTTPException(404, "이미 지워진 사진이에요")
        if kind == "manual" and len(list((FACES / name / "manual").glob("*.npy"))) <= 1:
            raise HTTPException(400, "직접 등록 사진이 하나뿐이라 지울 수 없어요")
        with lock:
            for ext in (".npy", ".jpg"):
                x = base.with_suffix(ext)
                if x.exists():
                    x.unlink()
            for x in (FACES / name / "aug").glob(f"{file}_*.npy"):
                x.unlink()
        rebuild(f"{name} 사진 삭제 ({'직접 등록' if kind == 'manual' else '자동 학습'})")
        return {"ok": True, "message": "사진을 지웠어요. 1~2분 안에 인식에 반영돼요."}

    @app.get("/api/visitors", dependencies=A)
    def visitors():
        st = refresh_clusters()
        out = []
        for cid, c in sorted(st["clusters"].items(), key=lambda x: int(x[0]), reverse=True):
            s = c["stems"]
            out.append({"id": cid, "count": len(s), "first": stem_time(s[0]), "last": stem_time(s[-1])})
        return out

    @app.get("/api/visitors/{cid}/card.jpg", dependencies=A)
    def visitor_card(cid: str):
        c = load_state()["clusters"].get(cid)
        if not c:
            raise HTTPException(404)
        return Response(card_jpg(c["stems"]), media_type="image/jpeg")

    @app.post("/api/visitors/{cid}/assign", dependencies=A)
    def assign(cid: str, body: dict = Body(...)):
        name = str(body.get("name", "")).strip()
        if not NAME_RE.fullmatch(name):
            raise HTTPException(400, "이름은 영문 소문자로 시작하고 영문 소문자·숫자·_ 2~20자만 돼요")
        with lock:
            st = load_state()
            c = st["clusters"].pop(cid, None)
            if not c:
                raise HTTPException(404, "이미 처리된 방문자예요")
            dest = FACES / name / "manual"
            dest.mkdir(parents=True, exist_ok=True)
            for s in c["stems"]:
                move(s, dest)
            save_state(st)
        rebuild(f"방문자 #{cid} → {name} ({len(c['stems'])}장)")
        return {"ok": True, "message": f"{name}(으)로 지정했어요. 1~2분 안에 인식에 반영돼요."}

    @app.post("/api/visitors/{cid}/deny", dependencies=A)
    def deny(cid: str):
        with lock:
            st = load_state()
            c = st["clusters"].pop(cid, None)
            if not c:
                raise HTTPException(404, "이미 처리된 방문자예요")
            for s in c["stems"]:
                move(s, DEN)
            save_state(st)
        log_event(f"[앱 지정] 방문자 #{cid} → 계속 Unknown")
        return {"ok": True, "message": "계속 Unknown으로 지정했어요. 다시 묻지 않아요."}

    @app.post("/api/visitors/{cid}/delete", dependencies=A)
    def delete(cid: str):
        with lock:
            st = load_state()
            c = st["clusters"].pop(cid, None)
            if not c:
                raise HTTPException(404, "이미 처리된 방문자예요")
            for s in c["stems"]:
                drop(s)
            save_state(st)
        return {"ok": True, "message": "삭제했어요."}

    @app.post("/api/door/open", dependencies=A)
    def door_open(body: dict = Body(...)):
        ok, msg = check_pin(str(body.get("pin", "")))
        if not ok:
            raise HTTPException(403, msg)
        sent, info = send_open()
        log_event(f"[원격 열기] 앱에서 열기 - {'성공' if sent else '실패'} ({info})")
        if not sent:
            raise HTTPException(502, info)
        return {"ok": True, "message": "문을 열었어요."}

    @app.get("/api/notify", dependencies=A)
    def notify():
        """앱이 15분마다 확인. 하루 한 번(DIGEST_HOUR 이후) 방문자 요약, 경고는 즉시."""
        st = refresh_clusters()
        today = datetime.now().strftime("%Y-%m-%d")
        items = []
        if datetime.now().hour >= DIGEST_HOUR and st.get("notified") != today and st["clusters"]:
            items.append({"id": f"digest-{today}", "title": "오늘의 Unknown 방문자",
                          "body": f"처음 본 사람 {len(st['clusters'])}명이 있어요. 눌러서 지정해 주세요.", "open": "visitors"})
        for e in read_events(50):
            if e["kind"] in ("fail", "warn") and e["time"] > (st.get("acked") or ""):
                items.append({"id": "ev-" + e["time"], "title": "현관 경고", "body": e["text"], "open": "events"})
        return {"items": items[:5]}

    @app.post("/api/notify/ack", dependencies=A)
    def notify_ack():
        with lock:
            st = load_state()
            st["notified"] = datetime.now().strftime("%Y-%m-%d")
            st["acked"] = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
            save_state(st)
        return {"ok": True}

    return app


def tailscale_ip():
    try:
        return subprocess.check_output(["tailscale", "ip", "-4"], text=True).split()[0]
    except Exception:
        return "127.0.0.1"


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if cmd == "setpin":
        import getpass
        p1 = getpass.getpass("새 PIN (숫자 4~8자리): ")
        if not re.fullmatch(r"\d{4,8}", p1):
            sys.exit("숫자 4~8자리로 해 주세요.")
        if getpass.getpass("한 번 더: ") != p1:
            sys.exit("두 번 입력한 PIN이 달라요.")
        salt = secrets.token_hex(16)
        set_key(str(ENV), "DOOR_PIN_SALT", salt)
        set_key(str(ENV), "DOOR_PIN_HASH", pin_hash(p1, salt))
        print("PIN 저장 완료. 적용: sudo systemctl restart face-api")
    elif cmd == "token":
        t = os.environ.get("API_TOKEN")
        if not t:
            t = secrets.token_urlsafe(18)
            set_key(str(ENV), "API_TOKEN", t)
            print("새 토큰을 만들었어요. 적용: sudo systemctl restart face-api")
        print(f"앱 서버 주소: http://{tailscale_ip()}:8000")
        print(f"앱 접속 토큰: {t}")
    else:
        import uvicorn
        if not os.environ.get("API_TOKEN"):
            sys.exit("먼저 토큰을 만드세요: python api.py token")
        uvicorn.run(make_app(), host=tailscale_ip(), port=8000, log_level="warning")
