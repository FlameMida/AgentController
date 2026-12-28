<p align="center">
  <img src="./assets/brand-e/readme/ko/hero.svg" width="100%" alt="AgentController는 블루투스 TV 리모컨을 Mac의 한 손 컨트롤러로 바꾸고, 리모컨 마이크를 음성 입력으로 연결합니다.">
</p>

<p align="center">
  <a href="./README.md">简体中文</a> ·
  <a href="./README.en.md">English</a> ·
  <a href="./README.ja.md">日本語</a> ·
  <strong>한국어</strong>
</p>

<p align="center">
  <a href="https://flamemida.github.io/AgentController/en/">공식 웹사이트 (EN)</a> ·
  <a href="https://flamemida.github.io/AgentController/">중국어 웹사이트</a> ·
  <a href="https://github.com/FlameMida/AgentController/issues/new/choose">이슈 제보</a>
</p>

<p align="center">
  <a href="#01-프로젝트-소개">소개</a> ·
  <a href="#02-실제-화면">실제 화면</a> ·
  <a href="#03-설치-방법">설치 방법</a> ·
  <a href="#04-기능-및-기술-아키텍처">기능과 기술</a> ·
  <a href="#05-오픈소스-라이선스-및-감사의-글">라이선스</a> ·
  <a href="#06-기여-및-피드백">기여 및 피드백</a>
</p>

<p align="center">
  <code>v1.2.2</code> · <code>macOS 14+ (Apple Silicon)</code> · <code>네이티브 Swift 6 · 외부 의존성 제로</code> · <a href="./LICENSE">GPL-3.0</a> · <a href="./DESIGN.md">DESIGN.md</a> · <a href="./Architecture.md">Architecture.md</a>
</p>

---

<a id="01-프로젝트-소개"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-01.svg" width="100%" alt="01 프로젝트 소개: 물리적으로 분리된 BLE HID 및 ATVV 듀얼 채널 개요.">
</p>

**AgentController**는 macOS에서 AI Agent를 사용하는 개발자를 위한 네이티브 한 손 컨트롤 콘솔입니다(Bundle ID: `com.agentcontroller.app`). 서로 완전히 독립된 두 개의 BLE 채널을 통해 일반 블루투스 TV 리모컨을 데스크톱 명령 장치로 전환합니다:

- **키 입력 채널(BLE HID)**: 방향 패드, OK, 뒤로, 메뉴, 홈, TV 전용 키가 전면 앱과 터미널 CLI 프로세스에 따라 자동으로 전환됩니다. 파괴적인 HID Seize 방식을 사용하지 않으므로 실제 키보드, 마우스, 미디어 키를 방해하지 않습니다.
- **음성 입력 채널(BLE ATVV)**: 리모컨 음성 키를 누르고 말하면 `16 kHz IMA ADPCM` 오디오 스트림을 실시간 수신해, 내장된 Apple 공증 **BlackHole 2ch** 가상 오디오 드라이버를 거쳐 Tencent Chatterfly, Doubao IME, NetEase Bageshuo 또는 macOS 시스템 받아쓰기로 바로 전달합니다.
- **네이티브 무의존 아키텍처**: 순수 Swift 6 / SwiftUI / AppKit / SceneKit / ScreenCaptureKit으로 구현했습니다. 기본으로 Dock을 차지하지 않는 메뉴 막대 전용 Accessory 모드로 상주하며, 4종의 다크 옵시디언 Liquid Glass 오버레이로 직관적인 한 손 조작을 제공합니다.

---

<a id="02-실제-화면"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-02.svg" width="100%" alt="02 실제 화면: 자동 인식 리모컨 4종과 V1 실제 macOS 인터페이스 캡처.">
</p>

### 자동 인식 하드웨어 라인업 (Blender 정투영 렌더링)

블루투스 연결 시 HID `VID/PID` 또는 BLE Device Information Service(DIS) 식별자를 읽어 전용 SceneKit 3D 모델, 2D 일러스트, 물리 키 배열을 자동으로 불러옵니다:

<p align="center">
  <img src="./assets/brand-e/readme/hardware-lineup.png" width="100%" alt="자동 인식되는 리모컨 4종을 같은 축척으로 나란히 배치한 Blender 정투영 이미지. 왼쪽부터 RC003-MS, RC001-MS, G9N9N, GY3LE.">
</p>

