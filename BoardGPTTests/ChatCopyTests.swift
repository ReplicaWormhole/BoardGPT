import Testing
import WebKit
@testable import BoardGPT

@MainActor
struct ChatCopyTests {
    @Test func copyUsesTheOriginalSourceAcrossRenderedChatContent() async throws {
        let page = try #require(Bundle.main.url(forResource: "chat-timeline", withExtension: "html"))
        let webView = WKWebView()
        let navigation = Navigation()
        webView.navigationDelegate = navigation
        try await navigation.load(page, in: webView)

        let script = #"""
            const snapshot = {
                canDiscuss: false, discussions: [], legacyReplySpacingIDs: [], activeMessageIDs: ["reply"],
                source: { quote: "Quoted \\(q^2\\)" },
                messages: [
                    { id: "question", revisionId: "question", role: "user", source: "See \\(x^2\\) here." },
                    { id: "reply", revisionId: "reply", role: "assistant", source: "Then \\[y^2\\]." }
                ],
                archivedMessage: { id: "archived", revisionId: "archive", role: "assistant", source: "Earlier \\(z^2\\)" }
            };
            await window.renderTimeline(snapshot, 760);
            await window.renderTimeline({
                ...snapshot,
                messages: [snapshot.messages[0], { ...snapshot.messages[1], source: "Then \\[y^3\\]." }]
            }, 760);

            const [quote, question, reply, archive] = document.querySelectorAll("main .chat-rich");
            function copy(range) {
                const selection = window.getSelection();
                selection.removeAllRanges();
                selection.addRange(range);
                const clipboardData = new DataTransfer();
                const event = new ClipboardEvent("copy", { clipboardData, bubbles: true, cancelable: true });
                document.dispatchEvent(event);
                return event.defaultPrevented ? clipboardData.getData("text/plain") : null;
            }
            function copyContents(node) {
                const range = document.createRange();
                range.selectNodeContents(node);
                return copy(range);
            }
            const partial = document.createRange();
            const prose = question.querySelector("span").firstChild;
            partial.setStart(prose, 1);
            partial.setEnd(prose, 3);
            const across = document.createRange();
            across.setStart(prose, 0);
            const last = reply.querySelector("p").lastChild.firstChild;
            across.setEnd(last, last.length);
            const symbol = question.querySelector("math mi").firstChild;
            const copied = [
                copyContents(quote), copyContents(question), copyContents(reply), copyContents(archive),
                copy(partial), copyContents(symbol), copy(across)
            ];
            await window.renderTimeline({
                ...snapshot,
                source: null,
                archivedMessage: null,
                canOpenFiles: true,
                messages: [{ id: "table", revisionId: "table", role: "assistant",
                    source: "[Open](notes/paper.pdf#page=2)\n\n| Round | Pair | Unpaired basis vector | Entry estimated |\n| --- | --- | --- | --- |\n| 1 | \\(\\{0,1\\}\\) | \\(|2\\rangle\\) | \\(\\rho_{01}\\) |\n| 2 | \\(\\{0,2\\}\\) | \\(|1\\rangle\\) | \\(\\rho_{02}\\) |" }]
            }, 760);
            const table = document.querySelector("table");
            if (table?.tHead?.rows[0]?.cells.length === 4 && table.tBodies[0]?.rows.length === 2
                && table.tBodies[0]?.rows[0]?.cells[2]?.querySelector("math")
                && document.querySelector(".chat-file-link")?.title === "notes/paper.pdf#page=2") {
                copied.push(copyContents(table.tBodies[0].rows[0].cells[2]));
            }
            return copied;
            """#
        let result: Any = try await withCheckedThrowingContinuation { completion in
            webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) {
                completion.resume(with: $0)
            }
        }
        let copied = try #require(result as? [Any])
        #expect(copied.compactMap { $0 as? String } == [
            #"Quoted \(q^2\)"#, #"See \(x^2\) here."#, #"Then \[y^3\]."#, #"Earlier \(z^2\)"#,
            "ee", #"\(x^2\)"#, #"See \(x^2\) here."# + "\n\n" + #"Then \[y^3\]."#, #"\(|2\rangle\)"#
        ])
    }

    private final class Navigation: NSObject, WKNavigationDelegate {
        private var completion: CheckedContinuation<Void, Error>?

        func load(_ page: URL, in webView: WKWebView) async throws {
            try await withCheckedThrowingContinuation { completion in
                self.completion = completion
                webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            completion?.resume()
            completion = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            completion?.resume(throwing: error)
            completion = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            completion?.resume(throwing: error)
            completion = nil
        }
    }
}
