#!/usr/bin/env bash
set -euo pipefail

TARGET="${SCANHUB_TARGET:-.}"
TYPE="${SCANHUB_TYPE:-auto}"
FAIL_ON="${SCANHUB_FAIL_ON:-high}"
SARIF="${SCANHUB_SARIF:-true}"
SARIF_FILE="${SCANHUB_SARIF_FILE:-scanhub-results.sarif}"
CLI_VERSION="${SCANHUB_CLI_VERSION:-1.0.4}"
VISIBILITY="${SCANHUB_VISIBILITY:-unlisted}"
FAIL_ON_INCOMPLETE="${SCANHUB_FAIL_ON_INCOMPLETE:-true}"
# Optional absolute path to a local CLI binary (dogfood / pre-publish). Skips npx.
CLI_BIN="${SCANHUB_CLI_BIN:-}"

# SCANHUB_API_KEY is read by the CLI from the environment. Never print it.

case "${VISIBILITY}" in
  public|unlisted|private) ;;
  *)
    echo "Invalid SCANHUB_VISIBILITY '${VISIBILITY}'. Expected public, unlisted, or private." >&2
    exit 2
    ;;
esac

ARGS=(scan "${TARGET}" --json --fail-on "${FAIL_ON}" --visibility "${VISIBILITY}")

if [[ "${SARIF}" == "true" ]]; then
  ARGS+=(--sarif "${SARIF_FILE}")
fi

if [[ "${TYPE}" != "auto" && -n "${TYPE}" ]]; then
  ARGS+=(--type "${TYPE}")
fi

ERR_FILE="$(mktemp)"
JSON_FILE="$(mktemp)"
trap 'rm -f "${ERR_FILE}" "${JSON_FILE}"' EXIT

set +e
if [[ -n "${CLI_BIN}" ]]; then
  if [[ ! -x "${CLI_BIN}" && ! -f "${CLI_BIN}" ]]; then
    echo "SCANHUB_CLI_BIN not found: ${CLI_BIN}" >&2
    exit 2
  fi
  node "${CLI_BIN}" "${ARGS[@]}" >"${JSON_FILE}" 2>"${ERR_FILE}"
else
  npx -y "scanhub@${CLI_VERSION}" "${ARGS[@]}" >"${JSON_FILE}" 2>"${ERR_FILE}"
fi
SCAN_CODE=$?
set -e

if [[ "${SCAN_CODE}" -eq 3 ]]; then
  echo "::warning title=ScanHub upstream incomplete::ScanHub returned HTTP 503 (upstream incomplete). Required upstream data was unavailable; retry later. CLI exit code 3."
  if [[ -s "${ERR_FILE}" ]]; then
    cat "${ERR_FILE}" >&2
  fi
  {
    echo "grade="
    echo "trust-score="
    echo "report-url="
    echo "sarif-written=false"
  } >> "${GITHUB_OUTPUT}"
  if [[ "${FAIL_ON_INCOMPLETE}" == "false" ]]; then
    exit 0
  fi
  exit 3
fi

if [[ ! -s "${JSON_FILE}" ]]; then
  echo "ScanHub scan produced no JSON output (exit ${SCAN_CODE})" >&2
  if [[ -s "${ERR_FILE}" ]]; then
    cat "${ERR_FILE}" >&2
  fi
  exit "${SCAN_CODE:-2}"
fi

# Surface CLI stderr (progress / fail-on messages) without leaking secrets.
if [[ -s "${ERR_FILE}" ]]; then
  cat "${ERR_FILE}" >&2
fi

EVAL="$(
  SCANHUB_JSON_FILE="${JSON_FILE}" \
  SCANHUB_SARIF_FILE="${SARIF_FILE}" \
  SCANHUB_SARIF="${SARIF}" \
  node <<'NODE'
const fs = require("fs");
const raw = fs.readFileSync(process.env.SCANHUB_JSON_FILE, "utf8");
let data;
try {
  data = JSON.parse(raw);
} catch (err) {
  console.error("Failed to parse ScanHub JSON output:", err.message);
  process.exit(2);
}
const findings = Array.isArray(data.findings) ? data.findings : [];
const rank = { critical: 4, high: 3, medium: 2, low: 1, info: 0 };
const top = findings
  .slice()
  .sort(
    (a, b) =>
      (rank[String(b.severity || "info").toLowerCase()] || 0) -
      (rank[String(a.severity || "info").toLowerCase()] || 0),
  )
  .slice(0, 5)
  .map((f) => ({
    severity: f.severity || "info",
    title: f.title || f.message || f.ruleId || "Finding",
    ruleId: f.ruleId || "",
  }));
const sarifPath = process.env.SCANHUB_SARIF_FILE || "scanhub-results.sarif";
const wantSarif = process.env.SCANHUB_SARIF === "true";
const sarifWritten = wantSarif && fs.existsSync(sarifPath) && fs.statSync(sarifPath).size > 0;
process.stdout.write(
  JSON.stringify({
    grade: data.grade == null ? "" : String(data.grade),
    trustScore: data.trustScore == null ? "" : String(data.trustScore),
    reportUrl: data.reportUrl == null ? "" : String(data.reportUrl),
    summary: data.summary == null ? "" : String(data.summary),
    findingsCount: findings.length,
    top,
    sarifWritten,
    sarifFile: sarifPath,
  }),
);
NODE
)"

GRADE="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(d.grade)' "${EVAL}")"
SCORE="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(d.trustScore)' "${EVAL}")"
REPORT="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(d.reportUrl)' "${EVAL}")"
SUMMARY="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(d.summary)' "${EVAL}")"
FINDINGS="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(String(d.findingsCount))' "${EVAL}")"
SARIF_WRITTEN="$(node -e 'const d=JSON.parse(process.argv[1]); process.stdout.write(d.sarifWritten?"true":"false")' "${EVAL}")"

{
  echo "grade=${GRADE}"
  echo "trust-score=${SCORE}"
  echo "report-url=${REPORT}"
  echo "sarif-written=${SARIF_WRITTEN}"
} >> "${GITHUB_OUTPUT}"

{
  echo "## ScanHub Security Scan"
  echo ""
  echo "| Metric | Value |"
  echo "| --- | --- |"
  echo "| Trust Grade | **${GRADE}** |"
  echo "| Trust Score | ${SCORE}/100 |"
  echo "| Findings | ${FINDINGS} |"
  if [[ -n "${REPORT}" ]]; then
    echo "| Report | ${REPORT} |"
  fi
  if [[ "${SARIF_WRITTEN}" == "true" ]]; then
    echo "| SARIF | \`${SARIF_FILE}\` |"
  fi
  echo ""
  if [[ -n "${SUMMARY}" ]]; then
    echo "> ${SUMMARY}"
    echo ""
  fi
  TOP_MD="$(
    node -e '
      const d = JSON.parse(process.argv[1]);
      if (!d.top || !d.top.length) {
        process.stdout.write("_No findings reported._\n");
        process.exit(0);
      }
      let out = "### Top findings\n\n";
      for (const f of d.top) {
        const id = f.ruleId ? ` (\`${f.ruleId}\`)` : "";
        out += `- **${String(f.severity).toUpperCase()}** — ${f.title}${id}\n`;
      }
      process.stdout.write(out);
    ' "${EVAL}"
  )"
  printf '%s\n' "${TOP_MD}"
  echo ""
  echo "_Scanned on your runner · powered by [ScanHub](https://scanhub.com)_"
} >> "${GITHUB_STEP_SUMMARY}"

if [[ "${SCAN_CODE}" -ne 0 ]]; then
  exit "${SCAN_CODE}"
fi