| 모델명 | 표시 이름 | 크기 (mm) | 키 수 | 자동 인식 식별자 |
| --- | --- | --- | --- | --- |
| **RC003-MS** | Xiaomi 블루투스 리모컨 2 Pro | `138.0 × 35.0 × 8.9` | 13키 | `VID 0x2717 · PID 0x32B8` |
| **RC001-MS** | Xiaomi 블루투스 리모컨 2 | `146.5 × 37.0 × 14.3` | 13키 | `VID 0x2717 · PID 0x32B9` |
| **G9N9N** | Chromecast 음성 리모컨 | `122.0 × 38.0 × 18.0` | 15키 (측면 음량 키 포함) | `VID 0x18D1 · PID 0x9450` |
| **GY3LE** | Google TV Streamer 리모컨 | `137.0 × 38.0 × 16.0` | 15키 (측면 및 별표 키 포함) | `BLE DIS · GY3LE` |

### V1 설정 창 및 핵심 화면 캡처

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-wide-dark.png" width="100%" alt="와이드 창 1160×744 키 매핑 화면: 플로팅 Liquid Glass 사이드바, 동일 평면 3D 콜아웃, 고정 3슬롯 인스펙터.">
      <p align="center"><sub><strong>와이드 3D 키 매핑 화면 (1160×744)</strong><br>하드웨어 패스포트, 2행 씬 배너, 동일 평면 3D 콜아웃, 고정 3슬롯 인스펙터</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-narrow-dark.png" width="100%" alt="내로우 창 800×816 전용 레이아웃: 왼쪽 172px 3D 받침대와 오른쪽 2열 무스크롤 전체 키 매트릭스.">
      <p align="center"><sub><strong>독립 내로우 레이아웃 (&lt; 960px 중단점)</strong><br>184px 사이드바, 172px 3D 받침대 + 2열 무스크롤 전체 키 매트릭스 + 하단 전체 폭 인스펙터</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/fullscreen-3d-dark.png" width="100%" alt="전체 화면 3D 인터랙티브 미리보기: 다크 옵시디언 반투명 배경, 4개 시점 프리셋, 하단 3슬롯 바.">
      <p align="center"><sub><strong>전체 화면 3D 인터랙티브 미리보기</strong><br>다크 프로스트 글래스 배경, 178px 콜아웃, 4개 카메라 프리셋, 여백 탭 또는 Esc로 종료</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/profiles-modal-dark.png" width="100%" alt="비활성 씬(Spotify) 전용 독립 모달 편집 시트(970×642). 메인 매핑 화면의 Claude Code 상태에 영향을 주지 않습니다.">
      <p align="center"><sub><strong>비활성 씬 독립 모달 편집 (970×642)</strong><br>현재 활성 매핑 화면을 방해하지 않고 Spotify 등 임의 프로필을 독립 시트에서 편집</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/voice-studio-dark.png" width="100%" alt="음성 스튜디오 화면: 실시간 오디오 체인, 내장 BlackHole 2ch v0.7.1 상태, 4종 음성 입력 도구 자동 감지.">
      <p align="center"><sub><strong>음성 스튜디오 및 오디오 체인 모니터</strong><br>공식 서명 BlackHole 2ch v0.7.1 내장 관리 및 4종 음성 입력 도구 단축키 자동 동기화</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/general-permissions-dark.png" width="100%" alt="일반 설정 화면: 하드웨어 패스포트, 기본 활성화 Dock 숨김 옵션, 4가지 시스템 권한 실시간 상태 및 원클릭 재확인 카드.">
      <p align="center"><sub><strong>일반 설정 · 패스포트 및 4개 권한 실시간 확인 카드</strong><br>Dock 숨김 시 메뉴 막대 아이콘 자동 잠금 및 4가지 시스템 권한 원클릭 점검 지원</sub></p>
    </td>
  </tr>
</table>

