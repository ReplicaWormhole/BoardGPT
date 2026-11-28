import SwiftUI

struct RunControlsView: View {
    let conversation: BridgeConversation
    let onAnswer: (String, [String: String]?) async throws -> Void
    let onDecline: (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss

    private var queuedRuns: [BridgeRun] {
        conversation.runs.filter { $0.queueNext == true && $0.status == .queued }
    }

    private var steering: [BridgeSteering] {
        conversation.runs.flatMap { $0.steering ?? [] }
    }

    var body: some View {
        NavigationStack {
            List {
                if let pending = conversation.pendingRequests {
                    ForEach(pending.questions.filter { $0.chatId == conversation.id }) { request in
                        QuestionRequestView(request: request, onAnswer: onAnswer)
                    }
                    ForEach(pending.approvals.filter { $0.chatId == conversation.id }) { request in
                        ApprovalRequestView(request: request, onDecline: onDecline)
                    }
                }
                if !queuedRuns.isEmpty {
                    Section("Queued follow-ups") {
                        ForEach(queuedRuns) { run in
                            let message = conversation.messages.first { $0.id == run.questionId }
                            Text(verbatim: message?.source ?? "Queued message")
                        }
                    }
                }
                if !steering.isEmpty {
                    Section("Steering sent") {
                        ForEach(steering) { message in
                            Text(verbatim: message.text)
                        }
                    }
                }
            }
            .overlay {
                if queuedRuns.isEmpty && steering.isEmpty && conversation.pendingRequests?.questions.isEmpty != false
                    && conversation.pendingRequests?.approvals.isEmpty != false {
                    ContentUnavailableView("No run controls pending", systemImage: "bolt")
                }
            }
            .navigationTitle("Codex run controls")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct QuestionRequestView: View {
    let request: BridgePendingRequests.Questions
    let onAnswer: (String, [String: String]?) async throws -> Void
    @State private var answers: [String: String] = [:]
    @State private var saving = false
    @State private var error: String?

    private var canAnswer: Bool {
        request.canAnswer && !request.questions.contains(where: \.secret)
    }

    var body: some View {
        Section("Codex question") {
            ForEach(request.questions) { question in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: question.header).font(.headline)
                    Text(verbatim: question.question)
                    if canAnswer {
                        let answer = Binding(get: { answers[question.id] ?? "" }, set: { answers[question.id] = $0 })
                        if !question.options.isEmpty {
                            Menu("Choose an answer") {
                                ForEach(question.options, id: \.label) { option in
                                    Button { answer.wrappedValue = option.label } label: {
                                        Text(verbatim: option.label)
                                        Text(verbatim: option.description)
                                    }
                                }
                            }
                        }
                        if question.allowOther || question.options.isEmpty {
                            TextField("Answer", text: answer)
                                .textFieldStyle(.roundedBorder)
                        } else if !answer.wrappedValue.isEmpty {
                            Text(verbatim: answer.wrappedValue).font(.callout)
                        }
                    }
                }
            }
            if canAnswer {
                Button("Send answers") { Task { await respond(answers) } }
                    .disabled(saving || !request.questions.allSatisfy {
                        !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    })
                Button("Dismiss questions") { Task { await respond(nil) } }.disabled(saving)
            } else {
                Text("Respond on the ThinkPad.").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
    }

    private func respond(_ answers: [String: String]?) async {
        guard canAnswer, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await onAnswer(request.id, answers)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ApprovalRequestView: View {
    let request: BridgePendingRequests.Approval
    let onDecline: (String) async throws -> Void
    @State private var confirming = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Section("Codex approval") {
            Text(verbatim: request.kind).font(.headline)
            if let detail = request.detail { Text(verbatim: detail).textSelection(.enabled) }
            Text("Review approval on the ThinkPad.").foregroundStyle(.secondary)
            if request.canDecline {
                Button("Decline request", role: .destructive) { confirming = true }
                    .disabled(saving)
                    .confirmationDialog("Decline this request?", isPresented: $confirming) {
                        Button("Decline", role: .destructive) { Task { await decline() } }
                    }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
    }

    private func decline() async {
        guard request.canDecline, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await onDecline(request.id)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
