import XCTest
@testable import MDPreviewCore

final class MarkdownPreviewTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func file(_ data: Data, name: String = "문서.md") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testPageIsLockedDown() {
        let page = MarkdownPreview.html(for: Data("# 안녕\n\n<script>x</script> ![a](https://e.com/a.png)".utf8))
        XCTAssertTrue(page.contains("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'"))
        XCTAssertTrue(page.contains("<h1>안녕</h1>"))
        XCTAssertTrue(page.contains("prefers-color-scheme: dark"))
        for forbidden in ["<script", "<img", "src=", "<link", "@import", "url("] {
            XCTAssertFalse(page.contains(forbidden), forbidden)
        }
    }

    func testUTF8BOMIsStripped() throws {
        let page = MarkdownPreview.html(forFileAt: try file(Data([0xEF, 0xBB, 0xBF]) + Data("# 제목".utf8)))
        XCTAssertTrue(page.contains("<h1>제목</h1>"), page)
        XCTAssertFalse(page.contains("\u{FEFF}"))
        XCTAssertFalse(page.contains("class=\"notice\""))
    }

    func testEmptyAndBlankFiles() throws {
        for content in ["", " \n\t\n", "\u{FEFF}"] {
            let page = MarkdownPreview.html(forFileAt: try file(Data(content.utf8)))
            XCTAssertTrue(page.contains("빈 문서입니다."), content)
        }
    }

    func testNonUTF8IsDecodedLossilyWithNotice() throws {
        // "# 가" encoded as EUC-KR.
        let page = MarkdownPreview.html(forFileAt: try file(Data([0x23, 0x20, 0xB0, 0xA1])))
        XCTAssertTrue(page.contains("UTF-8로 읽을 수 없는"))
        XCTAssertTrue(page.contains("<h1>\u{FFFD}\u{FFFD}</h1>"), page)
    }

    func testUnreadableInputs() throws {
        let missing = MarkdownPreview.html(forFileAt: directory.appendingPathComponent("없음.md"))
        XCTAssertTrue(missing.contains("파일을 읽을 수 없습니다."))
        XCTAssertTrue(MarkdownPreview.html(forFileAt: directory).contains("파일을 읽을 수 없습니다."))

        let broken = directory.appendingPathComponent("깨진 링크.md")
        try FileManager.default.createSymbolicLink(at: broken, withDestinationURL: directory.appendingPathComponent("없음.md"))
        XCTAssertThrowsError(try MarkdownPreview.read(broken, limit: 10))
        XCTAssertTrue(MarkdownPreview.html(forFileAt: broken).contains("파일을 읽을 수 없습니다."))
    }

    func testSymlinkToRegularFileIsFollowed() throws {
        let sample = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Samples/sample-ko.md")
        let link = directory.appendingPathComponent("링크.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sample)

        let read = try MarkdownPreview.read(link, limit: MarkdownPreview.maxBytes)
        XCTAssertEqual(read.data, try Data(contentsOf: sample))
        XCTAssertFalse(read.truncated)
        let page = MarkdownPreview.html(forFileAt: link)
        XCTAssertEqual(page, MarkdownPreview.html(forFileAt: sample))
        XCTAssertTrue(page.contains("<h1>"))
        XCTAssertFalse(page.contains("파일을 읽을 수 없습니다."))
    }

    func testNonRegularInputsAreRejectedWithoutBlocking() throws {
        let fifo = directory.appendingPathComponent("파이프.md")
        XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
        let directoryLink = directory.appendingPathComponent("폴더 링크.md")
        try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: directory)

        // A FIFO with no writer would block a blocking open or read forever.
        for url: URL in [fifo, directory, directoryLink] {
            XCTAssertThrowsError(try MarkdownPreview.read(url, limit: 10), url.lastPathComponent)
            XCTAssertTrue(MarkdownPreview.html(forFileAt: url).contains("파일을 읽을 수 없습니다."), url.lastPathComponent)
        }
    }

    func testReadIsBounded() throws {
        let url = try file(Data(repeating: 0x41, count: 100))
        let bounded = try MarkdownPreview.read(url, limit: 10)
        XCTAssertEqual(bounded.data.count, 10)
        XCTAssertTrue(bounded.truncated)
        XCTAssertFalse(try MarkdownPreview.read(url, limit: 100).truncated)
    }

    func testLargeFileKeepsTheWholePrefixUpToTheCap() throws {
        // 35-byte lines: the 1 MiB cap lands right after "- 한국어" of the next line, mid-line.
        let line = "- 한국어 목록 항목입니다\n"
        let text = String(repeating: line, count: MarkdownPreview.maxBytes / line.utf8.count + 50)
        let url = try file(Data(text.utf8))
        let decoded = MarkdownPreview.decode(try MarkdownPreview.read(url, limit: MarkdownPreview.maxBytes).data, truncated: true)
        XCTAssertEqual(decoded.text.utf8.count, MarkdownPreview.maxBytes)
        XCTAssertTrue(decoded.text.hasSuffix("항목입니다\n- 한국어"))
        XCTAssertTrue(decoded.isValidUTF8)

        let page = MarkdownPreview.html(forFileAt: url)
        XCTAssertTrue(page.contains("앞부분 1MB만 표시합니다."))
        XCTAssertTrue(page.contains("<li>한국어</li>\n</ul>"))
        XCTAssertFalse(page.contains("\u{FFFD}"))
        XCTAssertFalse(page.contains("UTF-8로 읽을 수 없는"))
    }

    func testEarlyNewlineDoesNotHideALargeTruncatedParagraph() throws {
        // A heading, then one paragraph of "가" (3 bytes each) that runs past the cap.
        let heading = "# 제목\n"
        let room = MarkdownPreview.maxBytes - heading.utf8.count
        XCTAssertEqual(room % 3, 1, "the cap must cut a character in half for this case")
        let url = try file(Data((heading + String(repeating: "가", count: room / 3 + 100)).utf8))

        let decoded = MarkdownPreview.decode(try MarkdownPreview.read(url, limit: MarkdownPreview.maxBytes).data, truncated: true)
        XCTAssertEqual(decoded.text, heading + String(repeating: "가", count: room / 3))
        XCTAssertEqual(decoded.text.utf8.count, MarkdownPreview.maxBytes - 1)
        XCTAssertTrue(decoded.isValidUTF8)

        let page = MarkdownPreview.html(forFileAt: url)
        XCTAssertTrue(page.contains("<h1>제목</h1>\n<p>" + String(repeating: "가", count: room / 3) + "</p>"))
        XCTAssertTrue(page.contains("앞부분 1MB만 표시합니다."))
        XCTAssertFalse(page.contains("UTF-8로 읽을 수 없는"))
    }

    func testTruncationKeepsASCIIAndCompleteCharactersAtTheCap() {
        let cases: [(Data, String)] = [
            (Data("abcdef".utf8).prefix(4), "abcd"),          // ASCII right at the cap
            (Data("가나".utf8), "가나"),                        // complete 3-byte character at the cap
            (Data("aé".utf8), "aé"),                          // complete 2-byte character at the cap
            (Data("a😀".utf8), "a😀"),                        // complete 4-byte character at the cap
            (Data("첫 줄\n둘째 줄 끝".utf8), "첫 줄\n둘째 줄 끝"), // no cut back to the last newline
        ]
        for (data, expected) in cases {
            let decoded = MarkdownPreview.decode(data, truncated: true)
            XCTAssertEqual(decoded.text, expected)
            XCTAssertTrue(decoded.isValidUTF8, expected)
        }
    }

    func testTruncationDropsOnlyAnIncompleteFinalCharacter() {
        let cases: [(Data, String)] = [
            (Data("가나다".utf8).prefix(7), "가나"),  // 1 of 3 bytes of "다"
            (Data("가나다".utf8).prefix(8), "가나"),  // 2 of 3 bytes of "다"
            (Data("aé".utf8).prefix(2), "a"),        // 1 of 2 bytes of "é"
            (Data("a😀".utf8).prefix(2), "a"),       // 1 of 4 bytes of "😀"
            (Data("a😀".utf8).prefix(3), "a"),       // 2 of 4 bytes
            (Data("a😀".utf8).prefix(4), "a"),       // 3 of 4 bytes
            (Data("한\n😀".utf8).prefix(6), "한\n"), // only the cut character goes, not the line
        ]
        for (data, expected) in cases {
            let decoded = MarkdownPreview.decode(data, truncated: true)
            XCTAssertEqual(decoded.text, expected)
            XCTAssertTrue(decoded.isValidUTF8, expected)
        }
    }

    func testTruncationStillReportsInvalidBytes() {
        let invalidEndings: [Data] = [
            Data([0x61, 0xFF]),       // never a UTF-8 byte
            Data([0x61, 0x80]),       // stray continuation byte
            Data([0x61, 0xE0, 0x80]), // E0 cannot be followed by 80, so this was not cut by the cap
            Data([0x61, 0xC0]),       // C0 never starts a sequence
        ]
        for data in invalidEndings {
            let decoded = MarkdownPreview.decode(data, truncated: true)
            XCTAssertFalse(decoded.isValidUTF8, "\(Array(data))")
            XCTAssertTrue(decoded.text.hasPrefix("a"), "\(Array(data))")
            XCTAssertTrue(decoded.text.contains("\u{FFFD}"), "\(Array(data))")
        }

        // An invalid byte earlier is still reported while a cut final character is dropped.
        let mixed = MarkdownPreview.decode(Data([0xFF, 0x61, 0xEA]), truncated: true)
        XCTAssertEqual(mixed.text, "\u{FFFD}a")
        XCTAssertFalse(mixed.isValidUTF8)
        XCTAssertTrue(MarkdownPreview.html(for: Data([0x61, 0xFF]), truncated: true).contains("UTF-8로 읽을 수 없는"))
    }

    func testBlankTruncatedPrefixIsNotCalledAnEmptyDocument() {
        for data in [Data(), Data([0xEF, 0xBB, 0xBF]), Data([0xEA, 0xB0]), Data(" \n\t".utf8)] {
            let decoded = MarkdownPreview.decode(data, truncated: true)
            XCTAssertTrue(decoded.text.allSatisfy(\.isWhitespace), "\(Array(data))")
            XCTAssertTrue(decoded.isValidUTF8, "\(Array(data))")
            let page = MarkdownPreview.html(for: data, truncated: true)
            XCTAssertTrue(page.contains("앞부분 1MB만 표시합니다."), "\(Array(data))")
            XCTAssertTrue(page.contains("앞부분에는 표시할 내용이 없습니다."), "\(Array(data))")
            XCTAssertFalse(page.contains("빈 문서입니다."), "\(Array(data))")
            XCTAssertFalse(page.contains("UTF-8로 읽을 수 없는"), "\(Array(data))")
        }
    }

    func testOneMebibyteOfSpacesBeforeTextIsNotAnEmptyDocument() throws {
        let spaces = Data(repeating: 0x20, count: MarkdownPreview.maxBytes)
        let page = MarkdownPreview.html(forFileAt: try file(spaces + Data("# 제목\n본문".utf8)))
        XCTAssertTrue(page.contains("앞부분 1MB만 표시합니다."), page)
        XCTAssertTrue(page.contains("앞부분에는 표시할 내용이 없습니다."), page)
        XCTAssertFalse(page.contains("빈 문서입니다."))

        // Exactly the cap of spaces and nothing after it is a genuinely blank, untruncated file.
        let blank = MarkdownPreview.html(forFileAt: try file(spaces, name: "공백.md"))
        XCTAssertTrue(blank.contains("빈 문서입니다."))
        XCTAssertFalse(blank.contains("앞부분"))
    }

    func testBundledKoreanSampleRendersEveryFeature() throws {
        let sample = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Samples/sample-ko.md")
        let page = MarkdownPreview.html(forFileAt: sample)
        for expected in ["<h1>", "<h2>", "<em>", "<strong>", "<ul>\n<li>", "<ol>", "<blockquote>", "<pre><code class=\"language-swift\">", "<table>", "🖼"] {
            XCTAssertTrue(page.contains(expected), expected)
        }
        XCTAssertFalse(page.contains("class=\"notice\""))
        XCTAssertFalse(page.contains("<script"))
        XCTAssertFalse(page.contains("<img"))
    }
}