### 다크 옵시디언 메뉴 막대 및 4종 동방향 모션 시스템 오버레이

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/menubar-obsidian-dark.png" width="100%" alt="다크 옵시디언 Liquid Glass 메뉴 막대 패널(324pt): 리모컨 실물 썸네일, 배터리 잔량, 현재 활성 씬 바로가기 행.">
      <p align="center"><sub><strong>다크 옵시디언 Liquid Glass 메뉴 막대 (324pt)</strong><br>실제 모델 썸네일, 실시간 배터리, 독립된 「현재 활성 씬」 매핑 바로가기</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-window-picker-dark.png" width="100%" alt="창 선택기 오버레이: 직전 창 자동 사전 선택, 부드러운 파란 포커스 링 이동, 1회성 화면 기록 안내 바.">
      <p align="center"><sub><strong>창 선택기 (전체 데스크톱 및 최소화 창 포함)</strong><br>직전 창 자동 사전 선택, 화면 기록 허용 시 ScreenCaptureKit 실시간 썸네일로 자동 업그레이드</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-control-island-dark.png" width="100%" alt="앱 제어 모드 상단 다이내믹 아일랜드(4키 요약), 우하단 클릭스루 배지, 하단 다크 힌트 바.">
      <p align="center"><sub><strong>앱 제어 모드 다이내믹 아일랜드 3종 세트</strong><br>상단 4키 요약 아일랜드, 클릭스루 우하단 배지, 하단 다크 힌트 바</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-system-menu-hold-dark.png" width="100%" alt="시스템 기능 메뉴: 3×3 SF Symbols 격자와 위험 동작 3.0초 상향 빨강 채움 안전 확인 UI.">
      <p align="center"><sub><strong>시스템 기능 메뉴 (3.0초 상향 채움 안전 확인)</strong><br>앱 종료, 화면 잠금, 디스플레이 잠자기는 OK 또는 마우스 3초 길게 누르기로 오작동 방지</sub></p>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./assets/readme/screenshots/overlay-app-wheel-dark.png" width="76%" alt="8노드 플로팅 Liquid Glass 앱 휠: 사각 외곽선 없는 원형 궤도, 최단 호 회전 지시점, 172px 중앙 프로스트 렌즈.">
  <br>
  <sub><strong>8노드 플로팅 Liquid Glass 앱 휠</strong> · 외곽 박스 없는 순수 원형 링과 최단 호 연속 회전으로 최근 앱 8개를 즉시 전환</sub>
</p>

---

<a id="03-설치-방법"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-03.svg" width="100%" alt="03 설치 방법: 리모컨 페어링, 앱 설치 또는 빌드, 권한 부여 및 선택적 BlackHole 2ch 설치.">
</p>

<p align="center">
  <img src="./assets/brand-e/readme/ko/install-path.svg" width="100%" alt="블루투스 페어링부터 고정 인증서 서명, TCC 권한 설정, 선택적 BlackHole 2ch 오디오 드라이버 설치 흐름도.">
</p>

### 시스템 요구 사항

- **운영체제**: macOS 14.0(Sonoma) 이상 (macOS 26/27 네이티브 Liquid Glass 지원, 구버전 및 「투명도 줄이기」 활성 시 고대비 재질로 자동 폴백)
- **지원 하드웨어**: Xiaomi 블루투스 리모컨 2 Pro(`RC003-MS`), Xiaomi 블루투스 리모컨 2(`RC001-MS`), Chromecast 음성 리모컨(`G9N9N`), Google TV Streamer 리모컨(`GY3LE`). 기타 표준 HID Consumer 리모컨은 일반 프로필로 동작
- **소스 빌드 도구**: Apple Silicon(`arm64`) macOS 및 Xcode(Swift 6 SDK 및 `SwiftUIMacros` 플러그인) — 외부 패키지 관리자 불필요

### 방법 A: 사전 빌드 릴리스 다운로드 (권장)

