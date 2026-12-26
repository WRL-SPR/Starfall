![Starfall — Voice and text for your Mac](assets/starfall-banner.svg)

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14 이상">
  <a href="https://github.com/walidboulanouar/freefall/tree/v0.3.1"><img src="https://img.shields.io/badge/based%20on-Freefall%200.3.1-6b5bff" alt="Freefall 0.3.1 기반"></a>
</p>

<p align="center"><b>이미 구독한 AI로, 말하면 바로 움직이는 Mac 비서입니다.</b></p>

<p align="center">
  <a href="#설치">설치</a> · <a href="#동작-방식">동작 방식</a> · <a href="#기능">기능</a> · <a href="#모델-선택">모델 선택</a> · <a href="#안전">안전</a> · <a href="#개발">개발</a>
</p>

<img align="right" src="assets/starfall-icon.png" width="108" alt="Starfall 앱 아이콘">

**Starfall**은 음성이나 글로 Mac 앱을 조작하는 무료 오픈소스 베타입니다. 오픈소스 화면·음성 에이전트 [Freefall](https://github.com/walidboulanouar/freefall) 0.3.1을 바탕으로 만들었습니다. 위젯에 “맥 단축키 목록을 찾아 줘”라고 말하면 Apple 공식 안내 페이지를 찾아 브라우저에 열고, 결과를 화면 아래 자막으로 알려 줍니다. 클릭이 필요한 작업에서는 별도의 작업 포인터가 누르는 위치를 보여 줍니다.

### 목표

누구나 **이미 구독한 요금제나 로컬 LLM으로** 컴퓨터를 편하고 빠르게 조작하게 하는 것이 목표입니다. 다른 제품을 이기려는 프로젝트가 아닙니다.

- **빠르고 정확하게.** 지연 시간을 줄여 OpenAI Skydive에 가까운 조작 경험을 지향합니다.
- **적게 쓰면서.** 작업에 드는 토큰을 줄입니다.
- **쓰던 것으로.** 특정 구독 하나에 묶이지 않고 ChatGPT, Claude, 로컬 LLM 등 여러 에이전트를 골라 씁니다. 화면 조작을 공식 지원하는 Claude의 계정 연동도 이를 위한 것입니다.

아직 베타이며, 속도와 토큰 사용량은 계속 줄여 가는 중입니다.

| Freefall에서 이어받은 것 | Starfall에서 더하거나 바꾼 것 |
| --- | --- |
| 화면 캡처, 작업 엔진, 명령 문법, 안전 검사, MCP 서버 | 화면 위 위젯, 음성에 반응하는 성운 애니메이션, 하단 자막 |
| 네 가지 조작 모드와 여러 모델 제공자 | 한국어와 영어 화면 |
| ChatGPT 구독 연결 (Codex 방식) | OpenAI 공식 로그인을 통한 ChatGPT 구독 연결, Claude Code를 통한 Claude 구독 연결 |

Windows와 Linux용 코드는 원본에서 가져온 상태이며, Starfall은 Mac에서만 확인합니다.

## 설치

**Apple 칩(M1 이상)과 macOS 14 이상**이 필요합니다. Intel Mac에서는 실행되지 않습니다.

1. [Releases](https://github.com/jinquell/Starfall/releases)에서 `Starfall-…-arm64.dmg`를 내려받습니다.
2. DMG를 열고 **Starfall**을 **Applications** 폴더로 끌어다 놓습니다.
3. Starfall을 엽니다. 처음에는 macOS가 확인되지 않은 개발자의 앱이라며 막습니다. 경고를 닫고 **시스템 설정 → 개인정보 보호 및 보안** 아래쪽에서 **그래도 열기**를 누른 뒤 다시 확인합니다.

경고가 뜨는 이유는 이 앱이 Apple의 유료 개발자 인증서로 서명되거나 Apple의 검사(공증)를 받지 않았기 때문입니다. 반드시 위 Releases에서 받은 파일만 여세요. 받은 파일이 원본과 같은지는 터미널에서 `shasum -a 256 파일이름`을 실행해 릴리즈에 적힌 값과 비교하면 됩니다.

앱에는 자동 업데이트가 없습니다. 새 버전은 같은 방법으로 받아 기존 앱을 바꾸면 됩니다. 원본의 설치 명령과 DMG는 Starfall이 아니라 Freefall을 설치합니다.

### 처음 설정

1. 메뉴 막대의 별을 우클릭해 **설정 → 일반**에서 화면 언어와 위젯 위치를 선택합니다.
2. **설정 → 음성**에서 로컬 음성 모델을 준비합니다. 한국어 인식 언어는 화면 언어와 별도로 고를 수 있습니다.
3. **설정 → 모델**에서 요청을 처리할 모델을 선택합니다. 위젯의 모델 아이콘을 눌러 바꿀 수도 있습니다.
4. 위젯을 클릭해 글을 입력하거나 마이크를 눌러 말합니다. 음성 단축키는 **설정 → 단축키**에서 확인합니다. 마이크로 시작한 대화는 답변이 끝날 때마다 다시 듣기 시작하고, 위젯을 누르거나 Esc를 두 번 누르거나 “그만”이라고 말하면 끝납니다. macOS 기본 음성 인식을 쓰면 작업 중에도 듣습니다. 이때 한 말은 하던 일을 마친 뒤 이어서 처리하고, “아니,”로 시작하면 바로 바꿉니다. 대화 중에는 다른 앱의 소리가 나올 때 “스타폴”로 시작하는 말만 받습니다.

| 권한 | 쓰는 곳 |
| --- | --- |
| 화면 기록 | 모델에 보낼 화면 |
| 앱 제어(손쉬운 사용) | 버튼 누르기, 입력창 선택, 글 입력 |
| 마이크 | 음성 요청 |

권한은 터미널이 아니라 **Starfall**에 주어야 합니다. 화면 기록을 허용한 뒤에는 앱을 종료하고 다시 여세요.

## 동작 방식

```mermaid
flowchart LR
    W[위젯<br/>음성 또는 글] --> P
    S[화면<br/>바뀐 부분만 전송] --> P
    P[모델<br/>한 줄에 명령 하나] --> G
    G[안전 검사<br/>규칙, 위험도, 확인] --> E[실행<br/>누르기와 입력]
    E --> M[Mac 앱]
    M -->|새 화면| S
    U[Esc 두 번 또는 위젯] -.->|중지| E
```

macOS 앱(Swift)이 화면과 음성을 모아 Mac 안에서 실행되는 작업 엔진(Python)에 전달합니다. 엔진은 모델이 쓴 명령을 한 줄씩 검사한 뒤 앱에 실행을 맡깁니다.

## 기능

- **위젯과 자막.** 말이나 글로 요청하고, 결과를 하단 자막으로 봅니다.
- **앱을 가리지 않는 조작.** 백그라운드 모드에서는 내 마우스 포인터를 움직이지 않고 대상 앱을 조작합니다.
- **모델 선택.** ChatGPT나 Claude 구독, API 키를 쓰는 서비스, 내 컴퓨터에서 실행하는 모델을 쓸 수 있습니다.
- **Mac 안에서 처리하는 음성 인식.** 로컬 음성 모델을 쓰면 목소리가 Mac 밖으로 나가지 않습니다.
- **즉시 명령.** “scroll down”, “next tab”, “open Safari” 같은 간단한 영어 명령은 모델 호출 없이 실행합니다.
- **MCP 서버.** 다른 에이전트가 같은 안전 검사를 거쳐 화면을 보고 작업을 요청할 수 있습니다.

| 위젯 상태 | 사용 방법 |
| --- | --- |
| 입력 대기 | 입력창을 클릭하면 펼쳐집니다. 닫은 위젯은 메뉴 막대에서 다시 표시할 수 있습니다. |
| 듣는 중 | 청보라색 성운의 십자별이 목소리 크기에 반응합니다. 말끝을 감지하면 요청을 보냅니다. |
| 작업 중 | 별도 포인터로 작업 위치를 표시합니다. 위젯을 눌러 작업을 중지할 수 있습니다. |
| 승인 대기 | 확인 창에서 허용하거나 거절합니다. |
| 답변 | 검은 반투명 캡슐이 하단에서 위로 올라갑니다. 최대 세 줄을 표시하고 닫기 한 번으로 대기 중인 문장까지 지웁니다. |

### 지원 언어

- **앱 화면:** 한국어와 영어입니다. Mac이 다른 언어로 설정돼 있으면 영어로 나옵니다.
- **요청:** 고른 모델이 이해하는 언어면 어떤 언어로든 말하거나 적을 수 있습니다.
- **음성 인식:** 자동 감지하거나 영어, 스페인어, 프랑스어, 독일어, 포르투갈어, 아랍어, 힌디어, 중국어, 일본어, 한국어, 러시아어 중에서 고릅니다. 기본 로컬 모델인 Parakeet은 유럽 언어 25개만 알아들으니, 한국어 같은 다른 언어에는 Whisper나 macOS 26 이상의 Apple 음성 인식을 고르세요.
- **작업 중에 하는 말:** “그만”이나 “아니,”처럼 작업 중에 끼어드는 말은 한국어와 영어만 알아듣습니다.

### 조작 모드

| 모드 | 하는 일 | 내 포인터 |
| --- | --- | --- |
| 미리보기 | 계획과 위치만 보여 주고 아무것도 누르지 않습니다. | 그대로 |
| 백그라운드 (권장) | 작업 중인 앱에만 입력합니다. 다른 앱을 계속 쓸 수 있습니다. | 그대로 |
| 직접 조작 | 실제 마우스와 키보드를 씁니다. 설정에서 따로 허용해야 합니다. | 움직임 |
| 안내 | 위치를 가리키고 설명만 합니다. | 그대로 |

Claude 위젯 요청은 백그라운드 모드에서만 동작합니다.

## 모델 선택

| 항목 | ChatGPT | Claude Code |
| --- | --- | --- |
| 연결 | OpenAI 공식 “Sign in with ChatGPT” (기존 Codex 방식도 가능) | 공식 Claude Code의 로그인 세션 |
| 선택 | **설정 → 모델**이나 위젯의 모델 아이콘에서 ChatGPT 선택 | **설정 → 모델**이나 위젯의 모델 아이콘에서 Claude 선택 |
| 음성 | 로컬 인식과 연속 대화 지원 | 로컬 인식과 연속 대화 지원 |
| 확인 | 묻지 않음. 결제·서명·비밀번호는 사용자에게 맡김 | 묻지 않음. 결제·서명·비밀번호는 사용자에게 맡김 |

API 키를 쓰는 OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek와 Ollama, LM Studio 같은 로컬 서버도 Freefall에서 이어받아 지원합니다. 연결 문자열은 [원본의 모델 문서](README-Freefall.md#use-any-model)를 참고하세요. 요금은 각 서비스 기준을 따릅니다.

### Claude 구독으로 쓰기

위젯 요청은 **터미널 없이** 처리합니다. 스타폴이 로그인된 공식 Claude Code를 요청마다 뒤에서 새로 실행하고, 답변을 받으면 끝냅니다. 짧은 대답도 알아듣도록 15분 안에 나눈 최근 대화 몇 개를 함께 보냅니다. 다음 요청을 빨리 시작하도록 새 Claude Code를 미리 켜 두고, 10분 동안 쓰지 않으면 종료합니다. 미리 켜 둔 동안에는 모델에 아무것도 보내지 않습니다. 요청하면 **따로 승인받지 않고** 화면을 보고 앱을 조작합니다. 되도록 뒤에서 버튼을 누르고, 그렇게 할 수 없는 곳에서만 그 앱을 잠시 앞으로 가져와 실제 포인터로 클릭한 뒤 포인터와 쓰던 앱을 되돌려 놓습니다. 스타폴에서 중지하면 실행 중인 Claude Code도 바로 종료됩니다.

Claude Code가 없거나 Pro, Max 또는 Ultra로 로그인돼 있지 않으면 위젯에 이유를 알립니다. 설치하고 로그인한 뒤 다시 요청하세요.

스타폴은 Claude 로그인을 제공하거나 로그인 정보를 읽지 않습니다. 각자 자기 Mac에 설치하고 직접 로그인한, 수정하지 않은 공식 Claude Code를 실행할 뿐입니다. Anthropic은 다른 앱이 Claude 로그인을 대신 제공하거나 사용자를 대신해 구독으로 요청을 보내는 것을 허용하지 않습니다. 이 앱처럼 뒤에서 실행하는 방식이 여기에 해당하는지는 문서에 명확히 나와 있지 않으니, 각자 약관을 확인하고 본인 계정으로만 사용하세요. [공식 안내](https://code.claude.com/docs/en/legal-and-compliance)

구독 사용량과 추가 사용 요금은 각 계정 설정을 따릅니다. 별도 API 키를 쓰는 제공자는 과금 방식이 다릅니다. [Claude 연결 스크립트](app/Resources/Starfall-Claude.command) · [뒤에서 실행](src/freefall/server/claude_code.py) · [MCP 도구](app/Resources/starfall_mcp.py)

### Claude 자체 컴퓨터 조작 (선택)

Claude Code에 내장된 `computer-use`도 같은 구독 로그인으로 쓸 수 있습니다. API 키는 필요 없습니다. macOS 14 이상과 Pro, Max 또는 Ultra 구독이 필요하며, 기본으로 꺼져 있습니다.

1. 스타폴 메뉴에서 Claude Code 터미널을 열고, `/mcp`에서 `computer-use`를 선택해 켭니다. 이 기능은 터미널에서만 동작합니다.
2. 안내에 따라 **터미널 앱**에 앱 제어와 화면 기록 권한을 줍니다. 이 권한은 터미널에서 실행하는 다른 프로그램에도 적용되니, 필요할 때만 켜세요.
3. 그 터미널에 직접 요청합니다. 앱마다, 그리고 동작마다 터미널에서 승인합니다.

위젯 요청은 이 기능을 쓰지 않습니다. 스타폴의 결제·삭제 확인과 중지도 메뉴로 연 터미널의 이 기능에는 적용되지 않으니, 승인 전에 내용을 확인하고 멈출 때는 터미널에서 Esc를 누르세요. [공식 안내](https://code.claude.com/docs/en/computer-use)

## 화면과 개인정보

- 화면, 최종 문장, 작업에 필요한 앱 정보는 선택한 모델 서비스에 전달될 수 있습니다. 화면을 공유하기 전에 민감한 창을 정리하세요.
- 로컬 음성 인식을 쓰면 음성은 Mac에서 처리합니다.
- 비밀번호 입력란의 값은 읽거나 보내지 않습니다. 주요 비밀번호 관리 앱의 창은 보내는 화면에서 가립니다. 브라우저 확장 프로그램의 창은 가리지 못합니다.
- 비공개 모드에서는 선택한 앱 한 개의 화면만 보냅니다.
- Claude 위젯 요청에서는 전체 화면 대신 작업 중인 앱의 창 하나와 그 창의 버튼·링크 이름을 보냅니다. 창을 찾지 못하면 전체 화면을 보냅니다.
- 백그라운드 전체 화면 모드에서는 요청이 들어올 때 캡처를 시작합니다. 다른 앱이 가린 버튼을 찾지 못하면 작업을 중단할 수 있습니다.

## 안전

- **API 키나 로컬 모델을 쓸 때는 되돌리기 어려운 일을 먼저 묻습니다.** 메시지 보내기, 삭제, 결제, 로그인 정보 입력이 해당합니다. 이 확인은 **설정 → 안전**에서 끌 수 있지만, 앱 종료와 창·탭 닫기는 계속 묻습니다.
- **ChatGPT·Claude 구독으로 한 요청은 묻지 않습니다.** 보내기와 삭제도 확인 창 없이 실행하므로, 요청은 분명하게 적어 주세요. 결제, 서명, 비밀번호 입력은 하지 않고 답변에서 직접 하시도록 안내합니다.
- **답하지 않으면 실행하지 않습니다.** 일반 확인은 설정한 승인 대기 시간(1~10초, 기본 3초)이 지나면 거절로 처리합니다.
- **언제든 멈출 수 있습니다.** Esc를 1초 안에 두 번 누르거나 위젯을 누르세요.
- **입력한 글은 기록하지 않습니다.** 기록에는 글자 수와 종류만 남습니다.

보안 문제는 [SECURITY.md](SECURITY.md)를 참고해 주세요.

## 검증 범위

| 실제 Mac에서 확인한 항목 | 결과 |
| --- | --- |
| Claude Code로 계산기 조작 | 7 + 6을 입력하고 등호까지 눌러 13 확인 |
| 위젯에서 Claude로 요청 | 기존 결과 13이 새 식 8 + 9와 결과 17로 변경되고 하단 자막에 완료 표시 |
| 자막과 중지 | 세 줄 제한, 전체 닫기, 정지 후 새 요청 시작 확인 |

**검증이 더 필요한 부분**은 Claude 음성 입력부터 자막까지의 전체 과정, 다른 앱에 가려진 창 조작, 고주사율 모니터에서의 장시간 성능입니다. 터미널 없는 Claude 실행은 Mac에 설치한 앱에서 직접 써 보며 확인했습니다. 앱에 따라 클릭이 되지 않을 수 있으며, 앱별 성공률은 재지 않았습니다. 터미널로 연 Claude Code는 화면 확인과 클릭을 매번 묻습니다.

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

Swift 빌드 결과는 실행 파일입니다. Python까지 넣은 전체 앱과 DMG는 [build_starfall_dmg.sh](scripts/build_starfall_dmg.sh)로 만듭니다. 고정된 버전의 Python과 부품을 내려받아 해시값을 확인하므로 인터넷 연결과 Python 3.11 이상이 필요합니다. 이미 설치한 앱의 Python을 다시 쓰는 [번들 구성](app/scripts/stage-starfall.sh)에는 `uv`가 필요합니다. 둘 다 `Starfall Local Development`라는 이름의 코드 서명 인증서로 [서명](app/scripts/sign-starfall.sh)합니다. 인증서와 개인 키는 저장소에 포함되지 않으니 직접 만들어야 합니다. 업데이트 전 [압축 백업](app/scripts/backup-starfall.sh)을 권장합니다.

| 코드 | 역할 |
| --- | --- |
| [VoiceWidget.swift](app/Sources/FreefallApp/VoiceWidget.swift) | 입력창, 성운 애니메이션, 자막 |
| [AppState.swift](app/Sources/FreefallApp/AppState.swift) | 음성·텍스트 전달, 중지, 모델 선택 |
| [ClientSession.swift](app/Sources/FreefallClient/ClientSession.swift) | 화면 캡처와 Mac 동작 |
| [session.py](src/freefall/server/session.py) | 작업 상태, 요청 수명, 응답 전달 |

명령 문법, MCP 연결, 터미널 명령은 Freefall과 같습니다. [명령 문법](README-Freefall.md#command-grammar) · [MCP](README-Freefall.md#use-it-from-other-agents-mcp) · [터미널 명령](README-Freefall.md#command-line)

## 출처와 라이선스

Starfall은 [Freefall 0.3.1](https://github.com/walidboulanouar/freefall/tree/v0.3.1)을 바탕으로 한 독립 프로젝트이며, Freefall의 공식 버전이 아닙니다. 원본의 저작권과 [MIT 라이선스](LICENSE)를 유지합니다. 설정 호환성을 위해 일부 모듈과 빌드 대상에 원래 이름이 남아 있습니다. 원본 설명은 [README-Freefall.md](README-Freefall.md)에, 원본 홈페이지는 [docs](docs/README.md)에 보관합니다.

Starfall은 OpenAI, Anthropic, Google과 관련이 없는 개인 프로젝트이며, 이 회사들의 보증이나 후원을 받지 않습니다. ChatGPT, Claude, Gemini 등의 이름은 각 회사의 상표이고, 어떤 서비스에 연결되는지 알리는 데만 씁니다.
