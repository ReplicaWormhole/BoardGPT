# ResOS Bridge v1

The first integration loads an existing ResOS conversation on iPad, posts a text question to that conversation, and displays the reply saved by ResOS. ResOS runs Codex on Ubuntu using the host's existing ChatGPT sign-in.

## Ownership and parallel work

- **BoardGPT repo on Mac.** Own this versioned wire contract, the shared fixture, and the Swift client. Implement the chat UI against the fixture while the host adapter is in development.
- **ResOS repo on Ubuntu.** Own the authenticated bridge. Adapt existing project, notebook, and job operations to the wire contract. Keep the Electron IPC interface and its internal types inside ResOS.
- **Cross-repo changes.** Use the BoardGPT commit that contains the contract as the reference in both implementation tasks. A proposed protocol change goes in a BoardGPT diff with a matching fixture update. The ResOS task links its matching commit and reports the endpoints it verified. Add fields compatibly within v1. A breaking change uses a new version.

The first integration target is one text round trip in an existing conversation. Nested discussions, attachments, Apple Pencil, automatic pairing, and incremental sync can follow once this path works. The fixture and client can be run without a Linux host.

When the bridge gains its first optional feature, add a capabilities response. A v1 client connected to a host without that response continues to offer the original text round trip. The iPad enables each new server-backed feature when the host advertises it. That lets the two repos release independently.

## Transport and authentication

Provide an HTTPS origin that the iPad can reach and whose certificate it trusts. Use a private network or tunnel between the devices. The user enters the origin and a ResOS-issued bearer token to pair. After the first successful project request, BoardGPT stores the pairing in the iPad's device-only Keychain and restores it on launch. Temporary outages retain the pairing. **Forget pairing** removes it. ResOS issues a revocable token scoped to selected projects and permits read-only Codex runs through the bridge. Set the credential in the Authorization header. Keep OpenAI credentials and the raw Codex App Server on Linux.

Treat identifiers as opaque ASCII strings containing letters, digits, underscores, and hyphens. Return bodies as UTF-8 JSON. The shapes below are the public bridge shapes.

| Request | Success |
| --- | --- |
| GET /v1/projects | 200 with an array of objects containing `id` and `name` |
| GET /v1/projects/{projectId}/conversations | 200 with an array of objects containing `id` and `title` |
| GET /v1/projects/{projectId}/conversations/{conversationId} | 200 with a conversation snapshot |
| POST /v1/projects/{projectId}/conversations/{conversationId}/runs | 202 with the accepted run, or 200 with the same run on replay |

A conversation snapshot contains `id`, `title`, `messages` in reading order, and `runs`. The [bridge fixture](BoardGPT/BridgeFixture.json) shows the exact JSON. Message `source` is the original UTF-8 text, including Markdown or LaTeX delimiters. Each message includes `id`, `revisionId`, and `role`, which is either `user` or `assistant`.

`GET /v1/recent-answers` is a read-only list of up to 50 dated, completed replies across projects the bearer token can read, including discussions. Results are newest first. Each [recent-answer entry](BoardGPTTests/RecentAnswersFixture.json) has a Unix timestamp in seconds and a preview of up to 240 UTF-16 code units. Older bridges return 404. Hosts that implement the route advertise `recentAnswers`.

### Creating projects and chats

Conversation list entries may include `lastActivity` as Unix seconds, based on saved run submission, start, or finish timestamps. A missing value means the host has no recorded activity date for that chat.

- With `renameChat`, `POST /v1/projects/{projectId}/conversations/{conversationId}/rename` accepts `{"title":"Working notes"}` and returns `{id,title}`. The pairing must have access to the project and the conversation must belong to it. ResOS trims surrounding whitespace and rejects a blank title, line breaks, control characters, and titles over 120 UTF-16 code units. The persisted title survives the first message and is reflected in chat lists and discussion links.
- With `deleteChat`, `POST /v1/projects/{projectId}/conversations/{conversationId}/delete` returns `{deleted:[…]}` containing the conversation and its deleted descendants. With `removeProject`, `POST /v1/projects/{projectId}/remove` unlinks the project and returns `{id}`. Project unlinking preserves the Linux folder and the notebook. Both routes require an authorized project and an explicit host permission to manage its notebook. Return 409 when affected jobs are queued or running, and 404 for items outside the pairing's scope.

