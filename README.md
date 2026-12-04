# MDPreview

MDPreview는 Finder에서 Markdown 문서를 읽을 수 있는 macOS Quick Look 확장입니다. `.md` 또는 `.markdown` 파일을 선택하고 **스페이스바**를 누르면 제목, 목록, 표, 코드 블록에 서식이 적용됩니다.

![Finder의 다크 모드에서 한국어 Markdown 문서의 중첩 목록, 체크박스, 인용문과 Swift 코드가 표시된 화면](docs/finder-preview.png)

위 화면에 사용한 [한국어 샘플 문서](Samples/sample-ko.md)를 열어 원문과 비교할 수 있습니다.

## 표시되는 내용

- CommonMark 문법과 GitHub 스타일의 표, 체크리스트, 취소선, 자동 링크, 각주를 지원합니다. 문서는 시스템의 라이트·다크 모드를 따릅니다.
- 미리보기는 로컬에서 생성됩니다. 이미지는 대체 텍스트로 표시합니다. HTML 블록은 코드로 표시하며 HTML 주석과 인라인 태그는 생략합니다.
- 웹 주소, 메일 주소, 문서 안 앵커를 링크로 유지합니다.
- 파일은 UTF-8로 읽으며 BOM을 지원합니다. 읽을 수 없는 바이트는 `�`로 표시합니다. 1 MiB가 넘는 문서는 앞부분만 표시하고 상단에 안내합니다.

## 빌드와 설치

앱의 실행 대상은 macOS 13 이상입니다. 빌드에는 Xcode 16 이상이 필요합니다. 처음 빌드할 때 Swift Package Manager가 swift-cmark 0.9.0을 내려받습니다. 로컬 빌드에는 ad-hoc 서명을 사용합니다.

저장소를 복제한 뒤 프로젝트 폴더로 이동합니다.

```sh
git clone https://github.com/s1ckdark/mdPreview.git
cd mdPreview
```

Xcode에서 `MDPreview.xcodeproj`를 열고 **MDPreview** 스킴으로 빌드(⌘B)할 수 있습니다. 터미널에서 Release 버전을 빌드해 설치하려면 다음 명령을 실행합니다.

```sh
xcodebuild -project MDPreview.xcodeproj -scheme MDPreview -configuration Release \
  -derivedDataPath build build
mkdir -p ~/Applications
ditto build/Build/Products/Release/MDPreview.app ~/Applications/MDPreview.app
open ~/Applications/MDPreview.app
```

설치 후 `open -R Samples/sample-ko.md`를 실행하면 Finder에서 샘플 파일이 선택됩니다. **스페이스바**를 눌러 미리보기를 확인합니다.

Finder에서 원문이 계속 보이면 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램 → Quick Look(훑어보기)** 에서 MDPreview를 켭니다. macOS 13–14에서는 **개인정보 보호 및 보안 → 확장 프로그램**에서 찾을 수 있습니다. 등록된 확장의 경로는 다음 명령으로 확인합니다.

```sh
pluginkit -m -v -i dev.mdpreview.MDPreview.QuickLook
```

## 테스트

Xcode에서 **MDPreview** 스킴으로 테스트(⌘U)하거나 렌더러 패키지의 테스트를 직접 실행합니다.

```sh
swift test --package-path MDPreviewCore
```
