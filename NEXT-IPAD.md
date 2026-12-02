# Next BoardGPT iPad session

## Next priorities

1. [x] Apply the Monet-inspired palette to the iPad workspace. The chat canvas, grid, sidebar, composer, Pencil toolbar, and selection states use the new colors.
   - [ ] Review the Light and Dark palettes on the physical iPad in portrait and landscape. See the [design handoff](HANDOFF.md#next-task-on-ipad--monet-inspired-color).
2. [x] Expand file discussions into a two-way workflow. From a file, start a discussion or add the file to an existing chat. Show each linked file as a tappable item in the chat, with its name and optional page, line, or selected excerpt. Reopen the source from the chat and return to the same conversation. Reuse the existing linked-PDF flow and extend it to supported text files such as Markdown, LaTeX, and code. Keep the file reference with the chat across relaunches.
3. [x] Add deletion to long-press menus in the workspace sidebar. Long-press a chat for **Delete chat**, a nested discussion for **Delete discussion**, or a project in the sidebar's project picker for **Delete project**. Confirm what happens to the selected item and any chats, replies, or discussions it contains before proceeding. Deleting a nested discussion keeps its parent and siblings available. Keep the underlying Linux folder and files when deleting a linked project from BoardGPT. Refresh the sidebar, search, and Recent answers after deletion.
4. [x] Give agents access to handwritten chat context. Reuse the chat PDF renderer to capture the text and Pencil ink together. Keep a reference in the conversation metadata to the latest versioned PDF on the paired ResOS host. Refresh it automatically after new messages, completed replies, or saved drawing changes. Group rapid updates in the background and refresh pending changes before an agent uses them. Let users ask about the current page or selected ink directly from the canvas, with a preview of the included context. Pass the relevant pages or regions in a form that preserves the drawings, and record the exact revision used by the run. Keep Pencil ink editable on the iPad and scope access to the current project and chat. Verify that the agent can explain a handwritten derivation without a manual screenshot and that later edits leave earlier runs linked to the version they saw.
5. [x] Let users zoom the chat canvas out below its fitted page view. Scale the chat and Pencil ink together, and provide writable space beside and below the conversation so the canvas extends beyond the A4-style page view. Keep existing strokes aligned when zooming, panning, and reopening the chat. Include ink written outside the original page bounds in PDF exports and agent context.

## Interactive chat canvas

- [x] Apply the graphite visual palette to the chat workspace, including the sidebar, composer, Pencil tools, and selection menu. Review the dark canvas and light selection menu on the simulator.
- [ ] Let the agent insert drawings and diagrams as canvas objects. Start with drawings the user can select, move, resize, and annotate with Apple Pencil, then extend the same interaction to other agent-created objects. Keep drawings with the conversation so both the user and agent can refer back to them in follow-ups.
- [ ] Let users move and resize individual question and answer blocks on the canvas. Save their positions and sizes per conversation, preserve the original message order for follow-ups, and keep linked discussions and existing Pencil annotations usable after layout changes.
- [x] Keep new questions and replies clear of handwritten and typed notes, including questions with an annotated page attached. Give each message space below the current work by default, extend the canvas as needed, and keep existing notes and strokes in place. Allow users to move a reply afterward.
- [x] Use **Text** to write and edit broad notes directly on the canvas. Preserve typed line breaks, render Markdown and LaTeX when editing ends, and use **Select** to move a note or drag its right edge to reflow it. Save the source and geometry with the conversation, include the rendered note in PDF export, and let users use notes as context for a chat question.
- [x] Add proportional scaling and cut to ink selections. Paste editable strokes between BoardGPT chats and PDF pages while the app is running.
- [ ] Verify inline note editing with a hardware keyboard and resize handles with Apple Pencil on a physical iPad.
- [x] Float the composer over the chat canvas. Keep it within reach near the bottom and above the keyboard when typing. Continue the paper background behind it and let users pan and draw in the space beside and below it. Keep the latest message reachable with the composer visible.
- [x] Fix the blank band in the chat paper background. Plain, ruled, and grid paper cover the full writable canvas, including space revealed by zooming out. The simulator verified the zoomed-out grid and a stroke beside the composer.

## Chat and iPad verification

- [x] Show a menu next to a selected chat passage with **Add to chat**, **Copy**, **Ask in side chat**, and **Select All**. Add the source as a removable quote in the current draft. Keep the existing behavior for reopening saved discussions.
- [x] Verify pinch-to-zoom and the original Pencil options fix on iPad.
- [x] Align tool options with the docked toolbar on every edge.
- [x] Show expandable, native SwiftUI run activity above the composer and remove the per-reply saved-input display.
- [x] Use **Agent** and **Chat** modes. Default to **Agent** where ResOS authorizes project writes and remember the choice per chat.
- [x] List available models by name and send the selected model ID explicitly.
- [x] Verify that tool options align with the toolbar when docked at each edge on a physical iPad.
- [x] Install and launch BoardGPT build `f932f2f` on the physical iPad.
- [x] Install and launch the functional backlog build on the physical iPad with ResOS `7146e30` deployed.
- [ ] Verify live activity on a physical, paired iPad.
- [x] Use Latin Modern Roman for LaTeX-style chat prose and preserve the layout of previously annotated chats.
- [x] Fix Markdown pipe-table rendering in chats and discussions. Use the round-robin example from the iPad screenshot to verify that headers and rows render as a table and LaTeX inside cells stays in the correct column.
- [x] Support steering, queued follow-ups, and pending Codex questions and approvals in the ResOS desktop chat and expose them to BoardGPT. Restore the queue and pending requests from the originating chat after reconnecting.
- [x] Let users rename a chat from within the chat view when the paired bridge supports it.
- [x] Move **Rename chat** into the chat's long-press menu beside **Delete chat**, and offer **Rename chat** when tapping the title of the open chat. Remove the standalone rename pencil icon from the chat toolbar.
- [x] Use one workspace sidebar with a project picker and **Chats** and **Files** tabs. The sidebar header and the hidden workspace share one toggle. The simulator verified ordered chats, hiding and reopening the sidebar, and opening a linked document and returning to the unsent draft.
- [ ] Verify sidebar visibility when entering and leaving nested discussions.
- [x] Sort each project's chat sidebar by most recent activity, newest first. Activity in a nested discussion also moves its parent chat to the top.
- [x] Add dictation to the chat composer. Put dictated text in the draft so users can edit it before sending.
- [ ] Verify on-device dictation and the microphone permission flow on a physical iPad. Automated device checks need an Xcode Apple Developer account and a development profile for the UI test runner.
- [x] Add a page overview button at the top right of the chat. Open a scrollable thumbnail sidebar that highlights the current page and lets users tap any page to jump to it.
- [x] Add a PDF export action at the top right of the chat. Export the full chat, including visible ink annotations, and open the standard iPadOS share sheet for destinations such as Save to Files, AirDrop, and Mail when available.
- [ ] On a paired iPad, verify chat renaming and run controls after installing the updated ResOS bridge.
- [x] Verify pinch zoom and ink persistence across relaunch on the iPad simulator.
- [x] Resolve the simulator stall when opening a discussion. The simulator opened and reopened a discussion, sent a reply, started a nested discussion, and returned to its source.

## Project files and documents

See [Project files and documents](SPEC.md#project-files-and-documents) for the reader behavior and file requirements.

- [x] Revalidate cached project PDFs with ResOS and reuse unchanged files. Open the requested or last-read page and generate thumbnails when the page picker is opened.
- [ ] Measure first-open and reopen time for large or complex PDFs on a physical, paired iPad. The initial hands-on check was positive. Timed measurements remain open.
- [x] Make project file links in chat tappable. Open the file in BoardGPT's reader, jump to the referenced page or line when provided, and return to the same place in the chat with its draft intact.
- [x] Let users discuss a file with the AI from inside the reader. While reading a PDF, ask about the document, current page, or selection, keep editable notes and Pencil markup on the page, and return from the linked chat to the same reading position.
- [ ] Verify full-screen reading, Apple Pencil markup, and linked-PDF reopening on a physical, paired iPad. The simulator passed reading, finger markup, and reopening the annotated page through an isolated bridge fixture.
- [x] Add rendered Markdown alongside source, links from LaTeX source to available compiled PDFs, and zoomable image previews.
- [x] Add **Share** and **Open In** for other file formats once ResOS can download them through the bridge.
- [x] Add explicit **Edit** and **Save** for text files. ResOS checks write permissions and the file revision, and BoardGPT preserves the draft if the Linux file changes.
- [x] Let authorized users save an annotated PDF as a new project file.
- [x] Define PDF page extraction and reordering.
- [x] Implement PDF page extraction and reordering from the page overview.
- [x] Define project file rename and move.
- [x] Implement project file rename and move with permission and destination collision checks.
- [x] Install and restart ResOS build `83dc62b` on the ThinkPad. The authenticated bridge now advertises downloads, chat renaming, and live run controls.
- [x] Install and restart ResOS build `916e1c5` on the ThinkPad. The authenticated bridge returns recorded activity dates and sends HTTP 304 for an unchanged project PDF after validating its ETag.
- [x] Deploy ResOS build `7146e30`. Verified file linking, PDF revisions, project file rename, chat deletion, and project unlink against a disposable project. A live agent answered a synthetic visual question and the run retained its PDF revision.
- [ ] Verify chat and project deletion, file discussions, and handwriting questions from the physical iPad. Use disposable content for destructive checks.
- [ ] Verify file downloads and project saves from the paired iPad.

## Longer-term storage and sync

- [x] Keep opened chat images in durable iPad storage. Let users reopen them from Saved images after relaunch or while the paired ThinkPad is offline.
- [ ] Add optional private cloud backup and cross-device sync for chats, document notes, Pencil ink, and attachments. This needs an account and a private storage backend. Verify that a second device can restore the notebook and its images.