- With `addProject`, `POST /v1/projects` accepts `{"path":"research/notes"}` and returns the registered `{id,name}` with status 200. ResOS explicitly enables this capability for its owner pairing and a configured Linux directory. Absolute paths and paths relative to that directory are accepted only if the resolved folder is a Git checkout inside the configured directory. Registration reuses the project ID for the same checkout, keeps the files in place, and returns no filesystem path.
- With `createChat`, `POST /v1/projects/{projectId}/conversations` accepts `{"id":"d5778698-afcc-481a-b02c-f7d13cbd2d17"}` and returns `{id,title}` with status 200. The client supplies a lowercase UUIDv4 and reuses it on retry. ResOS creates an empty top-level conversation or returns the existing chat with that ID in the same project. Creation starts no model run.
- Both routes require authentication. Chat creation requires access to the project. Invalid input returns 400, and unavailable projects or disabled routes return 404. Older clients can continue using the existing list routes.

### Browsing project files

With `projectFiles`, `GET /v1/projects/{projectId}/workspace?path=notes` returns an array of `{name,kind}` entries. Omit `path` to list the project root. `GET /v1/projects/{projectId}/workspace-file?path=notes/example.tex` returns `{text}` for a UTF-8 file up to 4 MiB. Both routes use the existing project scope and ResOS workspace containment checks. Paths are project-relative. The bridge excludes hidden files and folders, symlinks, and unsupported previews.

- With `projectPDFs`, `GET /v1/projects/{projectId}/workspace-pdf?path=notes/paper.pdf` returns the PDF bytes as `application/pdf` with `Cache-Control: no-store`. It uses the same read scope and containment rules, accepts regular `.pdf` files up to 32 MiB, and returns 404 for inaccessible or unsupported files. The route needs no workspace write permission.
- A compatible PDF response includes a strong `ETag` containing the quoted SHA-256 digest. When the authenticated request's `If-None-Match` names the same revision, return 304 after the usual access and path checks. Older hosts send the full PDF.
- With `chatFiles`, `POST /v1/projects/{projectId}/conversations/{conversationId}/files` accepts `{path,page?,line?}` and returns the saved array of file references. References appear as `files` in conversation snapshots. Validate the target chat and read access to the visible file within the same project. Page and line are positive one-based integers, limited to PDF and text files respectively. Duplicate references are idempotent. The reference describes the current project file at that location and carries no file content.
- With project capability `workspaceMove`, `GET /v1/projects/{projectId}/workspace-file-identity?path=…` returns `{identity}` for a visible regular file. `POST /v1/projects/{projectId}/workspace-move?path=…` accepts `{destination,identity}` and returns `{path,revision?}`. Require project write access and a matching identity. Reject existing destinations and changed source files with 409, preserve both paths on failure, and refuse moves across filesystems. A supported PDF includes its unchanged byte revision so BoardGPT can update a matching local markup record.
- With `folderPicker`, `GET /v1/folders?path=research` lists folders inside the ResOS share. `POST /v1/folders/project` accepts `{"path":"research/notes"}` and links that folder as a project, including ordinary folders. Selecting an already-linked folder returns the existing project ID.
- With `sharedFolderCreate`, `POST /v1/folders` accepts `{"path":"research","name":"notes","kind":"directory"}`. With `workspaceCreate` in a project's capabilities, `POST /v1/projects/{projectId}/workspace` accepts the same input using a project-relative parent and allows `kind` to be `file` (empty) or `directory`. A name collision returns 409 and preserves the original entry.

In the ResOS adapter, project IDs and names come from the project registry. Flatten the existing chat turns and saved replies into the message list. Use the existing question and answer revision identities so a later passage-selection request can refer back to the same source. Keep job IDs, request IDs, and statuses from the existing chat service.

POST accepts `{"requestId":"ios-generated-uuid","source":"Question text"}`. Accepting a request creates the user message and a durable run in ResOS. Use existing notebook and job storage. Bind the run to the selected project and apply ResOS's Codex Ask permissions. Preserve the source string.

