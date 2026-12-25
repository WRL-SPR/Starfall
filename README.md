![Starfall — Voice and text for your Mac](assets/starfall-banner.svg)

<p align="center">
  <a href="#시작하기">시작하기</a> · <a href="#모델-선택">모델 선택</a> · <a href="#검증-범위">검증 범위</a> · <a href="#개발">개발</a> · <a href="LICENSE">MIT</a>
</p>

<img align="right" src="assets/starfall-icon.png" width="108" alt="Starfall 앱 아이콘">

**Starfall**은 음성이나 글로 Mac 앱을 조작하는 개인용 베타입니다. 상단 위젯에 “계산기에서 8 더하기 9를 계산해 줘”라고 요청하면 작업 포인터가 계산기 버튼을 누르고, 결과는 하단 자막에 표시됩니다.

실제로 앱을 조작하려면 요청에 대상 앱을 넣어 주세요. “8 더하기 9는?”처럼 답만 묻는 질문에는 화면을 조작할 필요가 없습니다.

## 시작하기

현재 저장소는 **개발용 소스**입니다. 이미 Starfall을 설치했다면 아래 순서로 시작하세요. 처음 빌드하는 경우 [개발](#개발)에서 필요한 런타임과 서명 조건을 먼저 확인하세요.

1. 메뉴 막대의 별을 우클릭해 **설정 → 일반**에서 화면 언어와 위젯 위치를 선택합니다. 기본 조작 모드는 백그라운드를 권장합니다.
2. **설정 → 음성**에서 로컬 음성 모델을 준비합니다. 한국어 인식 언어는 화면 언어와 별도로 고를 수 있습니다.
3. **설정 → 모델 → 위젯 도우미**에서 음성·텍스트 요청을 처리할 도구를 선택합니다.
4. 위젯을 클릭해 글을 입력하거나 마이크를 눌러 말합니다. 음성 단축키는 **설정 → 단축키**에서 확인합니다.

| 위젯 상태 | 사용 방법 |
| --- | --- |
| 입력 대기 | 입력창을 클릭하면 펼쳐집니다. 닫은 위젯은 메뉴 막대에서 다시 표시할 수 있습니다. |
| 듣는 중 | 청보라색 성운의 십자별이 목소리 크기에 반응합니다. 말끝을 감지하면 요청을 보냅니다. |
| 작업 중 | 별도 포인터로 작업 위치를 표시합니다. 위젯을 눌러 스타폴 작업을 중지할 수 있습니다. |
| 답변 | 검은 반투명 캡슐이 하단에서 위로 올라갑니다. 최대 세 줄을 표시하고 닫기 한 번으로 대기 중인 문장까지 지웁니다. |

## 모델 선택

| 항목 | ChatGPT | Claude Code |
| --- | --- | --- |
| 연결 | 공식 Codex의 ChatGPT 계정 | 공식 Claude Code의 로그인 세션 |
| 요청 | 기본 제공자로 ChatGPT plan을 설정 | 위젯 도우미에서 Claude Code 선택 |
| 음성 | 로컬 인식과 연속 대화 지원 | 로컬 인식 후 한 요청씩 전달 |
| 조작 | Starfall의 기본 작업 실행 경로 | 대화형 터미널에서 Starfall MCP 도구 호출 |
| 확인 | 앱의 작업 승인 정책 적용 | Claude Code의 승인과 앱의 작업 승인 정책 적용 |

Claude Code는 첫 요청에서 터미널을 열고, 다음 요청부터 **같은 터미널을 재사용**합니다. 첫 실행에서 작업 폴더를 확인하세요. 요청 읽기와 답변 전송은 자동으로 허용되고, 화면 확인과 클릭은 터미널에서 직접 승인합니다. 터미널을 닫았거나 이전 작업의 승인 창이 남아 있으면 새 터미널이 열립니다.

스타폴에서 중지하면 진행 중이던 요청의 화면 공유, 조작, 답변은 모두 거부됩니다. 열린 터미널은 닫히지 않습니다. 요청이 쌓이면 이전 대화가 함께 전송되어 사용량이 늘 수 있으니, 필요할 때 터미널을 닫고 새로 시작하세요.

구독 사용량과 추가 사용 요금은 각 계정 설정을 따릅니다. 별도 API 키를 쓰는 제공자는 과금 방식이 다릅니다. [Claude 연결 스크립트](app/Resources/Starfall-Claude.command) · [MCP 도구](app/Resources/starfall_mcp.py)

## 화면과 개인정보

- 음성 입력에는 마이크, 화면 확인에는 화면 기록, 앱 조작에는 macOS의 앱 제어 권한이 필요합니다. 권한 목록에서 설치한 Starfall의 이름과 아이콘을 확인하세요.
- 로컬 음성 인식은 Mac에서 처리합니다. 최종 문장과 작업에 필요한 화면·앱 정보는 선택한 서비스에 전달될 수 있습니다. 화면 공유 전 민감한 창을 정리하세요.
- 백그라운드 전체 화면 모드에서는 요청이 들어올 때 캡처를 시작합니다. 다른 앱이 가린 버튼을 찾지 못하면 작업을 중단할 수 있습니다.

## 검증 범위

| 실제 Mac에서 확인한 항목 | 결과 |
| --- | --- |
| Claude Code로 계산기 조작 | 7 + 6을 입력하고 등호까지 눌러 13 확인 |
| 위젯에서 Claude로 요청 | 기존 결과 13이 새 식 8 + 9와 결과 17로 변경되고 하단 자막에 완료 표시 |
| 자막과 중지 | 세 줄 제한, 전체 닫기, 정지 후 새 요청 시작 확인 |

**검증이 더 필요한 부분**은 Claude 음성 입력부터 자막까지의 전체 과정, 다른 앱에 가려진 창 조작, 고주사율 모니터에서의 장시간 성능입니다. Claude 터미널 재사용은 자동 테스트로만 확인했으며 실제 Mac에서의 확인이 필요합니다. 화면 확인과 클릭의 자동 승인은 적용하지 않았습니다.

## 개발

macOS용 Swift 클라이언트와 Python 작업 엔진을 함께 사용합니다. 저장소 루트에서 실행하세요.

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -e '.[dev]'
python -m unittest discover -s tests -p 'test_starfall_claude.py'
cd app
swift build -c release --product FreefallApp
swift test --filter 'AnswerLayoutTests|WidgetDockTests'
```

Swift 빌드 결과는 실행 파일입니다. 서명된 전체 앱을 만들려면 호환되는 기존 앱의 Python 3.13 런타임과 로컬 코드 서명 인증서가 필요합니다. [번들 구성](app/scripts/stage-starfall.sh)과 [서명](app/scripts/sign-starfall.sh)은 현재 개발 환경을 기준으로 작성됐습니다. 인증서와 개인 키는 저장소에 포함되지 않습니다. 업데이트 전 [압축 백업](app/scripts/backup-starfall.sh)을 권장합니다.

| 코드 | 역할 |
| --- | --- |
| [VoiceWidget.swift](app/Sources/FreefallApp/VoiceWidget.swift) | 입력창, 성운 애니메이션, 자막 |
| [AppState.swift](app/Sources/FreefallApp/AppState.swift) | 음성·텍스트 전달, 중지, 모델 선택 |
| [ClientSession.swift](app/Sources/FreefallClient/ClientSession.swift) | 화면 캡처와 Mac 동작 |
| [session.py](src/freefall/server/session.py) | 작업 상태, 요청 수명, 응답 전달 |

## 출처와 라이선스

Starfall은 [Freefall 0.3.1](https://github.com/walidboulanouar/freefall/tree/v0.3.1)에서 출발한 독립 macOS 프로젝트입니다. 원본의 저작권과 [MIT 라이선스](LICENSE)를 유지합니다. 설정 호환성을 위해 일부 모듈과 빌드 대상에 원래 이름이 남아 있습니다. [원본 문서](README-Freefall.md)는 이전 버전 참고용입니다.
