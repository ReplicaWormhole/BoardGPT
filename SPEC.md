# BoardGPT Product and System Spec

**Status:** Draft

BoardGPT is an iPad chat app for working through AI answers by hand. A conversation has a familiar message timeline, an ordinary composer, and an Apple Pencil ink layer. Select a passage to start a side discussion. You can ask about a derivation, work out a step on the conversation, and attach a screenshot of your working to a follow-up. On Linux, ResOS provides the desktop workspace and runs Codex against your project files.

## Conversation and ink

1. **Read and reply.** Open a project and choose a chat. The main conversation is a chronological timeline. Use the composer to send a message with a photo, an image file, or an excerpt from a text file or PDF. Review attachments before sending. When the paired ResOS bridge advertises model settings, choose a model and its thinking level from the host’s catalog.
2. **Start a discussion from a selection.** Select any passage in a message. The action bar offers **Start discussion**. Selecting a saved passage again offers **Open discussion**, including when the new selection covers only part of the saved quote. The new chat opens with the source passage quoted at the top and an empty composer. Selecting a passage inside a side discussion works the same way. Submitting a message sends the first request.
3. **Return to the passage.** A saved discussion leaves a clickable highlight on its source. Tapping it reopens the discussion. **Back to parent** restores the source passage and the parent's draft and reading position. Each discussion has its own timeline, draft, and ink.
4. **Write on the conversation.** The live timeline is the base layer. A transparent ink canvas spans the whole scrollable page, including the text, margins, and space between replies. Draw mode routes Pencil to the drawing tool and lets a finger scroll the same page. Ink stays visible in reading mode, where users can select text and open discussions. Chat and PDF markup share a floating toolbar with pen, pencil, highlighter, crayon, and eraser. Move it with the grip to reveal four docking targets. The nearest target highlights within snapping distance and the toolbar previews its orientation. Drop to dock horizontally at the top or bottom or vertically at the left or right. Tap the active tool to open or close its options beside the toolbar. Drawing options include color, five stroke widths, opacity, and round, pressure-sensitive, or fountain pen tips. The eraser offers whole-stroke and partial modes with a contrasting cursor. Partial erasing offers three sizes. **Paper** offers plain, ruled, or square-grid chat backgrounds with adjustable spacing. **Add paper** extends the conversation canvas so you can write below the current chat. Later replies grow into that space and the extra paper is saved with the conversation on the iPad. Pinch to zoom the chat and ink together. The **Appearance** menu offers System, Light, and Dark. BoardGPT remembers these preferences. Each conversation and nested discussion opens its own canvas.
5. **Share ink with the AI.** Add an image using the composer's **+**. The first version accepts a screenshot from the iPad's image picker. The composer previews what will be sent and lets you remove it. An attached screenshot remains as sent even if you edit the ink afterward.
6. **Switch tools with Apple Pencil.** In Draw mode, double-tap a supported Pencil to switch to the eraser. Double-tap again to return to the last pen, pencil, or highlighter. BoardGPT honors the system setting when double-tap is turned off.

## Project files and documents

**Files** is the main entry point for the linked ResOS folder. Open documents in a full-screen reader inside BoardGPT. **PDF Library** gives quick access to imported and previously opened PDFs, including marked-up revisions. An iPad import is a local copy.

**Reading first.** Open PDFs in a continuous reader with page thumbnails, last-page restore, and search and selection when the document has a text layer. Switch to **Draw** for page-based Pencil markup and undo. Open Markdown, LaTeX, code, and plain text as selectable source with find. Use **Ask about selection** to open a chat with an excerpt labeled by project-relative path and line or PDF page. Review and optionally remove the excerpt before sending. Page snapshots remain available for scans, equations, figures, and ink.

**Follow-on file work.** Add a rendered Markdown view alongside source, a link from LaTeX source to an available compiled PDF, and zoomable image previews. Offer **Share** or **Open In** for other formats once the bridge supports downloading them. Add direct text editing with explicit **Edit** and **Save**, scoped by ResOS, with a revision check that preserves the draft if Linux changed the file. Let an authorized user save an annotated PDF as a new project file. Keep PDF page extraction and reordering, and file rename and move, as separate decisions.

