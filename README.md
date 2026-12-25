# Starfall

한국어와 영어를 지원하는 macOS용 음성·텍스트 작업 도우미입니다. Freefall 0.3.1을 기반으로 독립적으로 개발하는 로컬 프로젝트입니다.

## 설치 및 실행

- 설치 위치는 `/Applications/Starfall/Starfall.app`입니다. 이전 Freefall이 사용한 경로와 구분합니다.
- 번들 식별자는 `local.starfall.desktop`입니다. 앱의 설정 → 일반에서 로그인 시 자동 실행을 관리합니다.
- 설정 → 일반 → 화면 언어에서 한국어, English 또는 시스템 언어 따르기를 고릅니다. 음성 인식 언어는 설정 → 음성에서 따로 지정합니다.
- 화면 기록은 macOS의 개인정보 보호 및 보안에서 별 아이콘이 있는 Starfall 항목을 확인합니다. 권한 부여는 사용자가 직접 결정합니다.

## 로컬 빌드와 백업

`app`에서 `swift build -c release --product FreefallApp`으로 실행 파일을 만듭니다. 기존 설치본을 보존할 때는 프로젝트 루트에서 `app/scripts/backup-starfall.sh <보관할폴더>`를 실행합니다. 압축 파일은 복원한 실행 파일과 서명을 검증한 뒤 저장됩니다.

`app/scripts/stage-starfall.sh`에 기존 앱의 절대 경로, 비어 있는 새 앱 경로, 새 실행 파일의 절대 경로를 순서대로 전달합니다. 이 Mac의 전용 로컬 키로 서명합니다. 키는 저장소에 포함하지 않습니다. 업데이트 전 기존 설치본과 지정 요구 사항이 같은지 반드시 확인합니다. 기존 Freefall 배포용 번들 스크립트는 이 설치 과정에 사용하지 않습니다.

## 호환성과 출처

기존 작업 기록과 모델 연결을 보존하려고 일부 내부 모듈, 데이터 폴더와 키체인 서비스에는 Freefall 이름을 유지했습니다. 원본 프로젝트의 기록과 라이선스는 [원본 안내](README-Freefall.md) 및 [LICENSE](LICENSE)에 보관합니다. 원본 Git 저장소는 upstream으로 연결해 두었습니다.
