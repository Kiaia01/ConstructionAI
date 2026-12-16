# Shared repository instructions

These instructions apply to work across Database Architecture, Document Management, CRM, Blueprint/AI Estimating, and other Construction AI workstreams.

## Before changing files or environments

- Inspect the current branch, commit, staged and unstaged changes, and untracked files. Do not assume another thread's uncommitted work is present.
- Read [architecture decisions](docs/architecture/DECISIONS.md), [current state](docs/architecture/CURRENT_STATE.md), [architecture notes](docs/ARCHITECTURE.md), and the relevant phase checkpoint, implementation plan, or service documentation before changing a workstream.
- Follow the user's current authorization and scope. Treat checkpoint evidence as applying only to the files and environment recorded there.

## Preserve approved foundations and work

- Preserve the validated Phase 1E database model, Phase 1F Document Management foundation, and Phase 1G label configuration. Do not create a competing architecture or change a validated security or versioning contract without explicit review and local validation.
- Keep the active CRM and its original migrations distinct from the candidate database package until an integration or migration milestone is authorized.
- Keep the blueprint-processing engine as a separate module. Integrate through its documented boundaries; do not fold other modules into its validation flow or refactor it incidentally.
- Preserve unrelated staged, unstaged, and untracked work. Stage explicit files for commits; never use broad staging to sweep up another workstream's artifacts.

## Environment and Git boundaries

- Do not connect to or change hosted databases, deploy, or push to GitHub without explicit authorization for that action.
- Run database validation only in an authorized isolated disposable environment. Never direct candidate test commands at a hosted project or the active CRM database.
- Do not print, commit, or copy credentials, local environment files, generated secrets, or private data into documentation or tests.
- Do not install dependencies or alter shared environments unless authorized.

## Shared documentation

- When an authorized milestone completes, update `docs/architecture/CURRENT_STATE.md` with what changed, validation evidence, integration status, and remaining work.
- Add a decision to `docs/architecture/DECISIONS.md` only when it is explicitly approved. Mark proposals and unresolved questions separately; do not turn an implementation detail into a product decision.
- Keep detailed designs and test evidence in their owning documents. Link to those documents instead of duplicating long specifications here.
- Preserve historical checkpoint evidence. Add a new checkpoint for a new milestone rather than rewriting a prior milestone's results.
