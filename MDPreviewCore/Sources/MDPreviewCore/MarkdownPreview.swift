import Foundation

/// Builds the self-contained HTML page shown by the Quick Look extension.
public enum MarkdownPreview {
    /// Upper bound on bytes read from disk; larger files are previewed up to this size.
    public static let maxBytes = 1 << 20 // 1 MiB

    /// Never throws: unreadable, empty, oversized or non-UTF-8 files still produce a readable page.
    public static func html(forFileAt url: URL) -> String {
        guard let file = try? read(url, limit: maxBytes) else {
            return page(notices: ["파일을 읽을 수 없습니다."])
        }
        return html(for: file.data, truncated: file.truncated)
    }

    public static func html(for data: Data, truncated: Bool = false) -> String {
        let (text, isValidUTF8) = decode(data, truncated: truncated)
        var notices: [String] = []
        if truncated {
            notices.append("파일이 커서 앞부분 \(maxBytes / 1_048_576)MB만 표시합니다.")
        }
        if !isValidUTF8 {
            notices.append("UTF-8로 읽을 수 없는 바이트가 있어 일부 문자가 �로 표시됩니다.")
        }
        if text.allSatisfy(\.isWhitespace) {
            // Only an untruncated file is known to be empty; a blank prefix says nothing about the rest.
            notices.append(truncated ? "앞부분에는 표시할 내용이 없습니다." : "빈 문서입니다.")
            return page(notices: notices)
        }
        return page(notices: notices, body: MarkdownRenderer.renderHTML(text))
    }