1. [GitHub Releases](https://github.com/FlameMida/AgentController/releases)에서 최신 `AgentController-1.2.2.zip` 또는 `.dmg`를 받아 `AgentController.app`을 `/Applications` 폴더로 복사합니다.
2. macOS 「시스템 설정 → Bluetooth」에서 리모컨을 페어링합니다(Xiaomi: `홈 + 뒤로` 약 3초 길게 누르기, Google: `뒤로 + 홈` 길게 누르기).
3. `AgentController`를 실행하고 초기 가이드에 따라 **Bluetooth**, **입력 모니터링**, **손쉬운 사용** 권한을 허용합니다(이후 「일반 → 시스템 권한 및 인증」에서 언제든 상태 확인 및 원클릭 이동 가능).
4. 리모컨 마이크로 음성 입력을 사용하려면 초기 가이드 또는 「음성」 페이지에서 내장된 Apple 공증 **BlackHole 2ch v0.7.1** 드라이버를 원클릭 설치합니다.

### 방법 B: 소스에서 직접 빌드 및 고정 인증서 서명

> **왜 `scripts/setup-signing.sh`를 먼저 실행하나요?**
> macOS TCC 권한(손쉬운 사용 / 입력 모니터링)은 코드 서명의 Designated Requirement에 고정됩니다. 고정 로컬 인증서 `AgentController Dev`로 서명하면 다시 빌드해도 권한이 유지되며, `scripts/package.sh`는 ad-hoc 서명으로의 암묵적 폴백을 허용하지 않습니다.

```bash
# 1. 저장소 클론
git clone https://github.com/FlameMida/AgentController.git
cd AgentController

# 2. 디버그 빌드 및 내장 전체 자가 테스트 실행 (swift build 미사용)
./build.sh
.build/AgentController --self-test

# 3. 최초 1회 고정 서명 인증서 "AgentController Dev" 생성
./scripts/setup-signing.sh

# 4. Release 빌드, 서명 및 검증 (dist/AgentController.app 생성)
./scripts/package.sh
./scripts/package-lint.sh

# 5. 응용 프로그램 폴더 설치 및 실행
cp -R dist/AgentController.app /Applications/
open /Applications/AgentController.app
```

<details>
<summary>개발 및 진단용 CLI 옵션</summary>

```bash
.build/AgentController --ui-preview                                   # 블루투스/HID 연결 없이 GUI 미리보기 실행
.build/AgentController --doctor                                       # 전체 환경 진단 보고서 출력
.build/AgentController --self-test mapping                            # 단일 자가 테스트 스위트 실행
.build/AgentController --snapshot /tmp/snaps --snapshot-preset readme # README용 다크 실기 스크린샷 렌더링
```

</details>

---

<a id="04-기능-및-기술-아키텍처"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-04.svg" width="100%" alt="04 기능 및 기술 아키텍처: 분리된 BLE 듀얼 채널, 자동 추종 씬, 음성 스튜디오.">
</p>

### 4.1 물리적으로 분리된 듀얼 BLE 채널

<p align="center">
  <img src="./assets/brand-e/readme/ko/ble-channels.svg" width="100%" alt="HID 키 리매핑 경로와 ATVV 16 kHz IMA ADPCM 음성 스트리밍 경로를 완전히 분리한 듀얼 BLE 아키텍처 다이어그램.">
</p>

- **키 입력**: BLE HID(`0x07` + `0x0C`) → `hidutil` 리매핑 → `CGEventTap` / 보안 입력 네이티브 보호 → `MappingEngine` → 전면 앱 동작.
- **음성 입력**: ATVV GATT(`AB5E000x`) → `16 kHz IMA ADPCM` 디코딩 → `AudioBridge` → `BlackHole 2ch v0.7.1` → 음성 입력 도구. `AudioBridge`는 `BlackHole2ch_UID`에 엄격하게 바인딩되며 장치를 사용할 수 없으면 즉시 전달을 중단합니다(절대 Mac 스피커로 폴백하지 않음).

### 4.2 자동 추종 씬 및 독립 음성 스튜디오

<p align="center">
  <img src="./assets/brand-e/readme/ko/scene-voice-map.svg" width="100%" alt="상단에 7개 AI Agent와 4개 음악 플레이어, 하단에 씬 독립적인 4개 음성 입력 도구를 배치한 토폴로지 다이어그램.">
</p>

| 기능 영역 | V1 구현 상세 |
| --- | --- |
| **14개 내장 스마트 씬** | AI Agent 7종(Claude Code, Codex CLI, Antigravity, Antigravity CLI, Claude Desktop, ChatGPT, Pi Agent), 음악 플레이어 4종(Spotify, YouTube Music, QQ Music, NetEase Cloud Music), Chrome, Feishu 및 글로벌 기본값. 터미널 내 전면 CLI 프로세스(`claude`, `codex` 등)를 실시간 감지해 자동 전환합니다. |
| **3슬롯 한 손 오작동 방지 모델** | 모든 키에 「직접 탭 / 길게 누르기 / TV 전용 모드」 고정 3슬롯을 제공하며, 씬 전용 덮어쓰기만 6px 앰버 점으로 명확히 표시합니다. 상속 슬롯의 명시적 비활성화와 글로벌 바로 편집을 지원하며, 비활성 씬은 `970×642` 독립 모달에서 메인 화면을 오염시키지 않고 편집합니다. |
| **Secure Input 보안 입력 보호** | 비밀번호 입력창이나 `sudo` 실행으로 macOS 커널 보안 입력이 활성화되면 방향키, OK, 음량±(Google 리모컨은 음소거 포함)를 네이티브로 유지하고 나머지 중계 키와 음성 키를 무음 처리해 입력 유출을 방지하며, 포커스를 뺏지 않는 하단 안내에 실제 사용 가능한 키를 표시합니다. |
| **ATVV `MIC_EXTEND` 자동 연장** | 10초마다 리모컨 마이크 세션을 자동 갱신해 15–30초 강제 끊김을 방지하며 최대 5분 후 안전하게 정지합니다. Tencent Chatterfly, Doubao IME, NetEase Bageshuo 및 macOS 시스템 받아쓰기의 로컬 단축키를 자동 감지합니다. |
| **AI Agent Hooks (`events.sock`)** | 로컬 Unix 소켓을 통해 선택적으로 `~/.claude/settings.json` Hooks와 연동하여 도구 승인 대기 시 비침습적 알림과 단일 인스턴스 창 활성화를 제공합니다. 실행 시 외부 설정 파일을 무단으로 수정하지 않습니다. |
| **4종 동방향 모션 오버레이** | 창 선택기(화면 기록 허용 시 `ScreenCaptureKit` 실시간 썸네일로 자동 업그레이드), 앱 제어 모드 다이내믹 아일랜드 3종 세트, 시스템 기능 메뉴(3.0초 상향 채움 확인 및 BLE 연결 해제 시 즉시 취소), 8노드 플로팅 Liquid Glass 앱 휠. |
| **고립 방지 상주 및 권한 점검** | `LSUIElement=true`(메뉴 막대 전용)를 기본 활성화하고 Dock 숨김 시 메뉴 막대 아이콘을 잠급니다. 일반 설정의 「시스템 권한 및 인증」 카드에서 4개 시스템 권한 상태를 언제든 확인하고 바로 이동할 수 있습니다. |

전체 서브시스템 계약 및 디자인 규격은 [Architecture.md](./Architecture.md)와 [DESIGN.md](./DESIGN.md)에서 확인할 수 있습니다.

---

<a id="05-오픈소스-라이선스-및-감사의-글"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-05.svg" width="100%" alt="05 오픈소스 라이선스 및 감사의 글: AgentController GPL-3.0, MiRemote MIT, BlackHole 2ch GPL-3.0.">
</p>

| 프로젝트 / 구성 요소 | 라이선스 | 귀속 및 안내 |
| --- | --- | --- |
| **AgentController** | [GNU GPL v3.0](./LICENSE) | 모든 소스 코드, 3D 자산 매니페스트, 빌드·패키징 스크립트 및 UI 구현은 GPL-3.0으로 공개됩니다. |
| **MiRemote** | [MIT License](./THIRD_PARTY_LICENSES.md) | 초기 아키텍처 기반과 BLE HID / ATVV 프로토타입의 일부는 MiRemote 프로젝트에서 유래했습니다. 전체 MIT 저작권 및 허가 고지는 [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md)에 보존되어 있습니다. |
| **BlackHole 2ch (`v0.7.1`)** | [GNU GPL v3.0](https://github.com/ExistentialAudio/BlackHole) | Existential Audio Inc.가 제작한 macOS 제로 레이턴시 가상 오디오 루프백 드라이버입니다. 수정하지 않은 Apple Developer ID 서명·공증 공식 `.pkg`를 내장하며 `pkgutil --check-signature` 및 SHA-256으로 검증합니다. |

> 본 프로젝트에 언급된 모든 제3자 제품명, 하드웨어 모델 식별자 및 브랜드 로고는 각 소유자의 자산이며, 하드웨어 자동 인식 및 앱 연동 표시 용도로만 사용됩니다.

---

<a id="06-기여-및-피드백"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ko/section-06.svg" width="100%" alt="06 기여 및 피드백: GitHub Issues, Pull Requests 및 보안 취약점 비공개 신고.">
</p>

신규 블루투스 리모컨 지원(`.usdz` 모델, 2D 일러스트, 키맵), AI Agent 씬 프리셋, 음성 입력 도구 감지기 및 버그 수정 기여를 환영합니다:

- **버그 신고 및 기능 제안**: macOS 버전, 리모컨 모델명, `.build/AgentController --doctor` 진단 출력과 함께 [GitHub Issues](https://github.com/FlameMida/AgentController/issues)에 등록해 주세요.
- **Pull Request 제출**: [CONTRIBUTING.md](./CONTRIBUTING.md) 및 [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md)를 확인하고, `./build.sh && .build/AgentController --self-test`, `bash -n scripts/*.sh`, `bash scripts/check-readme-assets.sh`가 모두 통과하는지 확인해 주세요.
- **보안 취약점 제보**: 미패치 보안 문제는 공개 Issue로 올리지 말고 [SECURITY.md](./SECURITY.md)의 비공개 Security Advisories 절차로 전달해 주세요.