### PDF markup

Open a PDF from the paired ResOS project's file browser or import one through the project's **PDF Library**. BoardGPT saves a local copy with editable ink files for each page. Use a finger to pan or pinch to zoom while drawing with Apple Pencil. **Export annotated PDF** saves a separate copy with the drawing rendered onto each page. When a project PDF changes on Linux, opening the new bytes creates a fresh copy. Previously marked-up revisions remain in the library.

**Ask about this page** opens the PDF's linked project chat and attaches a snapshot of the displayed page with its ink. Review the attachment in the composer before pressing **Send**. Later questions can attach any page of that PDF to the same chat. The chat's **Open linked PDF** action returns to the editable copy on the iPad. ResOS stores the conversation and sent snapshots. BoardGPT keeps the PDF library, editable ink, and file-to-chat link on the importing iPad.

## Main chats and discussion layers

Use **Hide sidebar** on iPad to give the current chat the full workspace. **Show sidebar** restores the previous columns while the conversation and its draft stay open.

A project opens to its main chats. Tap a main chat to read it. Use its discussion button or long-press the row to reveal immediate children. Open deeper layers from a child row. A discussion remains a separate conversation with its own draft state, runs, and canvas. Inside a chat, selection creates or reopens a linked discussion, and **View source** jumps back to the anchored passage.

## Live replies and saved inputs

ResOS receives incremental output from Codex and saves the answer as it arrives. BoardGPT subscribes to the active run and can reconnect to its saved state by ID. The run panel can include tool activity, token counts, and a reasoning summary when Codex sends those events. A reply's **Context used** action shows the saved input for that particular run, its source passages, history, attachment indicator, and input budget. The panel distinguishes the bridge's text budget in bytes from the Codex runtime's usage in tokens.

The ThinkPad stores chat turns, run records, selected source passages, and sent screenshots. The iPad stores editable ink and drawing preferences. Draft text, a picked image before sending, and the connected session are held in memory in this version.

## Where projects live

Pick a home when creating a project. Its chats, side discussions, ink, and attachments share that home. Both clients display the project's home and whether their latest changes have synced.

| Project home | Authoritative copy | How you open it | When Linux is off |
| --- | --- | --- | --- |
| **Local** | ResOS on your Linux machine | In ResOS or from a paired iPad that can reach the host | The iPad can open previously cached content and save offline drafts and ink. Sync and Linux-hosted runs wait for the host. |
| **Cloud** | BoardGPT's private, account-scoped cloud storage | From a signed-in BoardGPT or ResOS client | History and sync remain available. Sending a prompt requires an available inference runtime. A coding run bound to Linux waits for that host. |

The iPad keeps a durable cache and a queue of unsynced changes for either home. A newly installed client gets cloud projects after sign-in. It gets local projects after pairing with and reaching the Linux host. Local projects are backed up through ResOS. A local project can still send explicitly chosen context to a model service when you ask the AI a question. Project storage and model processing are separate settings.

**Storage in the iPad prototype.** ResOS owns the chat, discussion tree, runs, and sent screenshots. BoardGPT autosaves editable PencilKit strokes in iPad app storage, keyed by paired host, project, and conversation. The sync phase will add versioned ink references and store the referenced assets alongside the notebook. The existing project folders remain on Linux under the user's control. Backups include the notebook records and referenced assets. [ResOS notebook storage](https://github.com/ReplicaWormhole/ResOS/blob/main/docs/decisions/0002-notebook-storage.md)

**Cloud phase.** Implement the same logical notebook interface over an account-scoped service with a database for message history and an object store for ink and images. A managed relational database and private object storage are the proposed defaults. Sign-in grants access to the user's projects. A paired Linux runner gets only the project and job access needed to execute its assigned runs. The proposed cross-home operation is **Copy to cloud**, which previews the project's scope and creates a separate project containing its branch tree, revisions, and referenced media. Repository files and Linux bindings require their own setup. Decide on a move operation after copy and recovery are proven.