    /// Reads at most `limit + 1` bytes so the caller can tell whether the file was cut.
    /// Symlinks are followed; the file type is checked on the opened descriptor itself.
    static func read(_ url: URL, limit: Int) throws -> (data: Data, truncated: Bool) {
        // O_NONBLOCK: opening a FIFO must not wait for a writer. O_CLOEXEC: never leak the descriptor.
        let fd = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard fd >= 0 else { throw posixError() }
        defer { close(fd) }

        // Only regular files: a FIFO, device or directory named *.md must not block or stream forever.
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadUnknown) }

        var data = Data(count: limit + 1)
        var count = 0
        try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            while count < buffer.count {
                let n = Darwin.read(fd, base + count, buffer.count - count)
                if n > 0 {
                    count += n
                } else if n == 0 {
                    break // end of file
                } else if errno != EINTR {
                    throw posixError()
                }
            }
        }
        data.count = count
        return count > limit ? (data.prefix(limit), true) : (data, false)
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Strips a UTF-8 BOM, drops a final character cut in half by the byte cap and falls back to lossy decoding.
    static func decode(_ data: Data, truncated: Bool) -> (text: String, isValidUTF8: Bool) {
        var bytes = data[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        if truncated {
            // Keep every byte the cap allowed; only an incomplete last sequence is not the file's fault.
            bytes = bytes.dropLast(incompleteTrailingSequenceLength(bytes))
        }
        if let text = String(data: Data(bytes), encoding: .utf8) { return (text, true) }
        return (String(decoding: bytes, as: UTF8.self), false)
    }

    /// Byte count of a valid but unfinished UTF-8 sequence at the very end of `bytes`, else 0.
    /// Complete characters and bytes that are invalid anyway are kept so they are shown or reported.
    static func incompleteTrailingSequenceLength(_ bytes: Data) -> Int {
        // Walk back over at most three continuation bytes (10xxxxxx) to the candidate lead byte.
        var start = bytes.endIndex
        while start > bytes.startIndex, bytes.endIndex - start < 3, bytes[start - 1] & 0xC0 == 0x80 {
            start -= 1
        }
        guard start > bytes.startIndex else { return 0 }
        let continuationCount = bytes.endIndex - start
        // Sequence length and allowed second byte per lead byte (RFC 3629 / Unicode Table 3-7).
        let length: Int
        var secondByte: ClosedRange<UInt8> = 0x80...0xBF
        switch bytes[start - 1] {
        case 0xC2...0xDF: length = 2
        case 0xE0: length = 3; secondByte = 0xA0...0xBF
        case 0xE1...0xEC, 0xEE...0xEF: length = 3
        case 0xED: length = 3; secondByte = 0x80...0x9F
        case 0xF0: length = 4; secondByte = 0x90...0xBF
        case 0xF1...0xF3: length = 4
        case 0xF4: length = 4; secondByte = 0x80...0x8F
        default: return 0 // ASCII, stray continuation or a byte that never starts a sequence
        }
        guard continuationCount + 1 < length else { return 0 } // already complete
        if continuationCount > 0, !secondByte.contains(bytes[start]) { return 0 } // invalid, not cut
        return continuationCount + 1
    }

    /// `notices` must be trusted static text; `body` must already be sanitized HTML.
    static func page(notices: [String], body: String = "") -> String {
        let noticeHTML = notices.map { "<p class=\"notice\">\($0)</p>\n" }.joined()
        return """
        <!DOCTYPE html>
        <html lang="ko">
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
        <meta name="referrer" content="no-referrer">
        <meta name="color-scheme" content="light dark">
        <style>\(styleSheet)</style>
        </head>
        <body><main>
        \(noticeHTML)\(body)</main></body>
        </html>

        """
    }

    /// No scripts, images, fonts, frames or network loads; only the inline style sheet below.
    static let contentSecurityPolicy = "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"

    static let styleSheet = """
    :root { color-scheme: light dark; --fg: #1f2328; --muted: #59636e; --bg: #ffffff; --line: #d1d9e0;
      --code-bg: #f6f8fa; --link: #0969da; --notice-bg: #fff8c5; }
    @media (prefers-color-scheme: dark) {
      :root { --fg: #e6edf3; --muted: #9198a1; --bg: #0d1117; --line: #3d444d;
        --code-bg: #161b22; --link: #4493f8; --notice-bg: #3b2e0a; }
    }
    body { margin: 0; background: var(--bg); color: var(--fg);
      font: 15px/1.7 -apple-system, BlinkMacSystemFont, "Apple SD Gothic Neo", "Helvetica Neue", sans-serif;
      word-break: keep-all; overflow-wrap: anywhere; -webkit-text-size-adjust: 100%; }
    main { max-width: 860px; margin: 0 auto; padding: 28px 32px 48px; }
    main > :first-child { margin-top: 0; }
    h1, h2, h3, h4, h5, h6 { margin: 1.6em 0 .6em; line-height: 1.3; font-weight: 650; }
    h1 { font-size: 1.85em; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; }
    h4 { font-size: 1.05em; } h5, h6 { font-size: .95em; } h6 { color: var(--muted); }
    h1, h2 { padding-bottom: .3em; border-bottom: 1px solid var(--line); }
    p, ul, ol, blockquote, pre, table, .notice { margin: 0 0 1em; }
    ul, ol { padding-left: 1.8em; }
    li + li, li > ul, li > ol { margin-top: .25em; }
    li > ul, li > ol { margin-bottom: 0; }
    li:has(> input[type="checkbox"]) { list-style: none; }
    li > input[type="checkbox"] { margin: 0 .45em 0 -1.35em; }
    blockquote { padding: 0 1em; color: var(--muted); border-left: 4px solid var(--line); margin-left: 0; }
    code, pre { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: .875em; }
    code { padding: .15em .35em; border-radius: 5px; background: var(--code-bg); }
    pre { padding: 12px 14px; border-radius: 8px; background: var(--code-bg); line-height: 1.5;
      white-space: pre-wrap; word-break: normal; overflow-wrap: anywhere; overflow-x: auto; }
    pre code { padding: 0; background: none; font-size: 1em; }
    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    hr { margin: 1.6em 0; border: 0; border-top: 1px solid var(--line); }
    table { display: block; max-width: 100%; overflow-x: auto; border-collapse: collapse; }
    th, td { padding: 6px 12px; border: 1px solid var(--line); }
    th { background: var(--code-bg); }
    .footnotes { margin-top: 2em; font-size: .9em; color: var(--muted); border-top: 1px solid var(--line); }
    .notice { padding: 10px 14px; border-radius: 8px; background: var(--notice-bg); }
    """
}
