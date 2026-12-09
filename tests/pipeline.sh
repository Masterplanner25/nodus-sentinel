#!/usr/bin/env bash
# Run the whole pipeline and check what it did. The unit tests do not run src/main.nd, so
# without this they all pass while the pipeline is broken. Run from the project root.
set -euo pipefail

rm -rf out
output=$(nodus run --time-limit 30 src/main.nd)
echo "$output"

expect() {
    grep -qF -- "$1" <<<"$output" || { echo "FAIL: the output lacks: $1" >&2; exit 1; }
}
expect 'triage: {"critical": 3, "total": 9}'
expect 'gate: consistent after 3 attempts'
expect 'breaker: open'
expect 'pages (exactly-once per team): ["paged:data", "paged:sre", "paged:data"]'
expect 'verified 3 hosts healthy'
expect 'published: true'
expect 'published again: false (duplicate-suppressed)'

if grep -qF 'sent:' <<<"$output"; then
    echo "FAIL: the pager is down, but a page is reported as sent" >&2; exit 1
fi
# Paged once per team, though `data` has two critical alerts.
test "$(grep -c 'event=page.sent' out/audit.log)" = 2
python3 -c 'import json; d = json.load(open("out/digest.json")); assert len(d["alerts"]) == 9, d'

# A pipeline that cannot run says so and exits non-zero.
broken=$(mktemp -d)
cp -r src lib nodus.toml "$broken"
if (cd "$broken" && nodus run --time-limit 30 src/main.nd) >"$broken/log" 2>&1; then
    echo "FAIL: exit 0 with no data/alerts.json" >&2; cat "$broken/log" >&2; exit 1
fi
grep -qF 'triage failed: step ingest is failed' "$broken/log"
echo "pipeline ok"
