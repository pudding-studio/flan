# Flan

AI 캐릭터와 대화하는 Flutter 기반 안드로이드 채팅 앱입니다.
Google Gemini API를 활용한 자연스러운 롤플레이 대화 경험을 제공합니다.

---

## 주요 기능

- **캐릭터 관리** — 이름, 설명, 페르소나, 캐릭터북, 표지 이미지 등 세부 설정 지원
- **채팅 룸** — 캐릭터별 독립된 대화 공간, 대화 이력 영구 저장
- **AI 대화** — Google Gemini / Gemini Enterprise (구 Vertex AI) 기반 실시간 스트리밍 응답
- **자동 요약** — 긴 대화를 자동으로 요약해 컨텍스트 관리
- **에이전트 모드** — 툴 호출을 통해 캐릭터 및 채팅 데이터를 조회·조작하는 AI 에이전트
- **씬 핀** — 대화 내 위치·날짜·시간 핀을 자동 감지해 씬 구분 삽입
- **포맷 변환** — 외부 캐릭터 카드 형식 가져오기/내보내기
- **[리스렐름 에셋봇](docs/RISU_ASSET_CHECKLIST.md)** — CHARX·PNG·JSON에서 내장 이미지, HTML 상태창, 동작 버튼과 미디어를 가져옵니다. 버튼으로 바꾼 설정은 채팅방과 분기별로 저장됩니다.

### 보조 프롬프트의 메시지 역할

**설정 → 보조 프롬프트 → SNS**에서 생성, 게시글 댓글, 댓글의 댓글 탭을 각각 편집하고 저장할 수 있습니다. 일기, 뉴스 기사와 이벤트, Flan 에이전트, 채팅 프롬프트 번역, 에이전트 요약에서도 같은 편집기를 사용합니다.

1. 본문 위의 역할을 눌러 **System**, **User**, **Assistant** 중 하나를 고릅니다. 이전에 저장한 본문은 System으로 열립니다.
2. **메시지 추가**로 예시 질문과 답변을 이어서 작성합니다. 각 메시지 옆의 메뉴에서 순서를 바꾸거나 삭제할 수 있습니다.
3. 자국어와 영어 본문은 같은 역할을 사용합니다. **영어 프롬프트 사용**을 켰을 때 영어가 비어 있는 메시지는 자국어 본문을 사용합니다.
4. 편집한 탭마다 **저장**을 누릅니다. System 본문은 하나의 지시문으로 합쳐지고, User와 Assistant는 목록 순서대로 실제 입력 앞에 들어갑니다.

### 프롬프트 가져오기

**채팅 프롬프트 → 프롬프트** 탭, **보조 프롬프트**의 각 편집 화면, **기본 요약 → 프롬프트** 탭에서 다음 두 방법을 사용할 수 있습니다.

- **메인에서 가져오기**를 누르고 저장된 메인 프롬프트를 고릅니다. 항목을 체크하면 원본의 선택지가 나타납니다. 예를 들어 **분량 → 길게**를 선택하면 그 항목의 자국어와 영어 본문에서 ‘분량’에 연결된 모든 조건이 함께 바뀝니다. 다른 항목은 따로 고를 수 있습니다.
- 본문 조건은 원본의 기본 프리셋 값을 먼저 보여줍니다. 기본값이 없거나 **원문 유지**를 선택한 경우에는 조건식이 그대로 복사됩니다. 선택지 이름을 확인할 수 없는 조건은 양쪽 문구를 보고 직접 고를 수 있습니다. 정보 아이콘을 누르면 조건식을 볼 수 있습니다.
- **로그 붙여넣기**는 **설정 → 로그**에서 복사한 **Request**나 역할이 표시된 대화를 System, User, Assistant로 나눕니다. 본문에 여러 메시지를 직접 붙여넣어도 미리보기가 열립니다. 분리 없이 붙여넣으려면 상단 클립보드 아이콘을 누릅니다.

미리보기에서 필요한 메시지만 선택하고 역할을 확인한 뒤 **추가** 또는 **덮어쓰기**를 누릅니다. 메인에서 가져오면 원본의 순서와 두 언어의 본문을 복사합니다. 로그는 현재 편집 언어에 들어가며, 덮어쓰기를 확인하면 두 언어의 기존 본문이 함께 교체됩니다. 기본 요약은 한 언어만 사용합니다.

