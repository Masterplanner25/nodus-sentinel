# Sentinel — Incident Triage & Digest Orchestrator

A complete Nodus project demonstrating real-world use of the language's AI-native
primitives: workflows, goals, tools, effects, circuit breakers, retry annotations,
coroutine fan-out, dynamic task graphs, and audit-trail identity. ~430 lines of
Nodus, zero application Python.

Built against `nodus-lang 4.0.2` as an independent evaluation; bugs found during
construction led directly to fixes in v4.0.3–4.0.6. See `history/` for the full
evaluation report and bug inventory.

## What it does

**Phase 1 — `workflow triage`** (`src/main.nd`)

```
ingest ──> classify ──> { dedupe, stats } ──> enrich ──> finalize
```

- **ingest** — reads `data/alerts.json` (`std:fs` + `std:json`), drops malformed
  records, checkpoints.
- **classify** — streams alerts through a channel into two coroutine workers
  (`lib/stream.nd`), each invoking the `sentinel.classify` tool (`std:tool`).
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
- **notify** — pages through a `std:circuit_breaker` wrapping the hard-down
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

```powershell
pip install "nodus-lang[retry]" nodus-circuit-breaker
cd nodus-sentinel
nodus run --time-limit 30000 src/main.nd     # full pipeline
$env:PYTHONIOENCODING = "utf-8"              # Windows console fix for test runner
nodus test .                                 # 12 unit tests (std:test)
```

Outputs land in `out/digest.json` and `out/audit.log`.

## Layout

| File | Role |
|---|---|
| `src/main.nd` | workflow + goal definitions, tool registration, orchestration entry |
| `lib/tools.nd` | tool handlers (classify rules, flaky geo, dead pager) + `@retry` wrapper |
| `lib/stream.nd` | producer/consumer coroutines + channel classification stage |
| `lib/publish.nd` | `std:effects` exactly-once publish + `@exactly_once` paging |
| `lib/remediate.nd` | runtime-built task graph for per-host remediation |
| `lib/audit.nd` | identity-stamped audit trail |
| `sentinel_test.nd` | `std:test` suite (must live at project root — see notes) |
| `history/EVALUATION.md` | independent language evaluation that sourced the project |
| `history/BUGS.md` | bug inventory with repros; most filed as GitHub issues and fixed |

## Language patterns demonstrated

| Pattern | Where |
|---|---|
| Parallel workflow steps (`after` deps) | `src/main.nd` — dedupe + stats run in parallel |
| Coroutine fan-out via channels | `lib/stream.nd` — producer + 2 workers |
| `@retry` annotation | `lib/tools.nd` — flaky geo service, recovers on attempt 3 |
| `@exactly_once` annotation | `lib/publish.nd` — on-call paging, duplicate suppressed |
| `std:effects` exactly-once protocol | `lib/publish.nd` — `action_id → resolve → pending → complete` |
| `std:circuit_breaker` | `src/main.nd` — trips open after 3 consecutive notify failures |
| `std:memory` cross-workflow handoff | `src/main.nd` — `mem.share` / `mem.recall_from` |
| `std:identity` audit trail | `lib/audit.nd` — `execution_unit_id()` on every event |
| `std:hash` sha256 fingerprinting | `src/main.nd` — dedupe by `host|message` |
| Dynamic task graph | `lib/remediate.nd` — one `task()` per critical host, wired at runtime |
| Workflow checkpoints | `src/main.nd` — `checkpoint "ingested"`, `"deduped"`, `"triaged"` |
| Synchronous in-step retry | `src/main.nd` — gate step, `while (!ok)` with `try/catch` |

## Known workarounds in the code

The code comments mark patterns where language behavior required non-obvious solutions.
These reflect language semantics as of v4.0.6:

1. **Tool registration in the entry module** — Tools are registered in `src/main.nd`,
   not in `lib/tools.nd` where the handlers live. The cross-module registration storm
   bug (B1) that made this necessary was fixed in v4.0.3, but the explicit registration
   site in the entry module is cleaner architecture regardless.

2. **State vars not visible in string interpolation** (B3) — Compute the value into a
   `let` local first, then use the local in `\(...)`. `classified = cls;
   print("\(len(cls))")` not `print("\(len(classified))")`.

3. **Step-level `with { retries }` is async** (B2) — Step retries schedule a resumable
   run; for a CLI script that means re-executing the entry module. The gate step uses
   `while (!ok) { try { ... } catch { ... } }` instead.

4. **Per-loop `let` bindings are shared** (B4) — Closures created inside a `for` loop
   all capture the same binding (the final iteration's value). `lib/remediate.nd` uses
   a factory function `make_restart(host)` to force a distinct binding per task.
