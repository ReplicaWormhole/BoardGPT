import CryptoKit
import SwiftUI

struct SavedChatImages {
    let root: URL

    init(pairing: String, base: URL = .applicationSupportDirectory) {
        root = base.appendingPathComponent("SavedChatImages-v1", isDirectory: true)
            .appendingPathComponent(Self.digest(pairing), isDirectory: true)
    }

    func image(project: String, chat: String, message: String) -> Data? {
        try? Data(contentsOf: file(project: project, chat: chat, message: message))
    }

    func save(_ image: Data, project: String, chat: String, message: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try image.write(to: file(project: project, chat: chat, message: message),
                        options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    func entries() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jpg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func removeAll() throws {
        do { try FileManager.default.removeItem(at: root) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { }
    }

    private func file(project: String, chat: String, message: String) -> URL {
        let key = [project, chat, message].map { "\($0.utf8.count):\($0)" }.joined()
        return root.appendingPathComponent(Self.digest(key)).appendingPathExtension("jpg")
    }

    private static func digest(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct SavedChatImagesView: View {
    @Environment(\.dismiss) private var dismiss
    let images: SavedChatImages

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))]) {
                    ForEach(images.entries(), id: \.self) { file in
                        if let data = try? Data(contentsOf: file),
                           let image = try? Screenshot.thumbnail(in: data) {
                            NavigationLink {
                                ProjectImagePreview(image: image)
                            } label: {
                                Image(uiImage: image).resizable().scaledToFit().frame(height: 150)
                                    .accessibilityLabel("Saved chat image")
                            }
                        }
                    }
                }
                .padding()
            }
            .overlay {
                if images.entries().isEmpty { ContentUnavailableView("No saved images", systemImage: "photo") }
            }
            .navigationTitle("Saved images")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
