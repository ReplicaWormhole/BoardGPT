# Next BoardGPT iPad session

- [x] Verify pinch-to-zoom and the original Pencil options fix on iPad.
- [x] Align tool options with the docked toolbar on every edge.
- [x] Show expandable, native SwiftUI run activity above the composer and remove the per-reply saved-input display.
- [x] Use **Agent** and **Chat** modes. Default to **Agent** where ResOS authorizes project writes and remember the choice per chat.
- [x] List available models by name and send the selected model ID explicitly.
- [ ] Verify the side-docked options and live activity on a physical, paired iPad.
- [x] Use Latin Modern Roman for LaTeX-style chat prose and preserve the layout of previously annotated chats.
- [ ] Bring the ChatGPT app's Codex interaction flow to the ResOS desktop chat first, then expose it to BoardGPT through the bridge. Keep the composer usable during a run so users can steer the active turn or queue a follow-up for the next turn. Show which messages were sent as steering and which are queued. Surface Codex questions and approval requests in the originating chat and let users respond within the run's project permissions. Restore queued messages and pending requests after reconnecting.
- [ ] Let users rename a chat from within the chat view.
- [ ] Add a page overview button at the top right of the chat. Open a scrollable thumbnail sidebar that highlights the current page and lets users tap any page to jump to it.
- [ ] Add a PDF export action at the top right of the chat. Export the full chat, including visible ink annotations, and open the standard iPadOS share sheet for destinations such as Save to Files, AirDrop, and Mail when available.

## Project files and documents

See [Project files and documents](SPEC.md#project-files-and-documents) for the reader behavior and file requirements.

- [ ] Verify full-screen reading, Apple Pencil markup, and linked-PDF reopening on a physical, paired iPad.
- [x] Add rendered Markdown alongside source, links from LaTeX source to available compiled PDFs, and zoomable image previews.
- [x] Add **Share** and **Open In** for other file formats once ResOS can download them through the bridge.
- [x] Add explicit **Edit** and **Save** for text files. ResOS checks write permissions and the file revision, and BoardGPT preserves the draft if the Linux file changes.
- [x] Let authorized users save an annotated PDF as a new project file.
- [x] Define PDF page extraction and reordering.
- [x] Define project file rename and move.
- [ ] Roll out the updated ResOS bridge before using file downloads and project saves on the paired iPad.