- With `workspaceDownload`, `GET /v1/projects/{projectId}/workspace-download?path=…` returns up to 32 MiB of original regular-file bytes as `application/octet-stream`. It uses the same project scope and containment rules as previews.
- Text reads include a `revision` containing the SHA-256 digest of the UTF-8 bytes. With the project's `workspaceEdit` capability, `POST .../workspace-file?path=…` accepts `{revision,text}` for existing files up to 4 MiB and returns `{revision}`. A stale revision returns 409 and preserves the file on Linux. Older bridges can continue returning just `{text}`.
- With the project's `workspaceSavePDF` capability, `POST .../workspace-pdf?path=…` accepts a PDF body up to 32 MiB with `Content-Type: application/pdf`. It creates a new file in an existing project directory and returns its entry with status 201. A destination collision returns 409. Both write routes require the existing project write grant.


### Model and thinking settings

With `runModelSettings`, an authenticated `GET /v1/projects/{projectId}/models` returns `{models}` for an accessible Codex project. Each model reports its `id`, `label`, `efforts`, optional `defaultEffort`, and `isDefault`. A run may include a `model` and an optional `effort` drawn from that model's catalog. Omit both to use the existing runtime defaults. ResOS validates the selection, retains it in the saved run, and uses it when checking request ID replays. The route determines read-only or project write permissions.

### Project write runs

ResOS enables `projectWriteRuns` for its owner pairing when `RESOS_BRIDGE_WRITE_ROOTS` lists approved Linux directories and the bridge uses Codex. `GET /v1/projects/{projectId}/capabilities` reports the capability only for a registered, available project within those directories. BoardGPT's **Agent** mode submits to `POST /v1/projects/{projectId}/conversations/{conversationId}/runs/write`. **Chat** uses the read-only route. The server rejects disabled writes and treats the permission as part of the saved request, including retries.

The write route allows shell writes inside the project, enables shell networking and live web search, and disables escalation. Older bridges may disable networking and web search for this route. A write-enabled job reports `projectWrite: true` in run snapshots and events. `POST /v1/projects/{projectId}/conversations/{conversationId}/runs/{runId}/stop` stops that write job in the same conversation. Stopping a run retains changes it already made.

The run has `id`, `requestId`, `status`, and an optional human-readable `error`. Status is one of `queued`, `running`, `complete`, `interrupted`, or `failed`. A complete run appears in the same snapshot as its saved assistant reply. The iPad periodically fetches the snapshot while it waits. This keeps the first contract independent of a streaming transport.

Deduplicate the request ID within the conversation, including after a restart. A repeated request with identical source returns the original run. The same ID with a changed source returns 409. Use 401 for invalid credentials, 404 for missing or inaccessible resources, and 400 for invalid input. An error body can contain a user-facing `error` string. Avoid exposing filesystem paths or secrets in bridge responses.

## Screenshot attachments

With `chatInkPDF`, `POST /v1/projects/{projectId}/conversations/{conversationId}/ink-pdf` accepts `application/pdf` up to 32 MiB, stores an immutable copy in the chat notebook and returns `{revision}` (SHA-256). The conversation snapshot exposes the latest hash as `inkPDFRevision`. `GET …/ink-pdf/{revision}` downloads a stored revision for the same authorized chat. A run with `imageJPEG` may also specify `inkPage:{revision,page}`. Validate that the one-based page and revision are valid, the PDF exists for this chat, and store the reference with the originating message. Request retries compare the reference along with the other inputs.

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

## Optional Codex live controls

Use `GET /v1/capabilities` to discover `runSteering`, `queuedFollowUps`, and `pendingRunRequests`. When supported, opt into the optional fields with `liveControls=1` on conversation snapshots and run event streams. The [live fixture](BoardGPTTests/BridgeLiveFixture.json) shows the opted-in shape. A run's optional `questionId` identifies the originating user message.

- Set `queueNext: true` on a normal or project-write run submission to build context when the queued job starts.
- Post `{requestId,expectedTurnId,source}` to `/v1/projects/{projectId}/conversations/{chat}/runs/{run}/steer` only when `canSteer` is true. Reuse the request ID when retrying the same steer. On a 409 response, retain the draft for the user.
- Post `{answers:{questionId:"answer"}}` or `{answers:null}` to `/v1/projects/{projectId}/conversations/{chat}/requests/{id}` only where `canAnswer` is true. Where `canDecline` is true, an approval can receive `{accept:false}`. ResOS validates every operation against the pending request and the project's current permissions.
