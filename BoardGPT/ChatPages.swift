import SwiftUI

struct ChatPageLayout: Equatable {
    let size: CGSize
    let zoom: CGFloat
    let paperScale: CGFloat
    let paperOrigin: CGFloat

    var pageHeight: CGFloat { (ChatPage.paperWidth * 1.414 * paperScale).rounded(.up) }
    var count: Int { Int(ceil(size.height / pageHeight)) }

    func rect(for index: Int) -> CGRect? {
        guard (0..<count).contains(index) else { return nil }
        let top = CGFloat(index) * pageHeight
        return CGRect(x: 0, y: top, width: size.width, height: min(pageHeight, size.height - top))
    }
}

enum ChatPDFError: LocalizedError {
    case unavailable

    var errorDescription: String? { "BoardGPT couldn’t capture the chat. Try exporting again." }
}

@MainActor @Observable
final class ChatPages {
    weak var page: ChatPage?
    private(set) var count = 0
    private(set) var current = 0

    func update(count: Int, current: Int, from source: ChatPage) {
        DispatchQueue.main.async { [weak self, weak source] in
            guard let self, let source, self.page === source else { return }
            if self.count != count { self.count = count }
            if self.current != current { self.current = current }
        }
    }
}

struct ChatPageSidebar: View {
    let pages: ChatPages

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(0..<pages.count, id: \.self) { index in
                        Button { pages.page?.jumpToPage(index) } label: {
                            ChatPageThumbnail(page: pages.page, index: index)
                                .padding(4)
                                .background(BoardPalette.panel, in: RoundedRectangle(cornerRadius: 8))
                                .overlay {
                                    if index == pages.current {
                                        RoundedRectangle(cornerRadius: 8).strokeBorder(BoardPalette.accent, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Page \(index + 1)")
                        .accessibilityAddTraits(index == pages.current ? .isSelected : [])
                        .id(index)
                    }
                }
                .padding(12)
            }
            .onAppear { scroll.scrollTo(pages.current, anchor: .center) }
        }
        .frame(width: 154)
        .background(BoardPalette.sidebar)
        .overlay(alignment: .leading) { Rectangle().fill(BoardPalette.edge).frame(width: 1) }
        .accessibilityIdentifier("chat-page-overview")
    }
}

private struct ChatPageThumbnail: View {
    let page: ChatPage?
    let index: Int
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 118, height: 152)
            Text(index + 1, format: .number)
                .font(.caption)
                .monospacedDigit()
        }
        .task {
            image = try? await page?.pageThumbnail(index)
        }
    }
}
