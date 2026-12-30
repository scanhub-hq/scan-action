# ScanHub Security Scan

Enterprise-ready GitHub Action that runs the public [ScanHub](https://scanhub.com) CLI on **your** runner, then surfaces trust grade, score, report URL, and optional SARIF for GitHub code scanning.

This action is a **thin API client**. It does not embed detection rules, scoring logic, signatures, or classifiers. Scanning is performed by ScanHub via the published npm package `scanhub`.

Documentation: [https://scanhub.com/docs](https://scanhub.com/docs)

## Quick start

```yaml
name: ScanHub
on:
  push:
  pull_request:

permissions:
  contents: read
  security-events: write

jobs:
  scan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: ScanHub Security Scan
        uses: scanhub-hq/scan-action@v1
        with:
          fail-on: high
```

Default `target` is `.`, which the CLI maps to `$GITHUB_REPOSITORY` in GitHub Actions.

## Privacy

By default, scans are **unlisted**: the report URL works for anyone with the link, but results are **not** indexed, **not** added to the public Trust Registry, and **not** included in the sitemap. This is the safe default for enterprise CI.

Set `visibility: public` only when you intentionally want a public badge and Trust Registry listing. Use `visibility: private` for token-gated reports (pair with an API key when your workflow needs one).

## Permissions

| Permission | Required when | Why |
| --- | --- | --- |
| `contents: read` | Always | Checkout / read workflow context |
| `security-events: write` | `sarif: true` (default) | Upload SARIF to GitHub code scanning |

Without `security-events: write`, the scan still runs and writes a local SARIF file; the upload step is skipped or non-fatal depending on repository settings.

## Inputs

| Input | Default | Description |
| --- | --- | --- |
| `target` | `.` | URL, `owner/repo`, local MCP/skill file path, or `.` (→ `$GITHUB_REPOSITORY`) |
| `type` | `auto` | `auto` \| `url` \| `repo` \| `mcp` |
| `fail-on` | `high` | `critical` \| `high` \| `medium` \| `low` \| `none` |
| `sarif` | `true` | Write SARIF and attempt code scanning upload |
| `sarif-file` | `scanhub-results.sarif` | SARIF output path |
| `api-key` | _(empty)_ | Optional ScanHub API key (`SCANHUB_API_KEY`; never echoed) |
| `cli-version` | `1.0.4` | Published `scanhub` npm version for `npx -y scanhub@…` |
| `cli-bin` | _(empty)_ | Optional local CLI path (skips `npx`; dogfood / pre-publish) |
| `visibility` | `unlisted` | `public` \| `unlisted` \| `private` (passed as CLI `--visibility`) |
| `fail-on-incomplete` | `true` | Fail the step on CLI exit `3` (upstream incomplete / HTTP 503) after a warning annotation |

Inputs are passed to the runner script via environment variables (injection-safe; values are not interpolated into a shell command string).

## Outputs

| Output | Description |
| --- | --- |
| `grade` | Trust grade |
| `trust-score` | Trust score 0–100 |
| `report-url` | Report URL |

Outputs are parsed from a single CLI run with `--json` (and `--sarif <file>` when SARIF is enabled). The action does **not** run the scan twice.

## Security model

- The action runs entirely on **your** GitHub-hosted or self-hosted runner.
- For typical repository and URL scans, **only the target identifier** (for example `owner/repo` or a URL) is sent to `scanhub.com`. **Source code from the checkout is not uploaded.**
- For **MCP** or **AI skill** targets that point at a **local file**, the CLI reads that file and may send its contents as scan `content` so ScanHub can analyze the configuration. Remote `https://` MCP/skill URLs are fetched by ScanHub; their contents are not read from your runner disk.
- Optional `api-key` is passed only as the `SCANHUB_API_KEY` environment variable and is never printed by this action.

## Examples

### Pull request scan

```yaml
name: ScanHub PR
on:
  pull_request:

permissions:
  contents: read
  security-events: write

jobs:
  scan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: scanhub-hq/scan-action@v1
        id: scanhub
        with:
          fail-on: high
      - run: echo "Grade ${{ steps.scanhub.outputs.grade }} — ${{ steps.scanhub.outputs.report-url }}"
```

### Scheduled scan

```yaml
name: ScanHub weekly
on:
  schedule:
    - cron: "0 8 * * 1"
  workflow_dispatch:

permissions:
  contents: read
  security-events: write

jobs:
  scan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: scanhub-hq/scan-action@v1
        with:
          fail-on: high
```

### Scan a URL

```yaml
- uses: scanhub-hq/scan-action@v1
  with:
    target: https://example.com
    type: url
    fail-on: medium
```

### Scan an MCP config file

```yaml
- uses: scanhub-hq/scan-action@v1
  with:
    target: .cursor/mcp.json
    type: mcp
    fail-on: high
    # Local MCP/skill files may upload file contents to ScanHub for analysis.
```

### Publish to the Trust Registry (opt-in)

```yaml
- uses: scanhub-hq/scan-action@v1
  with:
    visibility: public
```

### Private (token-gated) visibility

```yaml
- uses: scanhub-hq/scan-action@v1
  with:
    visibility: private
    api-key: ${{ secrets.SCANHUB_API_KEY }}
```

## SARIF / code scanning

When `sarif` is `true` (default), the CLI writes SARIF 2.1.0 to `sarif-file` in the same process as `--json`. The action then uploads that file with `github/codeql-action/upload-sarif` (pinned by full commit SHA), category `scanhub`, only if the file was written.

> **Screenshot placeholder:** Add a GitHub Security / Code scanning screenshot here showing ScanHub SARIF results in the repository Security tab.

## Incomplete upstream (exit 3)

If ScanHub cannot complete a scan because required upstream data is unavailable (HTTP 503), the CLI exits with code `3`. This action emits a clear warning annotation and fails the step unless `fail-on-incomplete` is set to `false`.

## Job summary

Each run appends grade, trust score, report link, and top findings to `$GITHUB_STEP_SUMMARY`.

## License

MIT © ScanHub
