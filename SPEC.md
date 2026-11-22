# BoardGPT Product and System Spec

**Status:** Draft

BoardGPT is an iPad chat app for working through AI answers by hand. A conversation has a familiar message timeline, an ordinary composer, and an Apple Pencil ink layer. Select a passage to start a side discussion. You can ask about a derivation, work out a step on the conversation, and attach a screenshot of your working to a follow-up. On Linux, ResOS provides the desktop workspace and runs Codex against your project files.

## Conversation and ink

1. **Read and reply.** Open a project and choose a chat. The main conversation is a chronological timeline. Send text, an image, or both from the composer.
2. **Start a discussion from a selection.** Select any passage in a message. The selection menu offers **Start discussion**. The new chat opens with the source passage quoted at the top and an empty composer. Selecting a passage inside a side discussion works the same way. Submitting a message sends the first request.
3. **Return to the passage.** A saved discussion leaves a clickable highlight on its source. Tapping it reopens the discussion. **Back to parent** restores the source passage and the parent's draft and reading position. Each discussion has its own timeline, draft, and ink.
4. **Write on the conversation.** Enter Draw mode to mark up a message, circle an equation, or work through a step. You can insert writing space below a message when you need more room. Ink scrolls with its source. The first version supports drawing, erasing, and undo. Pencil input draws and finger input scrolls on iPad.
5. **Share ink with the AI.** Add an image using the composer's **+**. The first version accepts a screenshot from the iPad's image picker. The composer previews what will be sent and lets you remove it. A later in-app capture tool can create the same kind of attachment from a selected area. An attached screenshot remains as sent even if you edit the ink afterward.

## Where projects live

Pick a home when creating a project. Its chats, side discussions, ink, and attachments share that home. Both clients display the project's home and whether their latest changes have synced.

| Project home | Authoritative copy | How you open it | When Linux is off |
| --- | --- | --- | --- |
| **Local** | ResOS on your Linux machine | In ResOS or from a paired iPad that can reach the host | The iPad can open previously cached content and save offline drafts and ink. Sync and Linux-hosted runs wait for the host. |
| **Cloud** | BoardGPT's private, account-scoped cloud storage | From a signed-in BoardGPT or ResOS client | History and sync remain available. Sending a prompt requires an available inference runtime. A coding run bound to Linux waits for that host. |

The iPad keeps a durable cache and a queue of unsynced changes for either home. A newly installed client gets cloud projects after sign-in. It gets local projects after pairing with and reaching the Linux host. Local projects are backed up through ResOS. A local project can still send explicitly chosen context to a model service when you ask the AI a question. Project storage and model processing are separate settings.

**Storage decision for the first version.** Keep ResOS authoritative for local projects. Reuse its notebook store and stable IDs. Extend its versioned metadata for ink and image references, and save binary attachments in the ResOS app data directory alongside the notebook. The existing project folders remain on Linux under the user's control. Backups include the notebook records and referenced assets. [ResOS notebook storage](https://github.com/ReplicaWormhole/ResOS/blob/main/docs/decisions/0002-notebook-storage.md)

**Cloud phase.** Implement the same logical notebook interface over an account-scoped service with a database for message history and an object store for ink and images. A managed relational database and private object storage are the proposed defaults. Sign-in grants access to the user's projects. A paired Linux runner gets only the project and job access needed to execute its assigned runs. The proposed cross-home operation is **Copy to cloud**, which previews the project's scope and creates a separate project containing its branch tree, revisions, and referenced media. Repository files and Linux bindings require their own setup. Decide on a move operation after copy and recovery are proven.

## Records and revisions

Each message revision stores one UTF-8 source string. The clients render Markdown and LaTeX from that string, including inline `\( … \)` and display `\[ … \]` math. Rendering maps displayed content back to source ranges. A selection that crosses prose and math uses one source range. If the renderer exposes a formula as one selectable unit, map that selection to the full delimiter span so the saved quote renders correctly. Quoted passages use the same renderer. Copy as source returns the original text and delimiters.

