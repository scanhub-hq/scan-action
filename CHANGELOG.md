# Changelog

## 1.1.0

- Default `visibility` is now **unlisted** (was `public`). CI scans are no longer published to the Trust Registry unless you opt in with `visibility: public`.
- Pass visibility via CLI `--visibility <public|unlisted|private>` (requires `scanhub` CLI **1.0.4+**).
- Bump default `cli-version` to **1.0.4**.
- Optional `cli-bin` input runs a local CLI entry instead of `npx` (monorepo dogfood before npm publish).
- README: Privacy section + updated inputs table.

## 1.0.0

- Initial public release of the ScanHub GitHub Action.
- Thin composite wrapper around the published `scanhub` npm CLI (`npx -y scanhub@1.0.3` by default).
- Inputs for target, type, fail-on, SARIF generation/upload, API key, CLI version, visibility, and incomplete-upstream handling.
- Outputs: `grade`, `trust-score`, `report-url`.
- Job summary with grade, score, report link, and top findings.
- SARIF upload via `github/codeql-action/upload-sarif` (category `scanhub`) when enabled and a file was written.
