# Next BoardGPT iPad session

- [x] Verify pinch-to-zoom and the original Pencil options fix on iPad.
- [x] Align tool options with the docked toolbar on every edge.
- [x] Show expandable, native SwiftUI run activity above the composer and remove the per-reply saved-input display.
- [x] Use **Agent** and **Chat** modes. Default to **Agent** where ResOS authorizes project writes and remember the choice per chat.
- [x] List available models by name and send the selected model ID explicitly.
- [x] Verify that tool options align with the toolbar when docked at each edge on a physical iPad.
- [ ] Verify live activity on a physical, paired iPad.
- [x] Use Latin Modern Roman for LaTeX-style chat prose and preserve the layout of previously annotated chats.
- [x] Support steering, queued follow-ups, and pending Codex questions and approvals in the ResOS desktop chat and expose them to BoardGPT. Restore the queue and pending requests from the originating chat after reconnecting.
- [x] Let users rename a chat from within the chat view when the paired bridge supports it.
- [x] Add a page overview button at the top right of the chat. Open a scrollable thumbnail sidebar that highlights the current page and lets users tap any page to jump to it.
- [x] Add a PDF export action at the top right of the chat. Export the full chat, including visible ink annotations, and open the standard iPadOS share sheet for destinations such as Save to Files, AirDrop, and Mail when available.
- [ ] On a paired iPad, verify chat renaming and run controls after installing the updated ResOS bridge.
- [x] Verify pinch zoom and ink persistence across relaunch on the iPad simulator.
- [ ] Resolve the simulator stall when opening a discussion and verify navigation back to its source.

## Project files and documents

See [Project files and documents](SPEC.md#project-files-and-documents) for the reader behavior and file requirements.

- [ ] Verify full-screen reading, Apple Pencil markup, and linked-PDF reopening on a physical, paired iPad. The simulator passed reading, finger markup, and reopening the annotated page through an isolated bridge fixture.
- [x] Add rendered Markdown alongside source, links from LaTeX source to available compiled PDFs, and zoomable image previews.
- [x] Add **Share** and **Open In** for other file formats once ResOS can download them through the bridge.
- [x] Add explicit **Edit** and **Save** for text files. ResOS checks write permissions and the file revision, and BoardGPT preserves the draft if the Linux file changes.
- [x] Let authorized users save an annotated PDF as a new project file.
- [x] Define PDF page extraction and reordering.
- [x] Define project file rename and move.
- [ ] Install and restart the updated ResOS bridge on the ThinkPad. The tested Debian package was built from ResOS commit `83dc62b` and requires administrator authentication. Verify file downloads and project saves on the paired iPad after installation.
