import XCTest
@testable import MDPreviewCore

final class MarkdownRendererTests: XCTestCase {
    private func render(_ markdown: String) -> String { MarkdownRenderer.renderHTML(markdown) }

    // MARK: Semantics

    func testKoreanBlocksAndInlines() {
        let html = render("# 제목\n\n## 소제목\n\n한글 *기울임*과 **굵게**, `코드`, ~~취소~~.\n둘째 줄")
        XCTAssertTrue(html.contains("<h1>제목</h1>"))
        XCTAssertTrue(html.contains("<h2>소제목</h2>"))
        XCTAssertTrue(html.contains("<p>한글 <em>기울임</em>과 <strong>굵게</strong>, <code>코드</code>, <del>취소</del>.\n둘째 줄</p>"))
    }

    func testNestedLists() {
        let html = render("- 과일\n  - 사과\n    1. 부사\n    2. 홍옥\n- 채소")
        XCTAssertTrue(html.contains("<ul>\n<li>과일\n<ul>\n<li>사과\n<ol>\n<li>부사</li>\n<li>홍옥</li>\n</ol>\n</li>\n</ul>\n</li>\n<li>채소</li>\n</ul>"), html)
    }

    func testFencedCodeIsEscapedAndQuotesNest() {
        let html = render("```swift\nlet tag = \"<b>&\"\n```\n\n> 인용\n>> 중첩 인용")
        XCTAssertTrue(html.contains("<pre><code class=\"language-swift\">let tag = &quot;&lt;b&gt;&amp;&quot;\n</code></pre>"), html)
        XCTAssertTrue(html.contains("<blockquote>\n<p>인용</p>\n<blockquote>\n<p>중첩 인용</p>\n</blockquote>\n</blockquote>"), html)
    }

    func testTablesAndTaskLists() {
        let html = render("| 이름 | 값 |\n|:--|--:|\n| 가 | 1 |\n\n- [x] 완료\n- [ ] 할 일")
        XCTAssertTrue(html.contains("<th align=\"left\">이름</th>"), html)
        XCTAssertTrue(html.contains("<td align=\"right\">1</td>"), html)
        XCTAssertTrue(html.contains("<input type=\"checkbox\" checked=\"\" disabled=\"\" /> 완료"), html)
    }

    func testFootnotesLinkBothWays() {
        let html = render("본문[^1]\n\n[^1]: 각주 내용")
        XCTAssertTrue(html.contains("<sup class=\"footnote-ref\"><a href=\"#fn-1\" id=\"fnref-1\" data-footnote-ref>1</a></sup>"), html)
        XCTAssertTrue(html.contains("<section class=\"footnotes\" data-footnotes>\n<ol>\n<li id=\"fn-1\">"), html)
        XCTAssertTrue(html.contains("<p>각주 내용 <a href=\"#fnref-1\" class=\"footnote-backref\""), html)
    }

    // MARK: Safety

    func testRawHTMLIsNeverEmitted() {
        let html = render("""
        <script>alert(1)</script>

        <!-- 숨은 주석 -->

        문단 <img src=x onerror=alert(1)> <iframe src="https://example.com"></iframe> 끝
        """)
        XCTAssertFalse(html.contains("<script"))
        XCTAssertFalse(html.contains("<img"))
        XCTAssertFalse(html.contains("<iframe"))
        XCTAssertFalse(html.contains("onerror"))
        XCTAssertFalse(html.contains("숨은 주석"))
        XCTAssertTrue(html.contains("<pre><code class=\"language-html\">&lt;script&gt;alert(1)&lt;/script&gt;"), html)
        XCTAssertTrue(html.contains("문단"))
    }

    func testImagesBecomeAltTextWithoutLoading() {
        let html = render("![서울 *야경*](https://example.com/a.png \"제목\") ![](b.png)\n\n| 그림 |\n|--|\n| ![표 안](c.png) |")
        XCTAssertFalse(html.contains("<img"))
        XCTAssertFalse(html.contains("example.com"))
        XCTAssertFalse(html.contains("src="))
        XCTAssertTrue(html.contains("<em>🖼 서울 <em>야경</em></em>"), html)
        XCTAssertTrue(html.contains("<em>🖼 이미지</em>"), html)
        XCTAssertTrue(html.contains("<td><em>🖼 표 안</em></td>"), html)
    }

    func testOnlySafeLinkDestinationsStayClickable() {
        let html = render("""
        [웹](https://example.com/경로) [메일](mailto:a@example.com) [목차](#목차) www.example.org

        [스크립트](javascript:alert(1)) [엔티티](jav&#x09;ascript:alert(1)) <javascript:alert(2)>
        [파일](file:///etc/passwd) [상대](../secret.md) [앱](shortcuts://run-shortcut?name=x) [빈]()
        [![그림](https://example.com/i.png)](vbscript:msgbox) [데이터](data:text/html;base64,PHNjcmlwdD4=)
        """)
        XCTAssertTrue(html.contains("<a href=\"https://example.com/%EA%B2%BD%EB%A1%9C\">웹</a>"), html)
        XCTAssertTrue(html.contains("<a href=\"mailto:a@example.com\">메일</a>"), html)
        XCTAssertTrue(html.contains("<a href=\"#%EB%AA%A9%EC%B0%A8\">목차</a>"), html)
        XCTAssertTrue(html.contains("<a href=\"http://www.example.org\">www.example.org</a>"), html)
        // Exactly the four safe links above are anchors; blocked ones keep only their text.
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 4, html)
        XCTAssertFalse(html.contains("<img"))
        for text in ["스크립트", "엔티티", "파일", "상대", "앱", "빈", "🖼 그림", "데이터"] {
            XCTAssertTrue(html.contains(text), text)
        }
    }

    func testDestinationAllowList() {
        for allowed in ["https://a.b", "HTTP://a.b", "mailto:x@y.z", "#top"] {
            XCTAssertTrue(MarkdownRenderer.isAllowedDestination(allowed), allowed)
        }
        for blocked in ["javascript:alert(1)", "java\tscript:x", "file:///", "/etc/passwd", "a.md", "", "ftp://a", "x-apple.systempreferences:"] {
            XCTAssertFalse(MarkdownRenderer.isAllowedDestination(blocked), blocked)
        }
    }

    func testInputWithNULAndEmptyString() {
        XCTAssertEqual(render(""), "")
        XCTAssertTrue(render("가\u{0}나").contains("<p>가\u{FFFD}나</p>"))
    }
}
