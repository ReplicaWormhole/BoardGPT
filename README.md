# BoardGPT

BoardGPT is an iPad workspace for working through AI answers by hand. Read math in a chat, write directly on the conversation with Apple Pencil, and start a side discussion from the exact passage you want to explore.

## Demo

![BoardGPT demo showing nested discussions, saved highlights, and handwritten ink](docs/media/boardgpt-demo.gif)

<details>
<summary>Video player with timeline (GitHub web)</summary>

<video controls src="https://github.com/user-attachments/assets/e88a8e23-f398-413d-938f-e224b3de96a9"></video>

</details>

The least-squares walkthrough uses prewritten replies to show three levels of side discussions and two questions branching from the same reply. Tap **View source** to go back one level, then tap a highlighted passage to reopen its discussion. Ink stays with the discussion where you drew it.

## What you can do

- **Work on the conversation.** Read Markdown and LaTeX, write over replies, add typed notes, and extend the canvas with extra paper. Jump between pages or export the annotated conversation as a PDF.
- **Explore a specific step.** Quote a selected passage in your current draft or open a separate discussion. The source stays linked so you can jump back to where you left off.
- **Read and mark up documents.** Annotate PDFs, then attach a page snapshot or selected excerpt to a question.
- **Connect to a Linux project.** Pair with ResOS to browse linked project files and run Codex on the Linux host. Available actions depend on the bridge version and project permissions.

## Run locally

1. Open [BoardGPT.xcodeproj](BoardGPT.xcodeproj) in Xcode and choose the **BoardGPT** scheme.
2. Select an iPad running iPadOS 18.2 or later, or an iPad simulator with a matching runtime. For a physical iPad, configure signing for your development team.
3. Build and run. Tap **Open sample conversation** to try the notebook offline.

To use live Codex, enter the HTTPS origin of a reachable ResOS bridge and a ResOS device token under **Connect to Linux**. The iPad must trust the bridge’s TLS certificate. BoardGPT stores the token in the device Keychain, and Codex runs on the Linux host. See the [ResOS bridge setup and contract](RESOS-BRIDGE.md).

## Project docs

- [Product spec](SPEC.md)
- [Discussion bridge contract](DISCUSSIONS-BRIDGE.md)
- [iPad backlog](NEXT-IPAD.md)
