import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Converts Markdown (CommonMark + GitHub tables, strikethrough, autolinks, task lists, footnotes)
/// into an HTML fragment with cmark-gfm.
///
/// Safety model:
/// - cmark runs in its default safe mode (never `CMARK_OPT_UNSAFE`), so raw HTML is never emitted:
///   inline HTML tags are omitted (cmark writes `<!-- raw HTML omitted -->` in their place) and
///   `javascript:`/`vbscript:`/`file:`/`data:` destinations are blanked by cmark itself.
/// - A small AST pass then removes every `<img>` (alt text is shown instead), keeps only
///   http(s)/mailto/in-page link destinations, and shows raw HTML blocks as escaped source.
/// All escaping is done by cmark's HTML renderer; this file never builds markup from document text.
public enum MarkdownRenderer {
    private typealias Node = UnsafeMutablePointer<cmark_node>

    private static let options = CMARK_OPT_DEFAULT | CMARK_OPT_FOOTNOTES
    private static let extensionNames = ["table", "strikethrough", "autolink", "tasklist"]
    private static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    public static func renderHTML(_ markdown: String) -> String {
        cmark_gfm_core_extensions_ensure_registered()
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in extensionNames {
            if let syntaxExtension = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, syntaxExtension)
            }
        }

        var source = markdown
        source.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) { chars in
                if let base = chars.baseAddress { cmark_parser_feed(parser, base, chars.count) }
            }
        }
        guard let document = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(document) }

        sanitize(document)

        guard let html = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser)) else {
            return ""
        }
        defer { free(html) }
        return String(cString: html)
    }

    /// Only web, mail and same-document destinations stay clickable. Relative paths and other
    /// schemes (file:, javascript:, custom app URL schemes, …) could open local files or apps.
    static func isAllowedDestination(_ destination: String) -> Bool {
        if destination.hasPrefix("#") { return true }
        guard let colon = destination.firstIndex(of: ":") else { return false }
        return allowedSchemes.contains(destination[..<colon].lowercased())
    }

    private static func sanitize(_ document: Node) {
        // cmark forbids editing the tree while iterating, so collect the nodes first.
        var images: [Node] = [], blockedLinks: [Node] = [], htmlBlocks: [Node] = []
        guard let iterator = cmark_iter_new(document) else { return }
        while true {
            let event = cmark_iter_next(iterator)
            if event == CMARK_EVENT_DONE { break }
            guard event == CMARK_EVENT_ENTER, let node = cmark_iter_get_node(iterator) else { continue }
            switch cmark_node_get_type(node) {
            case CMARK_NODE_IMAGE:
                images.append(node)
            case CMARK_NODE_LINK where !isAllowedDestination(string(cmark_node_get_url(node))):
                blockedLinks.append(node)
            case CMARK_NODE_HTML_BLOCK:
                htmlBlocks.append(node)
            default:
                break
            }
        }
        cmark_iter_free(iterator)

        for image in images {
            // Nothing is loaded: the image becomes emphasized alt text, e.g. "🖼 서울 야경".
            guard let label = cmark_node_new(CMARK_NODE_EMPH), let marker = cmark_node_new(CMARK_NODE_TEXT) else {
                continue
            }
            cmark_node_set_literal(marker, cmark_node_first_child(image) == nil ? "🖼 이미지" : "🖼 ")
            cmark_node_append_child(label, marker)
            moveChildren(of: image) { cmark_node_append_child(label, $0) }
            let replaced = cmark_node_replace(image, label) == 1
            cmark_node_free(image) // removed even if the replacement failed
            if !replaced { cmark_node_free(label) }
        }

        for link in blockedLinks {
            // Keep the link text, drop the destination.
            moveChildren(of: link) { cmark_node_insert_before(link, $0) }
            cmark_node_free(link)
        }

        for block in htmlBlocks {
            let literal = string(cmark_node_get_literal(block))
            // Comments are invisible in any renderer; other raw HTML is shown as escaped source, not interpreted.
            if literal.drop(while: \.isWhitespace).hasPrefix("<!--") {
                cmark_node_free(block)
            } else if let code = cmark_node_new(CMARK_NODE_CODE_BLOCK) {
                cmark_node_set_literal(code, literal)
                cmark_node_set_fence_info(code, "html")
                // On failure the block stays and safe mode renders it as an HTML comment.
                if cmark_node_replace(block, code) == 1 { cmark_node_free(block) } else { cmark_node_free(code) }
            }
        }
    }

    /// Moves every child out of `node`; a child cmark refuses to move is dropped so the loop always ends.
    private static func moveChildren(of node: Node, using move: (Node) -> Int32) {
        while let child = cmark_node_first_child(node) {
            if move(child) == 0 { cmark_node_free(child) }
        }
    }

    private static func string(_ pointer: UnsafePointer<CChar>?) -> String {
        pointer.map { String(cString: $0) } ?? ""
    }
}
