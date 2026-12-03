# BoardGPT product handoff and implementation prompt

Copy the prompt below into a new Codex thread with access to BoardGPT and ResOS.

## Prompt

Take over BoardGPT and ResOS as the product engineer responsible for getting them ready for a research lab pilot. Start by checking what is implemented, what is deployed, and what was verified. Use the acceptance checks below to decide when a milestone is ready.

### Next iPad session

Start with the color pass below. Use [NEXT-IPAD.md](NEXT-IPAD.md) for subsequent BoardGPT work. Check open items against the code and deployed bridge, then implement them in focused slices. Include any required ResOS changes and verify both sides of the bridge when a slice touches the contract. Close each checkbox once its implementation or verification is complete. Use the milestones below for the wider pilot work.

### Next task on iPad · Monet-inspired color

The graphite palette is the baseline for comparison. The new palette uses pale sage in Light appearance and deep blue-green in Dark, with muted violet accents. The aim is a quiet notebook that is pleasant to spend time in. [Claude Monet, *Water Lilies* (1906), Art Institute of Chicago](https://publications.artic.edu/node/135621)

- Start with color, surface fills, borders, and shading. Try a pale green-gray or warm off-white canvas in light mode, and a deep blue-green canvas in dark mode. Explore muted violet or dusty rose in small accents and selected states. Treat these as directions to compare on the iPad.
- Carry the palette through the chat canvas and grid, sidebar, composer, user bubbles, Pencil toolbar, typed notes, and selection menus. Use gentle tonal steps between surfaces. Keep the writing area quiet so long derivations, equations, links, and handwriting are easy to read. A subtle wash is worth trying around the chrome or margins.
- Start with `BoardPalette` in [BoardGPTApp.swift](BoardGPT/BoardGPTApp.swift) and the CSS colors in [chat-timeline.html](BoardGPT/ChatRenderer/chat-timeline.html). Update [SPEC.md](SPEC.md) before the styling changes. Preserve chat typography metrics, canvas geometry, interactions, and storage so existing ink stays aligned.
- Compare before-and-after screenshots of the same sample chat in light and dark mode. Review a long math answer, grid, visible ink, typed notes, composer, and active selection on the iPad, including a zoomed-out view. Check portrait and landscape. Use those comparisons to review palette and contrast with the user before broadening the styling pass.

The functional baseline is BoardGPT commit `eff65d7` on `main`, with the live ink move fix installed and launched wirelessly on the paired iPad. All 16 unit tests and the simulator move, copy, crop, and undo test passed. The hands-on Apple Pencil check after scrolling and zooming is still open.

### Product and first customer

BoardGPT is an iPad research workspace for theoretical science. Researchers can read and annotate mathematical work, branch from an exact passage, and use Codex on a paired Linux machine with access to a chosen project. The first customer is a small lab with a shared Linux host and at least two researchers working on separate projects. Treat that as a product assumption to validate during the pilot.

The signature workflow is a researcher circling a step in a derivation, opening a discussion from that step, running a check on Linux, and saving a finding that a colleague can inspect and continue later. A colleague should be able to recover the original equation, assumptions, inputs, outputs, and next open question without rereading the chat. Preserve the live Pencil canvas and simple composer as this workflow grows.

### Repositories and current baseline

- BoardGPT is the SwiftUI iPad app in `/Users/yuliiadronova/Desktop/BoardGPT`. Start with `AGENTS.md`, `SPEC.md`, `RESOS-BRIDGE.md`, and `DISCUSSIONS-BRIDGE.md`.
- ResOS is the Electron and TypeScript companion on `resos-ubuntu` in `/home/lev/Documents/ChatGPT/resos`. Start with its `AGENTS.md`, `docs/SPEC.md`, `docs/ROADMAP.md`, and `docs/boardgpt-bridge/RESOS-IMPLEMENTATION.md`.
- BoardGPT includes Keychain-backed pairing, streaming and run reconnection, passage-based discussions, local Pencil ink, and screenshot attachments. Confirm which optional features the installed bridge advertises before running paired tests.
- The composer defaults to **Agent** where ResOS grants project writes and remembers the mode per chat. **Chat** uses the read-only route. The updated ResOS policy scopes shell writes to the project, enables shell networking and live web search, and disables escalation for project-write runs. A stopped run can leave edits it already made. The current bridge uses an owner bearer credential with broad access to registered projects. A lab pilot needs separate device identities and narrower grants.
- Check the working trees and running ThinkPad service separately. [NEXT-IPAD.md](NEXT-IPAD.md) records the pending bridge rollout and paired checks. Rerun the relevant checks for each candidate.
- Editable Pencil ink is currently device-local. Cloud projects, durable cross-device sync, independent desktop-free hosting, and direct iPad inference appear in the draft spec as future designs. Keep SSH terminal access deferred until its own milestone.

### First milestone for a lab pilot

**Make the installed version reproducible.** Inspect both working trees and the running bridge, then inventory the changes required to reproduce the installed behavior. Preserve unrelated changes and local data. Record source revisions or patch checksums, package checksums, compatibility between client and host, and the tested install and rollback procedure. Produce a versioned candidate and a rollback artifact from a known baseline. Report which checks require the physical iPad or administrator access. Keep test fixtures and release checks separate from live notebooks and signing credentials.

**Ship revocable device pairing.** Reuse the existing Keychain and HTTPS bridge. Add a host-approved way to issue an individual credential to an iPad and grant access to selected projects. Give an approved device read access by default. Scope write access separately and enforce it on every **Agent** submission. Permission checks belong in ResOS. Apply them consistently to listing, direct reads, downloads, existing streams, workspace mutations, run creation, and stop requests. Keep folder registration and permission administration under explicit host-side grants. A device with access to one project must be unable to add another project to its own scope.

Implement a compatible transition for the existing owner credential. Make the migration and rollback behavior explicit before changing its scope. Define what happens to queued and in-flight writes when permission is revoked. Recheck grants before queued work starts and record whether a running action was stopped or had already made changes. Keep audit records for pairing, revocation, scope changes, agent write requests, and outcomes. Record who or which device acted, the project, time, action, and result. Exclude credentials, research prompts, tool output, and file contents from ordinary operational logs.

The first milestone passes when a fresh installation can pair and resume after relaunch, a backed-up test notebook can be restored with its original IDs and source links, and two fixture devices with different grants are demonstrably isolated. Test direct identifier access, downloads, project registration, write retries, revocation during a stream, stale credentials, and permission changes while jobs are queued. Show the upgrade and rollback working with a copied notebook. Run client and host checks in CI, including secret scanning and dependency vulnerability checks on pull requests and on a recurring schedule.

### Research milestone after pairing

Deliver one complete workflow with a sanitized theoretical-science example. Start from an equation or figure, annotate it, open a passage discussion, run a symbolic or numerical check on Linux, and attach an inspectable artifact. Let the researcher pin a short finding in the main investigation with links to the exact source revision and run. Record the assumptions, parameters, input and output references, and whether the finding is a derivation under stated assumptions, a numerical check, a counterexample, or an open question. Preserve a failed check when it explains why an approach was abandoned. Require a researcher to review the wording before a finding enters the project record.

Reuse the existing records for source anchors and runs. Keep provenance when a message changes, a plot is replaced, or a calculation is repeated. Give a project write run a reliable review surface for the files it changed and the checks it ran. Attribute those changes to that run while preserving pre-existing work in the project. For durability, start with restoring a project export, then add persistent drafts and reconnect handling. Extend ink and attachment sync only after revisions, conflict behavior, and recovery are tested.

For acceptance, close and reopen the app and have a second researcher resume from a saved finding. They should locate the source, explain its scope, inspect the experiment, and rerun it with one changed parameter while retaining the earlier result. Track time to resume, failed handoffs, duplicate runs, and recovery outcomes during the pilot. Keep the workflow understandable at iPad widths where project and file actions may move into a toolbar menu.

### Enterprise rollout

Use pilot feedback to choose the hosting and administration model. Prepare a repeatable private deployment with supported-version checks, backups and restore drills, an upgrade and rollback procedure, and a short operator runbook. Measure uptime and run recovery before setting reliability targets. Use minimal telemetry with clear data boundaries and retention. Document what stays on Linux, what is visible to a model provider, and what users can export or delete.

Add organization identity, role administration, audit export, and retention policy when a customer and deployment model require them. Before enabling shared or hosted projects, verify tenant isolation across projects, search, stored artifacts, background work, and exports. Treat identity, runner permissions, and model billing as separate boundaries. Evaluate SSO, managed device distribution, hosting, and procurement requirements against real pilot needs. Base security or compliance claims on verified changes and the scope of the deployment.

### How to execute the handoff

Start with a short status report based on both repositories and the running system. List the baseline evidence, the first bounded implementation slice, and the checks that will prove it. Then implement that slice and run the checks before expanding scope. Prefer focused diffs, reuse existing code, preserve data and old clients during rollout, and defer broad rewrites. Use isolated fixtures for write tests. Keep the live service available while testing, require explicit authorization for production cutover, and surface any administrator or signing step early.

For every milestone, report the resulting user workflow, the exact checks that ran, their outcomes, any gaps, the deployment state, and the next decision. When a test fails, fix the product or the test fixture and rerun it. Treat the milestone as complete once its observable acceptance conditions hold.
