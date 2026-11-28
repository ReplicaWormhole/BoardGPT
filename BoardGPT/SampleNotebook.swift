import Foundation

@MainActor
final class SampleNotebook {
    static let rootID = "least-squares"
    private var conversations: [String: BridgeConversation] = [:]

    func load(_ id: String) throws -> BridgeConversation {
        if let conversation = conversations[id] { return conversation }
        guard id == Self.rootID else { throw BridgeError.invalidResponse }
        var sample = try BridgeConversation.sample()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--boardgpt-ink-test") {
            sample.messages += (1...14).map { index in
                .sample(role: .assistant, source: "Practice step \(index)\n\nExpand the residual and collect like terms.")
            }
        }
        #endif
        conversations[id] = sample
        return sample
    }

    func startDiscussion(_ selection: BridgeSelection, in id: String) throws -> BridgeConversation {
        var parent = try load(id)
        if let existing = (parent.discussions ?? []).first(where: { link in
            let source = link.source
            return source.messageId == selection.messageId && source.revisionId == selection.revisionId
                && source.startByte == selection.startByte && source.endByte == selection.endByte
        }) {
            return try load(existing.id)
        }
        guard let message = parent.messages.first(where: {
            $0.id == selection.messageId && $0.revisionId == selection.revisionId
        }) else { throw BridgeError.invalidResponse }
        let bytes = Array(message.source.utf8)
        guard selection.startByte >= 0, selection.endByte > selection.startByte,
              selection.endByte <= bytes.count,
              let quote = String(bytes: bytes[selection.startByte..<selection.endByte], encoding: .utf8),
              !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BridgeError.invalidResponse
        }
        let source = BridgeAnchor(
            conversationId: id, messageId: selection.messageId, revisionId: selection.revisionId,
            startByte: selection.startByte, endByte: selection.endByte, quote: quote
        )
        let discussion = BridgeConversation(id: UUID().uuidString, title: "Discussion", messages: [], runs: [], source: source)
        var discussions = parent.discussions ?? []
        discussions.append(BridgeDiscussion(id: discussion.id, title: discussion.title, source: source))
        parent.discussions = discussions
        conversations[id] = parent
        conversations[discussion.id] = discussion
        return discussion
    }

    func rename(_ id: String, title: String) throws {
        var conversation = try load(id)
        conversation.title = title
        conversations[id] = conversation
        if let source = conversation.source {
            var parent = try load(source.conversationId)
            parent.discussions = parent.discussions?.map { discussion in
                discussion.id == id ? BridgeDiscussion(id: id, title: title, source: source) : discussion
            }
            conversations[parent.id] = parent
        }
    }

    func reply(to question: String, in id: String) throws -> BridgeConversation {
        var conversation = try load(id)
        conversation.messages.append(.sample(role: .user, source: question))
        conversation.messages.append(.sample(
            role: .assistant,
            source: "Both terms in the differential are scalars and transposes of each other, so they are equal. That gives \\(d(r^Tr) = 2r^T dr\\)."
        ))
        conversations[id] = conversation
        return conversation
    }
}