## Records and revisions

Each message revision stores one UTF-8 source string. The clients render Markdown and LaTeX from that string, including inline `\( … \)` and display `\[ … \]` math. Rendering maps displayed content back to source ranges. A selection that crosses prose and math uses one source range. If the renderer exposes a formula as one selectable unit, map that selection to the full delimiter span so the saved quote renders correctly. Quoted passages use the same renderer. Copy as source returns the original text and delimiters.

| Record | What it stores |
| --- | --- |
| Project | Stable ID, title, storage home, and optional Linux runner binding. A local repository path is kept on its host. |
| Conversation | Stable ID, project ID, and optional parent conversation and source anchor. A top-level chat has no parent. Side discussions may nest. |
| Message revision | Stable message ID, revision ID, author, source string, and attachment references. Edits create revisions. |
| Source anchor | Message and revision IDs, a range in the source string expressed as zero-based, end-exclusive UTF-8 byte offsets on character boundaries, and the captured source quote. The quote remains viewable if the current text changes. |
| Ink | One editable PencilKit drawing per conversation, stored in the chat page’s coordinate system. Discussion IDs address separate drawings. |
| Attachment | Image asset, media type, and optional source reference. A sent message pins the uploaded image. |
| Run | Conversation and prompt IDs, resolved input references, model and execution settings, status, and outputs. A retry records a new attempt against the saved input. |

Reopen a discussion at its original revision if the live passage changed. The iPad uses a consistent layout width and text metrics for the live chat page. A narrower window scales the page and ink together. Scrolling and adding replies at the end preserve existing page coordinates. The prototype stores page coordinates. Edits to earlier messages can shift the text underneath, so anchoring strokes through revisions is a separate milestone. Previous per-message drawings remain accessible from a toolbar menu.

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

- Write across two replies and the space between them. Scroll away and back, add a reply, and reopen the conversation. Verify the strokes still align. Open a nested discussion and verify it has a separate canvas.
- Attach an iPad screenshot through the composer. Send it with a question from the relevant discussion and verify the saved run includes the image and source quote.
- Reopen the sent image on Linux. Edit the original ink and verify the earlier attachment still shows what was sent.

### Milestone 3 Reliable daily use

- Choose an existing folder or create a new one under the Linux directory shared by ResOS, then link it as a project. Create a top-level chat from the iPad and open it from the project sidebar. Browse the linked project, preview UTF-8 files, and create folders and empty files where ResOS allows writes. Reopen the app and reconnect with a Keychain-backed device token.
- Keep a draft and ink while Linux is unreachable. Reconnect and verify the changes sync once. Edit a source message and verify its old quote and ink still resolve.
- Disconnect during a run, reconnect, and resume checking that run. Verify one prompt and one run are present after reconnecting.

### Milestone 4 Coding from a discussion

- Switch the composer from **Ask** to **Edit project** for one message in an approved Linux project. Verify that the agent can create a file there, the next message defaults to **Ask**, and a write run can be stopped from the iPad.
- Start a coding run from a discussion in a project bound to Linux. Review any requested approval on iPad and inspect the diff or test results in the originating discussion.
- Verify that the coding run uses the Linux host's ChatGPT-backed Codex session and that the app sends the selected context described in the run record.

### Later SSH terminal access

Explore opening an interactive SSH terminal on the paired Linux host, starting in the selected project's directory. Keep SSH authentication separate from ResOS pairing. Define host verification and session behavior before adding it to the iPad workspace.

### Cloud phase

- Create a private cloud project on one device and open it from a second signed-in device while Linux is off. Confirm the branch tree, ink, and images sync. Test an image-backed prompt from the iPad once direct iPad inference is verified.
- Start a project-bound Linux job while the runner is offline. Show the queued state, execute once when the runner reconnects, and show the same result on both clients.

The cloud provider, account sign-in, and relay for reaching a local host from outside the home network remain design decisions. The first release pairs over a network that already lets the iPad reach Linux.
