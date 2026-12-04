import Cocoa
import MDPreviewCore
import Quartz
import UniformTypeIdentifiers

/// Data-based Quick Look preview: returns a self-contained HTML page for the selected Markdown file.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let fileURL = request.fileURL
        return QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 800, height: 800)) { reply in
            reply.stringEncoding = .utf8
            return Data(MarkdownPreview.html(forFileAt: fileURL).utf8)
        }
    }
}