| Record | What it stores |
| --- | --- |
| Project | Stable ID, title, storage home, and optional Linux runner binding. A local repository path is kept on its host. |
| Conversation | Stable ID, project ID, and optional parent conversation and source anchor. A top-level chat has no parent. Side discussions may nest. |
| Message revision | Stable message ID, revision ID, author, source string, and attachment references. Edits create revisions. |
| Source anchor | Message and revision IDs, a range in the source string expressed as zero-based, end-exclusive UTF-8 byte offsets on character boundaries, and the captured source quote. The quote remains viewable if the current text changes. |
| Ink | Conversation ID, source message revision or writing-space ID, editable strokes, and the geometry needed to display them. Message ink uses the referenced revision's layout. Writing-space ink has its own coordinate system. |
| Attachment | Image asset, media type, and optional source reference. A sent message pins the uploaded image. |
| Run | Conversation and prompt IDs, resolved input references, model and execution settings, status, and outputs. A retry records a new attempt against the saved input. |

Reopen a discussion at its original revision if the live passage changed. Show ink against the rendering of the source revision it was drawn on. For the first version, preserve that annotated rendering's layout geometry across devices and scale it as a unit. This keeps a handwritten circle around the intended term even when the unannotated chat text would wrap differently.

## Sync and execution

- **BoardGPT on iPad** owns the Pencil experience, the local cache, and draft or ink changes awaiting sync. It uploads an attachment before submitting the message that references it. Pending uploads and messages remain visible until acknowledged.
- **ResOS on Linux** owns local history, local repository bindings, and coding execution. A small authenticated service exposes notebook operations to paired devices. Pairing grants access to selected projects and supports revocation. Keep the raw Codex runtime behind ResOS.
- **The cloud service** owns cloud projects and provides sync. A compatible client or authorized runtime sends model requests. Linux jobs use an identified runner that connects to receive work for bound projects. Show queued, running, completed, failed, or interrupted status in the originating conversation.

Clients assign stable IDs to writes and retry using the same IDs. The authoritative store deduplicates retried writes and issues a cursor for changes after the last sync. Concurrent additions can both be retained. If two devices revise the same mutable item from the same base, preserve both edits and show a conflict for review. Before replaying a coding job after a disconnect, reconcile its saved run identifier and status. Require an explicit retry if the previous execution outcome is unknown.

### What an agent receives

The request builder includes the current question, attached images, the selected source quote and its revision, the relevant parent context, and recent messages in the current conversation within a size budget. Other branches and unsent ink require an explicit reference. The user can inspect the included sources before sending, and the run records the resolved input. Screenshot prompts require a runtime that accepts image input.

A coding run also receives its bound repository and execution mode. Offer an explicit **Run on Linux** action for work that needs the project files. Keep editing permissions tied to the selected project and surface any required approval in the originating chat. Show the resulting diff, test results, or failure there. Reuse ResOS's passage and run-context models where they fit. [ResOS selection sources](https://github.com/ReplicaWormhole/ResOS/blob/main/docs/decisions/0003-selection-sources.md), [ResOS context budget](https://github.com/ReplicaWormhole/ResOS/blob/main/docs/decisions/0004-context-budget-and-lookup.md)

## Authentication and model access

| Connection | What it authorizes |
| --- | --- |
| Pair an iPad with ResOS | Access selected projects and request permitted runs on that Linux host. ResOS can revoke the device. |
| Sign in to BoardGPT cloud | Access the user's cloud projects. The cloud identity provider remains open. |
| Authorize ChatGPT plan usage | Use an eligible ChatGPT plan for supported model requests, subject to its usage limits and any applicable credits. Identity sign-in and plan authorization are separate permissions. |

