# AeroScience development

## Source and publication

- Verify the repository, authorized branch, local changes and upstream refs before work. Start a new release branch from the declared accepted tag and commit. Preserve existing edits, research, preferences, user storage paths and prior release assets.
- Commit and push directly to the development branch named in the owner’s task. Checkpoint pull requests, release tags, publication, production changes and integration into `main` require separate authorization. Use normal fast-forward pushes and retain existing work.
- Validate locally on Windows first using the project’s [local development workflow](docs/roadmap/v0.8.2-local-development.md). Match validation breadth to the change. Use focused research, compilation and prototype checks where runtime behavior is unchanged. Inspect workflow triggers and use `[skip ci]` for local-only development pushes when appropriate. Dispatch hosted Actions only with explicit authorization.

## Test and release evidence

- Use isolated development and test profiles with disposable data. Run automated browsers headlessly by default. Open interactive windows only for a check that needs them. Close test-owned tabs, contexts, processes and temporary servers on completion or failure. Preserve diagnostics and leave user applications and simulator sessions alone.
- Record the exact version, source commit, validated environment, commands, results, and failed, skipped, unavailable or unfinished checks in the completion report. Keep fixture success, documented feasibility, actual simulator observations and installed acceptance distinct. A documentation-only receipt commit may follow exact-source validation. Name both identities when they differ.
- Keep durable completion reports and the version-specific index on GitHub under `docs/development/`. Link research, scope, dependencies and evidence that reviewers can access from the authorized branch. Redact personal paths, data, credentials, SDK assets and private diagnostics. Keep machine-local receipts outside Git and summarize shareable facts in the report.
- Beta distribution uses engineering evidence and known limitations without mandatory owner acceptance checklists, screenshots, questionnaires or personal scientific flights. Record genuine simulator checks still needed and who may exercise them under the authorized release scope.

[v0.9.0 development index](docs/development/v0.9.0/README.md)
