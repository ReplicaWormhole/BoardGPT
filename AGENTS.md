# BoardGPT contributor conventions

## Scope

- Make the smallest complete change that fixes the reported problem or delivers the requested behavior. Every changed file and hunk should serve that purpose.
- Read the affected code and check `git status --short` before editing. Preserve unrelated work from the user and parallel threads.
- Follow the nearby Swift and SwiftUI patterns. Reuse existing types and helpers where they fit. Keep logic at its point of use until there is a clear reason to extract it.
- Keep cleanup, renames, formatting, dependency updates, and configuration changes out of feature and bug-fix diffs unless the fix depends on them.

## Repository layout

- Open [BoardGPT.xcodeproj](BoardGPT.xcodeproj) and use the `BoardGPT` scheme. The project's synchronized groups map [BoardGPT/](BoardGPT/) to the iPad app, [BoardGPTTests/](BoardGPTTests/) to unit tests, and [BoardGPTUITests/](BoardGPTUITests/) to UI tests.
- The app's SwiftUI workspace and bridge client live in [BoardGPT/](BoardGPT/). The bundled WebKit timeline, rich-text renderer, and fonts live in [BoardGPT/ChatRenderer/](BoardGPT/ChatRenderer/). The offline sample fixture ships with the app. Bridge test fixtures live in the unit-test target.
- [scripts/](scripts/) holds development helpers. [work/](work/) holds reference artifacts.
- Use [NEXT-IPAD.md](NEXT-IPAD.md) for the active iPad backlog and [HANDOFF.md](HANDOFF.md) for the implementation handoff and pilot milestones.

## BoardGPT and ResOS

- Use [SPEC.md](SPEC.md) for product behavior and the [ResOS bridge](RESOS-BRIDGE.md) and [discussion bridge](DISCUSSIONS-BRIDGE.md) for wire contracts.
- Before implementing any feature, update [SPEC.md](SPEC.md) and any other affected documentation, including bridge contracts when applicable, to describe the intended behavior.
- Preserve existing notebooks and compatibility with older bridge versions. When changing the contract, update the affected fixture and check both sides of the interface.

## Security

- Review security impact for every change. For pairing, authorization, storage, networking, or agent execution, check the affected trust boundaries and error paths. Enforce access on the server, validate input at the boundary, and use the minimum permissions needed.
- Keep device tokens in Keychain. Keep credentials and private notebook content out of logs, fixtures, and committed files.
- Run secret scanning and dependency vulnerability checks on each pull request and on a recurring CI schedule so newly disclosed issues are caught between changes. Monitor alerts and triage failures promptly. Report gaps in automated coverage and any unresolved security findings before release.

## Verification and review

- Before handing off a code change, review the diff against the request. Remove incidental edits and check the normal workflow and the failure case being fixed.
- After implementing a feature, check the finished behavior against the spec and all affected documentation. Resolve any discrepancies before handing off the change.
- Run the relevant test suites and cover success, failure, and recovery paths. Add a focused regression test when existing tests miss the failure. For security-sensitive changes, test denied access and invalid input alongside the successful path.
- Run the full automated suite before release. Verify cross-repo changes end to end against ResOS. Use a physical iPad when the behavior depends on Apple Pencil, device lifecycle, or the live ResOS connection.
- In a requested code review, lead with actionable findings in severity order. Give a file and line, the conditions that trigger the issue, and its impact. Say when there are no findings and identify any material verification gaps.
- Report what you changed, what you verified, and any checks you could not run.