**First release.** Pair the iPad with Linux and use the Linux Codex installation's ChatGPT sign-in through ResOS. OpenAI access and refresh credentials remain on Linux. The iPad stores its own pairing credential in Keychain. If Codex needs sign-in again, show the Linux host's connection status. A later convenience flow can display a device code on the iPad while Linux owns the login session. [Codex authentication](https://learn.chatgpt.com/docs/auth), [Codex App Server](https://learn.chatgpt.com/docs/app-server)

**Direct iPad inference.** Evaluate OpenAI's documented Sign in with ChatGPT preview for open-source or locally hosted apps. With user consent, an eligible account can use its plan for supported Responses API requests from the iPad runtime. Prototype the system-browser OAuth flow with PKCE and the documented loopback callback on a physical iPad. Verify sign-in, renewal, revocation, and an image prompt on an eligible model. Store any resulting iPad credentials in Keychain. The runtime keeps the chat history and supplies relevant context per request. Direct iPad inference remains a proposal until this test passes. [ChatGPT plan usage](https://developers.openai.com/siwc/token-sharing-open-source), [Registration and sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [Preview capabilities](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)

Cloud sync stores notebook data. Keep model credentials out of that store. Subscription-backed inference runs on the user's device or on a remote runtime that only that user controls. Show the active runtime and how usage is funded. If the plan connection is revoked, unavailable, or out of usage, keep the draft and show the reason. An API-key billing path requires an explicit user choice. [Sign in with ChatGPT terms](https://openai.com/policies/sign-in-with-chatgpt-terms/), [Authentication errors and recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery)

## Delivery and acceptance

### Baseline text chat

The iPad can open an existing ResOS conversation, submit a text question, and display the saved response from the ChatGPT-backed Codex runtime on Linux. The working setup uses the Tailscale HTTPS endpoint and a manually entered ResOS device token. The [ResOS bridge contract](RESOS-BRIDGE.md) defines this baseline.

### Milestone 1 Passage-based discussions

- Render Markdown and inline or display math from the original message string. Map selections to that revision's source range.
- Select a passage on iPad that spans prose and a displayed formula. Start a discussion from the selection menu, send a follow-up, then create a further discussion from a reply.
- Return to the parent and reopen the same discussion from its highlight after restarting either client. Open that discussion on Linux and verify the same quote and replies appear.
- Edit the original message and verify that the discussion still opens against the saved revision.

ResOS provides the authenticated discussion operations and persists the original source. BoardGPT provides the renderer, selection actions, highlight, and navigation. The [discussion bridge contract](DISCUSSIONS-BRIDGE.md) gives both clients a shared fixture and coordinate convention.

### Milestone 2 Pencil and screenshots

- Mark up a derivation with Apple Pencil. Leave the conversation, reopen it, and continue editing the ink.
- Attach an iPad screenshot through the composer. Send it with a question from the relevant discussion and verify the saved run includes the image and source quote.
- Reopen the sent image on Linux. Edit the original ink and verify the earlier attachment still shows what was sent.

### Milestone 3 Reliable daily use

- Create a top-level chat from the iPad. Reopen the app and reconnect with a Keychain-backed device token.
- Keep a draft and ink while Linux is unreachable. Reconnect and verify the changes sync once. Edit a source message and verify its old quote and ink still resolve.
- Disconnect during a run, reconnect, and resume checking that run. Verify one prompt and one run are present after reconnecting.

### Milestone 4 Coding from a discussion

- Start a coding run from a discussion in a project bound to Linux. Review any requested approval on iPad and inspect the diff or test results in the originating discussion.
- Verify that the coding run uses the Linux host's ChatGPT-backed Codex session and that the app sends the selected context described in the run record.

### Cloud phase

- Create a private cloud project on one device and open it from a second signed-in device while Linux is off. Confirm the branch tree, ink, and images sync. Test an image-backed prompt from the iPad once direct iPad inference is verified.
- Start a project-bound Linux job while the runner is offline. Show the queued state, execute once when the runner reconnects, and show the same result on both clients.

The cloud provider, account sign-in, and relay for reaching a local host from outside the home network remain design decisions. The first release pairs over a network that already lets the iPad reach Linux.
