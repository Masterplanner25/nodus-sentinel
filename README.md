# Sentinel — Incident Triage & Digest Orchestrator

A complete Nodus project demonstrating real-world use of the language's AI-native
primitives: workflows, goals, tools, effects, circuit breakers, retry annotations,
coroutine fan-out, dynamic task graphs, and audit-trail identity. No application
Python.

Built against `nodus-lang 4.0.2` as an independent evaluation; bugs found during
construction led directly to fixes in v4.0.3–4.0.6. See `history/` for the evaluation
report and bug inventory of that version. It now runs on nodus-lang 6.5.0.

## What it does

**Phase 1 — `workflow triage`** (`src/main.nd`)

```
ingest ──> classify ──> { dedupe, stats } ──> enrich ──> finalize
```

- **ingest** — reads `data/alerts.json` (`std:fs` + `std:json`), drops malformed
  records, checkpoints.
- **classify** — streams alerts through a channel into two coroutine workers
  (`lib/stream.nd`), each invoking the `sentinel.classify` tool (`std:tool`), and waits for those two.
- **dedupe / stats** — parallel level. Dedupe fingerprints `host|message` with
  `std:hash` sha256; stats aggregates severity counts and shares them via
  `std:memory` namespaces.
- **enrich** — calls the deliberately flaky `sentinel.geo` tool through an
  `@retry(max_attempts: 4i, backoff_ms: 5i)` annotation; first two calls fail,
  the retry recovers.
- **finalize** — `std:collections` filter for critical alerts, hands results to
  the next phase via `mem.share("triage", ...)`.

**Phase 2 — `goal publish_digest`** (`src/main.nd`)

```
assemble ──> { gate, notify, remediate } ──> publish ──> report
```

- **gate** — synchronous in-step retry loop simulating an eventually-consistent
  check (succeeds on attempt 3).
- **notify** — pages through a `std:circuit_breaker` (`lib/pager.nd`) wrapping the hard-down
  `sentinel.notify` tool; the breaker trips `closed -> open` on the third
  failure. On-call paging uses an `@exactly_once` function — the same team is
  paged once even when called repeatedly (verified in the audit log).
- **remediate** — builds a **dynamic task graph** at runtime (`task()` /
  `run_graph()`): one restart task per critical host, fanned into a verify task.
- **publish** — exactly-once digest write using the manual `std:effects`
  protocol (`action_id` → `resolve` → `pending` → `complete`); an immediate
  replay is duplicate-suppressed.
- Every event is appended to `out/audit.log` stamped with
  `std:identity.execution_unit_id()` (`lib/audit.nd`).

## Run it

Python 3.11 or newer.

```bash
git clone https://github.com/Masterplanner25/nodus-sentinel.git
cd nodus-sentinel
pip install -r requirements.txt
nodus run --time-limit 30 src/main.nd     # the full pipeline (seconds)
nodus test                                # the unit tests
```

```
registered 3 tools
triage plan: [["ingest"], ["classify"], ["stats", "dedupe"], ["enrich"], ["finalize"]]
triage: {"critical": 3, "total": 9}
triage checkpoints: 3
gate: consistent after 3 attempts
notify attempts: ["failed:a-001 (pager gateway: connection refused)", "failed:a-006 (pager gateway: connection refused)", "failed:a-013 (pager gateway: connection refused)"]
breaker: open
pages (exactly-once per team): ["paged:data", "paged:sre", "paged:data"]
remediation: {"task_19": "preflight-complete", "task_20": "restart:eu-db-01", "task_21": "restart:eu-lb-01", "task_22": "restart:us-db-09", "task_23": "verified 3 hosts healthy"}
published: true
published again: false (duplicate-suppressed)
audit log written to out/audit.log
```

The failed pages are the point: the pager is simulated as down. `paged:data` prints twice
and is sent once; `out/audit.log` has one `page.sent` for that team. A step that fails
makes the run exit 1, naming the step. Outputs land in `out/digest.json` and
`out/audit.log`.

## Layout

| File | Role |
|---|---|
| `src/main.nd` | workflow + goal definitions, tool registration, orchestration entry |
| `lib/tools.nd` | tool handlers (classify rules, flaky geo, dead pager) + `@retry` wrapper |
| `lib/pager.nd` | paging through the circuit breaker |
| `lib/stream.nd` | producer/consumer coroutines + channel classification stage |
| `lib/publish.nd` | `std:effects` exactly-once publish + `@exactly_once` paging |
| `lib/remediate.nd` | runtime-built task graph for per-host remediation |
| `lib/audit.nd` | identity-stamped audit trail |
| `tests/sentinel_test.nd` | `std:test` suite |
| `tests/pipeline.sh` | runs the whole pipeline and checks what it did; CI runs it |
| `history/EVALUATION.md` | independent language evaluation that sourced the project |
| `history/BUGS.md` | bug inventory for 4.0.2; most filed as GitHub issues and fixed |

## Language patterns demonstrated

| Pattern | Where |
|---|---|
| Parallel workflow steps (`after` deps) | `src/main.nd` — dedupe + stats run in parallel |
| Coroutine fan-out via channels | `lib/stream.nd` — producer + 2 workers |
| `@retry` annotation | `lib/tools.nd` — flaky geo service, recovers on attempt 3 |
| `@exactly_once` annotation | `lib/publish.nd` — on-call paging, duplicate suppressed |
| `std:effects` exactly-once protocol | `lib/publish.nd` — `action_id → resolve → pending → complete` |
| `std:circuit_breaker` | `lib/pager.nd` — trips open after 3 consecutive notify failures |
| `std:memory` cross-workflow handoff | `src/main.nd` — `mem.share` / `mem.recall_from` |
| `std:identity` audit trail | `lib/audit.nd` — `execution_unit_id()` on every event |
| `std:hash` sha256 fingerprinting | `src/main.nd` — dedupe by `host|message` |
| Dynamic task graph | `lib/remediate.nd` — one `task()` per critical host, wired at runtime |
| Workflow checkpoints | `src/main.nd` — `checkpoint "ingested"`, `"deduped"`, `"triaged"` |
| Synchronous in-step retry | `src/main.nd` — gate step, `while (!ok)` with `try/catch` |

## Known workarounds in the code

Three places work around open Nodus bugs, as of 6.5.0:

1. **Tools are registered in `src/main.nd`**, not in `lib/tools.nd` beside their handlers.
   A tool registered from an imported file runs the wrong function when a workflow step
   invokes it ([Nodus#1191](https://github.com/Masterplanner25/Nodus/issues/1191)). The
   workflows themselves are in `src/main.nd` for the same reason.
2. **The classification workers record a failure instead of throwing.** A coroutine that
   fails inside a workflow step ends the whole run without an error
   ([Nodus#1190](https://github.com/Masterplanner25/Nodus/issues/1190)).
3. **`gate` retries in a loop**, not with `with { retries: 3 }`. A step that retries while
   another is running a nested graph is lost (also #1190).

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) to report a
vulnerability. MIT, see [LICENSE](LICENSE).
