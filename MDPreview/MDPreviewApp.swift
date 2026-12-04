import SwiftUI

@main
struct MDPreviewApp: App {
    var body: some Scene {
        Window("MDPreview", id: "main") {
            GuideView()
        }
        .windowResizability(.contentSize)
    }
}

/// The host app only explains how to turn on the embedded Quick Look extension.
struct GuideView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("MDPreview").font(.largeTitle.bold())
                Text("Finder에서 Markdown 파일(.md, .markdown)을 선택하고 스페이스 바를 누르면 렌더링된 미리보기가 표시됩니다.")
            }

            GroupBox("확장 프로그램 활성화") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. 이 앱을 응용 프로그램 폴더로 옮긴 뒤 한 번 실행합니다.")
                    Text("2. 시스템 설정 › 일반 › 로그인 항목 및 확장 프로그램 › Quick Look에서 **MDPreview**를 켭니다.")
                    Text("macOS 13–14에서는 시스템 설정 › 개인정보 보호 및 보안 › 확장 프로그램 › Quick Look에 있습니다.")
                        .foregroundColor(.secondary)
                        .padding(.leading, 16)
                    Text("3. 미리보기가 바뀌지 않으면 터미널에서 `qlmanage -r`을 실행하고 Finder 창을 다시 엽니다.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            Text("미리보기는 이 Mac 안에서만 만들어집니다. 네트워크, JavaScript, 원격 이미지는 사용하지 않습니다.")
                .font(.callout)
                .foregroundColor(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(28)
        .frame(width: 540)
    }
}
