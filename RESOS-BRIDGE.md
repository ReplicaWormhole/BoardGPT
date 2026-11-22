# ResOS Bridge v1

The first integration loads an existing ResOS conversation on iPad, posts a text question to that conversation, and displays the reply saved by ResOS. ResOS runs Codex on Ubuntu using the host's existing ChatGPT sign-in.

## Ownership and parallel work

- **BoardGPT repo on Mac.** Own this versioned wire contract, the shared fixture, and the Swift client. Implement the chat UI against the fixture while the host adapter is in development.
- **ResOS repo on Ubuntu.** Own the authenticated bridge. Adapt existing project, notebook, and job operations to the wire contract. Keep the Electron IPC interface and its internal types inside ResOS.
- **Cross-repo changes.** Use the BoardGPT commit that contains the contract as the reference in both implementation tasks. A proposed protocol change goes in a BoardGPT diff with a matching fixture update. The ResOS task links its matching commit and reports the endpoints it verified. Add fields compatibly within v1. A breaking change uses a new version.

The first integration target is one text round trip in an existing conversation. Nested discussions, attachments, Apple Pencil, automatic pairing, and incremental sync can follow once this path works. The fixture and client can be run without a Linux host.

When the bridge gains its first optional feature, add a capabilities response. A v1 client connected to a host without that response continues to offer the original text round trip. The iPad enables each new server-backed feature when the host advertises it. That lets the two repos release independently.

## Transport and authentication

Provide an HTTPS origin that the iPad can reach and whose certificate it trusts. Use a private network or tunnel between the devices. In this first slice, the user enters the origin and a ResOS-issued bearer token manually. The iPad keeps the token in memory for the session. ResOS issues a revocable token scoped to selected projects and permits read-only Codex runs through the bridge. Set the credential in the Authorization header. Keep OpenAI credentials and the raw Codex App Server on Linux.

Treat identifiers as opaque ASCII strings containing letters, digits, underscores, and hyphens. Return bodies as UTF-8 JSON. The shapes below are the public bridge shapes.

| Request | Success |
| --- | --- |
| GET /v1/projects | 200 with an array of objects containing `id` and `name` |
| GET /v1/projects/{projectId}/conversations | 200 with an array of objects containing `id` and `title` |
| GET /v1/projects/{projectId}/conversations/{conversationId} | 200 with a conversation snapshot |
| POST /v1/projects/{projectId}/conversations/{conversationId}/runs | 202 with the accepted run, or 200 with the same run on replay |

A conversation snapshot contains `id`, `title`, `messages` in reading order, and `runs`. The [bridge fixture](BoardGPT/BridgeFixture.json) shows the exact JSON. Message `source` is the original UTF-8 text, including Markdown or LaTeX delimiters. Each message includes `id`, `revisionId`, and `role`, which is either `user` or `assistant`.

In the ResOS adapter, project IDs and names come from the project registry. Flatten the existing chat turns and saved replies into the message list. Use the existing question and answer revision identities so a later passage-selection request can refer back to the same source. Keep job IDs, request IDs, and statuses from the existing chat service.

POST accepts `{"requestId":"ios-generated-uuid","source":"Question text"}`. Accepting a request creates the user message and a durable run in ResOS. Use existing notebook and job storage. Bind the run to the selected project and apply ResOS's Codex Ask permissions. Preserve the source string.

The run has `id`, `requestId`, `status`, and an optional human-readable `error`. Status is one of `queued`, `running`, `complete`, `interrupted`, or `failed`. A complete run appears in the same snapshot as its saved assistant reply. The iPad periodically fetches the snapshot while it waits. This keeps the first contract independent of a streaming transport.

Deduplicate the request ID within the conversation, including after a restart. A repeated request with identical source returns the original run. The same ID with a changed source returns 409. Use 401 for invalid credentials, 404 for missing or inaccessible resources, and 400 for invalid input. An error body can contain a user-facing `error` string. Avoid exposing filesystem paths or secrets in bridge responses.

## Screenshot attachments

When `GET /v1/capabilities` includes `images`, a run can include an optional `imageJPEG` field. Its value is base64 for one JPEG of at most 2 MiB. BoardGPT normalizes a picked screenshot to JPEG before sending. The request ID covers both the source and the attached bytes.

ResOS saves the sent JPEG in its notebook's `chat-images/` directory and records its immutable image ID with the user message. The snapshot exposes that ID as `imageId`. An authenticated `GET /v1/projects/{projectId}/conversations/{conversationId}/messages/{messageId}/image` returns the saved bytes as `image/jpeg`. Reads use the same project authorization as message snapshots.

Only the explicitly attached image is included as image input for the run. BoardGPT's editable Pencil drawings stay on the iPad in this release.

## First integration check

1. Start the bridge against a disposable project and run the existing demo runtime. Confirm the iPad can read a conversation and post a text question.
2. Replay the same POST with the same request ID. Confirm the question and attempt appear once in ResOS, including after restart.
3. Switch to the host's ChatGPT-backed Codex runtime. Send a simple read-only question on the iPad and verify the same answer appears in the originating conversation on both devices.

## Live runs and context inspection

Hosts advertise `runEvents`, `runContext`, and `chatTree` when these additions are available. The conversation list includes `parentId` for discussions. Top-level chats omit it. Existing clients can still use the flat list, and BoardGPT can still poll an older bridge.

`GET /v1/projects/{projectId}/conversations/{conversationId}/runs/{runId}/events` returns Server-Sent Events. Each update contains `run`, `questionId`, `text`, and `reset`. A new connection starts with the saved answer (`reset: true`). Later updates append text unless a reset is required. A terminal update closes the stream. BoardGPT checks the authoritative conversation snapshot after completion or interruption and reconnects to the same run ID. The bridge sends periodic heartbeats while a run is idle.

The sibling `/context` endpoint returns the run's saved text input, included history and source quotes, text budget, omitted history count, and whether an image was attached. It uses the saved run record even if a message was edited later. A run can also save token counts, a bounded reasoning summary, and recent activity labels when Codex supplies those events. The bridge scopes both endpoints to the same authorized project and conversation as the run.
