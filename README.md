# 우리집 현관 (Face Door)

현관 카메라로 가족 얼굴을 인식해서 도어락을 여는 시스템과, 이를 확인하고 관리하는 안드로이드 앱입니다.

<p>
<img src="docs/ui_door.png" width="200"> <img src="docs/ui_events.png" width="200"> <img src="docs/ui_visitors.png" width="200"> <img src="docs/ui_settings.png" width="200">
</p>

> 스크린샷은 테스트 데이터로 찍은 화면입니다.

## 구성

```
[Tapo 카메라] --RTSP--> [소형 PC (Ubuntu)] --HTTP--> [NodeMCU] --> 도어락 버튼 회로
                          ├ recognize.py  얼굴 인식 + 문 열기 + 학습 수집
                          ├ api.py        앱용 API 서버 (Tailscale 주소에만 열림)
                          └ update_db.py  매일 새벽 얼굴 데이터 갱신
                                 ▲
                         Tailscale(VPN)
                                 │
                       [안드로이드 앱 "우리집 현관"]
```

| 부분 | 내용 |
|---|---|
| 얼굴 인식 | InsightFace. 찾기는 buffalo_s(320), 비교는 buffalo_l(ArcFace). CPU만으로 동작 (Intel N200에서 1명 약 0.7초) |
| 판단 | 등록 얼굴과 유사도 0.45 이상이면 열기. 같은 사람이 서 있는 동안은 한 번만 열림 |
| 주기적 학습 | 문이 열린 얼굴 중 직접 등록 사진 대비 0.40 이상을 자동 수집. 사람당 60장까지 채우고, 다 차면 가장 점수가 낮은 사진과 비교해 더 높으면 교체. 매일 03:30에 갱신 (30일 지난 자동 사진 정리) |
| 앱 | Flutter (Android). 실시간 화면, 기록, Unknown 방문자 지정, PIN 원격 열기, 하루 한 번 알림 |
| 원격 접속 | Tailscale. 외부 인터넷에는 아무 포트도 열지 않음 |

## 폴더

