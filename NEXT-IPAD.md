# Next BoardGPT iPad session

- [x] Verify pinch-to-zoom and the original Pencil options fix on iPad.
- [x] Align tool options with the docked toolbar on every edge.
- [x] Show expandable, native SwiftUI run activity above the composer and remove the per-reply saved-input display.
- [x] Use **Agent** and **Chat** modes. Default to **Agent** where ResOS authorizes project writes and remember the choice per chat.
- [x] List available models by name and send the selected model ID explicitly.
- [x] Verify that tool options align with the toolbar when docked at each edge on a physical iPad.
- [ ] Verify live activity on a physical, paired iPad.
- [x] Use Latin Modern Roman for LaTeX-style chat prose and preserve the layout of previously annotated chats.
- [ ] Fix Markdown pipe-table rendering in chats and discussions. Use the round-robin example from the iPad screenshot to verify that headers and rows render as a table and LaTeX inside cells stays in the correct column.
- [x] Support steering, queued follow-ups, and pending Codex questions and approvals in the ResOS desktop chat and expose them to BoardGPT. Restore the queue and pending requests from the originating chat after reconnecting.
- [x] Let users rename a chat from within the chat view when the paired bridge supports it.
- [ ] Use one workspace sidebar with a project picker in its header and **Chats** and **Files** tabs for the selected project. Put a single sidebar toggle in the sidebar header and keep it at the top-left edge of the workspace when the sidebar is hidden. Replace the separate column controls. Hiding the sidebar gives the chat, discussion, or file the full workspace. Keep that visibility when opening nested discussions, viewing files, and going back. Reopening the sidebar restores the selected project and its last-used tab.
- [ ] Sort each project's chat sidebar by most recent activity, newest first. Activity in a nested discussion also moves its parent chat to the top.
- [ ] Add dictation to the chat composer. Put dictated text in the draft so users can edit it before sending.
- [x] Add a page overview button at the top right of the chat. Open a scrollable thumbnail sidebar that highlights the current page and lets users tap any page to jump to it.
- [x] Add a PDF export action at the top right of the chat. Export the full chat, including visible ink annotations, and open the standard iPadOS share sheet for destinations such as Save to Files, AirDrop, and Mail when available.
- [ ] On a paired iPad, verify chat renaming and run controls after installing the updated ResOS bridge.
- [x] Verify pinch zoom and ink persistence across relaunch on the iPad simulator.
- [ ] Resolve the simulator stall when opening a discussion and verify navigation back to its source.

## Project files and documents

See [Project files and documents](SPEC.md#project-files-and-documents) for the reader behavior and file requirements.

- [ ] Speed up opening large or complex PDFs. Measure time from tapping the file to seeing a readable page on a physical iPad, both on first open and on reopen. Prioritize the requested or last-read page, defer work on other pages and thumbnails, and reuse the local copy when the project file is unchanged.
- [ ] Make project file links in chat tappable. Open the file in BoardGPT's reader, jump to the referenced page or line when provided, and return to the same place in the chat with its draft intact.
- [ ] Let users discuss a file with the AI from inside the reader. While reading a PDF, ask about the document, current page, or selection, keep editable notes and Pencil markup on the page, and return from the linked chat to the same reading position.
- [ ] Verify full-screen reading, Apple Pencil markup, and linked-PDF reopening on a physical, paired iPad. The simulator passed reading, finger markup, and reopening the annotated page through an isolated bridge fixture.
- [x] Add rendered Markdown alongside source, links from LaTeX source to available compiled PDFs, and zoomable image previews.
- [x] Add **Share** and **Open In** for other file formats once ResOS can download them through the bridge.
- [x] Add explicit **Edit** and **Save** for text files. ResOS checks write permissions and the file revision, and BoardGPT preserves the draft if the Linux file changes.
- [x] Let authorized users save an annotated PDF as a new project file.
- [x] Define PDF page extraction and reordering.
- [x] Define project file rename and move.
- [ ] Install and restart the updated ResOS bridge on the ThinkPad. The tested Debian package was built from ResOS commit `83dc62b` and requires administrator authentication. Verify file downloads and project saves on the paired iPad after installation.

## Longer-term storage and sync

- [ ] Keep saved images and chat attachments in durable iPad storage so they can reopen after relaunch and while the paired ThinkPad is offline.
- [ ] Add optional private cloud backup and cross-device sync for chats, document notes, Pencil ink, and attachments. Verify that a second device can restore the notebook and its images.
