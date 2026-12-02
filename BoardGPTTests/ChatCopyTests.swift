import Testing
import PDFKit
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

    @Test func notebookReservesQuestionAndReplySpaceAndExportsSavedNotes() async throws {
        let url = try #require(Bundle.main.url(forResource: "chat-timeline", withExtension: "html"))
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 760, height: 420))
        let store = ConversationInkStore(namespace: UUID().uuidString, projectID: nil, conversationID: "notes")
        let note = ConversationCanvas.Note(id: UUID(), source: "Offscreen notebook proof\n" + #"\(x^2\)"#, x: 80, y: 1_150, width: 260)
        var saved = try store.loadCanvas()
        saved.notes.append(note)
        try store.saveCanvas(saved)
        let reloaded = try store.loadCanvas()
        #expect(reloaded.notes.first?.source == note.source)
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(reloaded))
        let page = ChatPage(webView: webView, inkStore: store)
        page.frame = webView.frame
        page.layoutIfNeeded()
        let navigation = Navigation()
        let messages: [BridgeMessage] = [
            .init(id: "old", revisionId: "old", role: .assistant, source: "Original reply"),
            .init(id: "question", revisionId: "question", role: .user, source: "Review the attached material.", imageId: "annotated-page"),
            .init(id: "reply", revisionId: "reply", role: .assistant, source: "New reply"),
            .init(id: "later", revisionId: "later", role: .user, source: "Question below the new ink"),
        ]
        navigation.onNotebookChange = { [weak page] change in
            page?.applyNotebookChange(change, messages: messages)
        }
        let controller = webView.configuration.userContentController
        controller.add(navigation, name: "boardGPT")
        defer { controller.removeScriptMessageHandler(forName: "boardGPT") }
        webView.navigationDelegate = navigation
        try await navigation.load(url, in: webView)
        let result = try await webView.callAsyncJavaScript(#"""
            window.loadNotebook(notebook);
            window.setBoardPaperHeight(0, null, 0, 980);
            const old = { id: "old", role: "assistant", source: "Original reply" };
            const question = { id: "question", role: "user", source: "Review the attached material.", imageId: "annotated-page" };
            const reply = { id: "reply", role: "assistant", source: "New reply", revisionId: "reply" };
            const snapshot = { messages: [old], discussions: [], activeMessageIDs: ["reply"], latexTypography: true };
            const article = id => document.querySelector(`article[data-message-id="${id}"]`);
            const top = id => article(id).getBoundingClientRect().top + scrollY;
            await window.renderTimeline(snapshot, 760);
            const originalTop = top("old");
            const note = document.querySelector(".notebook-note");
            const noteBottom = note.getBoundingClientRect().bottom + scrollY;
            await window.renderTimeline({ ...snapshot, messages: [old, question] }, 760);
            const questionTop = top("question");
            const questionBottom = article("question").getBoundingClientRect().bottom + scrollY;
            await window.renderTimeline({ ...snapshot, messages: [old, question, reply] }, 760);
            const replyTop = top("reply");
            window.setBoardPaperHeight(0, null, 0, 1750);
            await window.renderTimeline({ ...snapshot, messages: [old, question, { ...reply, source: "New streamed content" }] }, 760);
            const streamedTop = top("reply");
            const later = { id: "later", role: "user", source: "Question below the new ink" };
            await window.renderTimeline({ ...snapshot, activeMessageIDs: [], messages: [old, question, reply, later] }, 760);
            window.setNotebookMode("select");
            const preview = note.querySelector(".note-preview");
            const mathRendered = !!preview.querySelector("math");
            const breakRendered = mathRendered &&
                preview.querySelector("math").getBoundingClientRect().top >
                preview.querySelector(".chat-rich p").getBoundingClientRect().top + 16;
            note.querySelector(".note-tools button:nth-child(2)").click();
            const field = note.querySelector("textarea");
            window.setNotebookCapture(true);
            const editSurvivesCapture = document.activeElement === field &&
                getComputedStyle(preview).display === "block" && getComputedStyle(field.closest(".notebook-editor")).opacity === "0";
            window.setNotebookCapture(false);
            note.querySelector(".note-edit-actions button").click();
            return { originalTop, oldTop: top("old"), noteBottom, questionTop, questionBottom,
                finalQuestionTop: top("question"), hasAttachment: !!article("question").querySelector(".message-action"),
                replyTop, streamedTop, finalTop: top("reply"), laterTop: top("later"),
                mathRendered, breakRendered, editSurvivesCapture, noteWidth: note.style.width };
            """#, arguments: ["notebook": payload], in: nil, contentWorld: .page)
        let layout = try #require(result as? [String: Any])
        let replyTop = try #require(layout["replyTop"] as? Double)
        let noteBottom = try #require(layout["noteBottom"] as? Double)
        let questionTop = try #require(layout["questionTop"] as? Double)
        let questionBottom = try #require(layout["questionBottom"] as? Double)
        #expect(layout["originalTop"] as? Double == layout["oldTop"] as? Double)
        #expect(questionTop >= noteBottom + 23, "\(layout)")
        #expect(layout["finalQuestionTop"] as? Double == questionTop)
        #expect(layout["hasAttachment"] as? Bool == true)
        #expect(replyTop >= questionBottom)
        #expect(layout["streamedTop"] as? Double == replyTop)
        #expect(layout["finalTop"] as? Double == replyTop)
        #expect((layout["laterTop"] as? Double ?? 0) >= 1_773)
        #expect(layout["mathRendered"] as? Bool == true)
        #expect(layout["breakRendered"] as? Bool == true)
        #expect(layout["editSurvivesCapture"] as? Bool == true)
        #expect(layout["noteWidth"] as? String == "260px")
        for _ in 0..<60 where webView.scrollView.contentSize.height < 1750 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(try store.loadCanvas().placements["question"]?.minimumTop == CGFloat(questionTop))
        page.refreshPages()
        let data = try await page.renderPDF(title: "Notebook")
        let pdf = try #require(PDFDocument(data: data))
        let secondPage = try #require(pdf.page(at: 1)?.string)
        #expect(secondPage.precomposedStringWithCompatibilityMapping.contains("Offscreen notebook proof"))
        #expect(secondPage.contains("Review the attached material."))
        #expect(secondPage.contains("New reply"))
        #expect(!secondPage.contains("Move reply"))
    }

    private final class Navigation: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private var completion: CheckedContinuation<Void, Error>?
        var onNotebookChange: (([String: Any]) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any], let change = body["notebookChange"] as? [String: Any] {
                onNotebookChange?(change)
            }
        }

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