| 경로 | 내용 |
|---|---|
| [Releases](https://github.com/seotaeyoung/face-door-app/releases/latest) | 설치용 APK |
| `app/` | 안드로이드 앱 소스 (Flutter + Kotlin) |
| `server/api.py` | 앱이 접속하는 API 서버 |
| `server/patch_for_app.py` | 기존 인식 프로그램에 앱 연동 기능(실시간 화면, Unknown 수집)을 추가하는 패치 |
| `server/patch_v5.py` | Unknown 수집 기준 완화 (얼굴로 보이면 점수와 상관없이 저장) |
| `tools/face_register.bat` | 윈도우에서 더블클릭으로 얼굴 등록 (SSH 접속 + 브라우저 미리보기) |

---

## 설치 1: 소형 PC (앱 서버)

얼굴 인식 프로그램(`~/face_ai`, `face-door` 서비스)이 이미 돌아가고 있다는 전제입니다.

### 1) 파일 보내기 (윈도우 PowerShell)

```powershell
scp server\api.py server\patch_for_app.py <사용자>@<소형PC_Tailscale_IP>:~/face_ai/
```

### 2) 설치 (소형 PC 터미널)

```bash
cd ~/face_ai && source venv/bin/activate
pip install fastapi uvicorn
python patch_for_app.py      # 앱 실시간 화면 + Unknown 수집 추가
python patch_v5.py           # Unknown 수집 기준 완화 (1.0.4부터)
python api.py token          # 앱 서버 주소와 접속 토큰 표시 (토큰은 따로 적어 두기)
python api.py setpin         # 원격 문 열기 PIN 설정 (숫자 4~8자리)

sudo tee /etc/systemd/system/face-api.service >/dev/null <<EOF
[Unit]
Description=Face door app API
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
User=$USER
WorkingDirectory=$HOME/face_ai
ExecStart=$HOME/face_ai/venv/bin/python $HOME/face_ai/api.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now face-api
sudo systemctl restart face-door
systemctl is-active face-api face-door     # active 두 줄이면 성공
```

### 3) 확인

Tailscale이 켜진 기기의 브라우저에서 `http://<소형PC_Tailscale_IP>:8000/api/ping` 을 열면
`{"ok":true,"name":"face-door"}` 가 보여야 합니다.

---

## 설치 2: 안드로이드 폰

1. **Tailscale** 앱 설치 후 로그인합니다.
   - 내 폰: 소형 PC와 같은 계정
   - 가족 폰: 가족이 자기 계정으로 가입 → 관리 페이지(login.tailscale.com) Machines에서 소형 PC의 **··· → Share**로 초대 (소형 PC 하나만 접근 가능)
2. **[최신 APK 받기 (Releases)](https://github.com/seotaeyoung/face-door-app/releases/latest)** 에서 `hyeongwan-1.0.4.apk` 를 폰에 받아 설치합니다.
   - 삼성 폰에서 **"Unknown app blocked / 자동 차단"** 이 뜨면: 설정 → 보안 및 개인정보 보호 → **자동 차단**을 잠깐 끄고 설치한 뒤 다시 켭니다.
   - **"Play 프로텍트"** 경고가 뜨면: 세부정보 → **그래도 설치**.
3. 앱 → **설정** 탭 → 서버 주소 `http://<소형PC_Tailscale_IP>:8000`, **접속 토큰** 입력 → **저장하고 연결 확인**
4. 알림 권한 **허용**
5. (삼성) 설정 → 애플리케이션 → 우리집 현관 → 배터리 → **제한 없음** (15분마다 알림 확인이 멈추지 않도록)

### 앱 기능

| 탭 | 기능 |
|---|---|
| 현관 | 실시간 카메라(0.7초 갱신), 얼굴 인식·카메라·NodeMCU 상태, 오늘 열린 횟수, **PIN 문 열기** (5회 틀리면 10분 잠금) |
| 기록 | 얼굴 인식 열림, 앱 원격 열기, 실패·경고, 학습 수집, 방문자 지정 |
| 방문자 | Unknown으로 찍힌 사람을 사람별로 묶어 표시 → **가족이에요 / 새 사람 / 계속 Unknown / 삭제** 지정. 지정하면 바로 다시 학습 |
| 설정 | 서버·토큰, 알림, 등록된 가족 목록. **가족을 누르면 학습된 사진**(자동 학습 / 직접 등록, 점수 표시, 0.40 미만 빨간색)을 보고 잘못된 사진을 지울 수 있음 |

알림: 매일 밤 9시 이후 지정할 방문자가 있으면 요약 알림, 문 열기 실패 같은 경고는 15분 안에 알림 (Firebase 없이 WorkManager로 서버를 확인).

---

## 보안

- 저장소에는 비밀번호·토큰·얼굴 데이터를 올리지 않습니다 (`.gitignore`). 이 값들은 소형 PC의 `~/face_ai/.env` 에만 있습니다.
- 앱 서버는 **Tailscale 주소에만** 열립니다. 공유기 포트포워딩은 하지 않습니다.
- 모든 요청은 접속 토큰이 있어야 하고, 원격 문 열기는 PIN이 추가로 필요합니다. PIN은 해시(PBKDF2)로만 저장됩니다.
- 토큰을 바꾸려면: `.env`에서 `API_TOKEN` 줄 삭제 → `python api.py token` → `sudo systemctl restart face-api` → 앱에 새 토큰 입력.
- 다른 사람 얼굴(Unknown)은 소형 PC에만 저장되고, 지정하지 않으면 14일 뒤 자동 삭제됩니다.

## 문제 해결

| 증상 | 원인 / 해결 |
|---|---|
| 방문자 탭에 Unknown이 안 모임 | `patch_v5.py` 적용 여부 확인: `grep -c "Unknown 저장" ~/face_ai/recognize.py` |
| 앱이 켜지자마자 꺼짐 (1.0.2 이하) | R8이 WorkManager DB 생성자를 제거한 문제 → **1.0.3**에서 `proguard-rules.pro`로 해결 |
| "서버에 연결할 수 없어요" + 브라우저에서 `ERR_CONNECTION_REFUSED` | 폰→소형 PC는 연결됨, 앱 서버가 꺼져 있음 → `systemctl status face-api`, `journalctl -u face-api -n 20` |
| 브라우저에서 응답 없음(타임아웃) | 폰의 Tailscale이 꺼져 있음 |
| "토큰이 맞지 않아요" | 토큰 앞뒤 공백, I / l / 1 혼동 확인. 복사해서 붙여넣기 권장 |
| 앱이 비정상 종료됨 화면 | 앱이 마지막 종료 원인(자바·네이티브)을 보여줌 → **내용 복사** 후 확인 |

## 앱 빌드 (직접 빌드할 때)

```bash
cd app
flutter pub get
flutter build apk --release        # build/app/outputs/flutter-apk/app-release.apk
```

Flutter 3.50, Android SDK 36, JDK 17 이상. 릴리스 빌드는 현재 디버그 키로 서명되어 있습니다.

## 변경 기록

| 버전 | 날짜 | 내용 |
|---|---|---|
| 1.0.4 | 2026-12-29 | 설정 → 가족을 누르면 학습된 사진 보기·지우기. Unknown 수집 기준 완화 (`patch_v5.py`) |
| 1.0.3 | 2026-12-28 | 첫 공개 버전. 시작 시 충돌(R8) 수정 |