가져올 때 대상의 채팅·요약대상 항목은 남고, 상태창이나 기능별 출력 형식은 맨 뒤에 놓입니다. 방패 아이콘이 있는 형식도 직접 수정하거나 옮길 수 있습니다. 메인과 보조 프롬프트는 편집기에서 저장하고, 기본 요약은 화면을 닫을 때 저장됩니다.

요청 로그에는 실제 대화와 이름이 들어 있을 수 있습니다. 선택한 본문은 그대로 복사되므로 미리보기에서 불필요한 내용을 제외하세요. [가져오기 동작과 검증 항목](docs/PROMPT_IMPORT_CHECKLIST.md)에서 자세한 내용을 확인할 수 있습니다.

## 기술 스택

| 항목 | 내용 |
|------|------|
| Framework | Flutter 3.x (Dart ^3.7) |
| AI | Google Gemini API, Gemini Enterprise (구 Vertex AI) |
| Database | SQLite (sqflite) |
| State Management | Provider |
| Analytics | Firebase Analytics, Crashlytics |
| Platform | Android (min SDK 21) |

## 프로젝트 구조

```
lib/
├── models/          # 데이터 모델 (캐릭터, 채팅 메시지 등)
├── screens/         # UI 화면 (캐릭터, 채팅, 에이전트, 설정)
├── services/        # 비즈니스 로직 (AI, 에이전트, 요약)
├── database/        # SQLite 데이터베이스 헬퍼
├── utils/           # 유틸리티 (메타데이터 파서 등)
└── widgets/         # 재사용 가능한 위젯
assets/
└── defaults/        # 기본 캐릭터, 프롬프트 템플릿
```

## 시작하기

### 필수 조건

- Flutter SDK 3.38.10과 Dart 3.10.9에서 테스트했습니다.
- Android Studio 또는 VS Code
- Google Gemini API 키 (또는 Gemini Enterprise / 구 Vertex AI 설정)
- iOS 빌드는 현재 Firebase 플러그인에 맞춰 iOS 15 이상을 대상으로 합니다. Apple 플랫폼의 빌드 검증 범위는 [점검표](docs/BUGFIX_CHECKLIST.md#검증-기록)에 기록했습니다.

### 실행

```bash
flutter pub get
flutter run
```

### 웹에서 실행

웹에서는 SQLite를 실행할 워커와 WebAssembly 파일이 필요합니다. 처음 내려받은 작업 폴더에서는 다음 명령으로 두 파일을 생성한 뒤 실행하세요.

```bash
flutter pub get
dart run tool/setup_web_db.dart
flutter run -d chrome
```

### 테스트

```bash
flutter analyze --no-pub
flutter test --no-pub
dart run tool/test_web.dart
```

마지막 명령은 Chrome에서 실행할 수 있는 테스트를 모아 실행합니다. PDF 검증에 쓰는 앱 글꼴은 테스트 중에만 임시 폴더에 복사합니다.

[오류 및 사용성 점검표](docs/BUGFIX_CHECKLIST.md)에서 위험도별 수정 내용과 검증 범위를 확인할 수 있습니다.

### 릴리즈 빌드 (AAB)

```bash
flutter build appbundle --release
```

디버그 심볼 포함 빌드:

```bash
flutter build appbundle --release \
  --split-debug-info=build/debug-symbols \
  --obfuscate
```

---

## 라이선스

이 프로젝트는 [Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)](LICENSE) 라이선스 하에 배포됩니다.

- **공유** — 어떤 매체나 형식으로든 복제 및 재배포 가능
- **변경** — 리믹스, 변형, 2차 저작물 제작 가능
- **단, 다음 조건을 따라야 합니다:**
  - **저작자 표시 (BY)** — 적절한 출처 및 저작자를 표시해야 합니다
  - **비영리 (NC)** — 상업적 목적으로 사용할 수 없습니다
  - **동일 조건 변경 허락 (SA)** — 2차 저작물은 동일한 라이선스로 배포해야 합니다

자세한 내용은 [LICENSE](LICENSE) 파일을 참고하세요.
