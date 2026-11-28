# BoardGPT product handoff and implementation prompt

Copy the prompt below into a new Codex thread with access to BoardGPT and ResOS.

## Next iPad session

- Add pinch-to-zoom to the chat canvas so equations and handwritten annotations can be enlarged together. Verify that ink stays aligned while zooming and panning.
- Fix the pencil options. The user reports that they still do not respond on the physical iPad running build 5, although toolbar taps passed in the simulator. Reproduce on the iPad and verify that tapping a tool opens its options and that selecting a color, width, or eraser setting visibly changes the active tool.

## Prompt

Take over BoardGPT and ResOS as the product engineer responsible for getting them ready for a research lab pilot. Start by producing a reproducible baseline of the version in use and implementing revocable, project-scoped iPad pairing. Then work through the milestones below in order, using the acceptance checks to decide when a milestone is ready.

### Product and first customer

BoardGPT is an iPad research workspace for theoretical science. Researchers can read and annotate mathematical work, branch from an exact passage, and use Codex on a paired Linux machine with access to a chosen project. The first customer is a small lab with a shared Linux host and at least two researchers working on separate projects. Treat that as a product assumption to validate during the pilot.

The signature workflow is a researcher circling a step in a derivation, opening a discussion from that step, running a check on Linux, and saving a finding that a colleague can inspect and continue later. A colleague should be able to recover the original equation, assumptions, inputs, outputs, and next open question without rereading the chat. Preserve the live Pencil canvas and simple composer as this workflow grows.

### Repositories and current baseline

- BoardGPT is the SwiftUI iPad app in `/Users/yuliiadronova/Desktop/BoardGPT`. Start with `AGENTS.md`, `SPEC.md`, `RESOS-BRIDGE.md`, and `DISCUSSIONS-BRIDGE.md`.
- ResOS is the Electron and TypeScript companion on `resos-ubuntu` in `/home/lev/Documents/ChatGPT/resos`. Start with its `AGENTS.md`, `docs/SPEC.md`, `docs/ROADMAP.md`, and `docs/boardgpt-bridge/RESOS-IMPLEMENTATION.md`.
- The installed workflow includes Keychain-backed pairing, streaming and run reconnection, saved input inspection, passage-based discussions, local Pencil ink, and screenshot attachments. It also includes picking or creating a shared Linux folder, linking it as a project, browsing and previewing text files, creating empty files and folders where allowed, and creating chats.
- The composer defaults to read-only **Ask**. **Edit project** authorizes a single run for an allowed project. ResOS scopes writes to the project and disables command network access and escalation for these runs. A stopped run can leave edits it already made. The current bridge uses an owner bearer credential with broad access to registered projects. A lab pilot needs separate device identities and narrower grants.
- The latest checked ThinkPad package was the folder-picker build and its bridge was active. At handoff, both working trees contained uncommitted changes that include deployed functionality. Reproducing the installed build requires capturing those changes alongside the committed revisions. The latest folder milestone passed 38 ResOS tests and a simulated end-to-end folder and file flow. The deployed endpoints were checked separately. Treat those results as baseline evidence and rerun the relevant checks for each new candidate.
- Editable Pencil ink is currently device-local. Cloud projects, durable cross-device sync, independent desktop-free hosting, and direct iPad inference appear in the draft spec as future designs. Keep SSH terminal access deferred until its own milestone.

### First milestone for a lab pilot

**Make the installed version reproducible.** Inspect both working trees and the running bridge, then inventory the changes required to reproduce the installed behavior. Preserve unrelated changes and local data. Record source revisions or patch checksums, package checksums, compatibility between client and host, and the tested install and rollback procedure. Produce a versioned candidate and a rollback artifact from a known baseline. Report which checks require the physical iPad or administrator access. Keep test fixtures and release checks separate from live notebooks and signing credentials.

**Ship revocable device pairing.** Reuse the existing Keychain and HTTPS bridge. Add a host-approved way to issue an individual credential to an iPad and grant access to selected projects. Give an approved device read access by default. Scope write access separately and keep the explicit per-message **Edit project** choice. Permission checks belong in ResOS. Apply them consistently to listing, direct reads, downloads, existing streams, workspace mutations, run creation, and stop requests. Keep folder registration and permission administration under explicit host-side grants. A device with access to one project must be unable to add another project to its own scope.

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
