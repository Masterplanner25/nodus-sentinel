# Nodus 4.0.2 — Bugs found during evaluation

> A record of Nodus 4.0.2, June 2026, kept as it was written. Most of these bugs are fixed,
> and the files and probes it points to are not in this repository.

All found while building the Sentinel project, against `nodus-lang 4.0.2` installed
fresh from PyPI (`pip install --no-cache-dir nodus-lang`), Python 3.11.9, Windows 11.
Minimal repros live in `probes/`.

## P0 — Critical

### B1. Tool registered in an imported module + invoked inside a workflow step ⇒ entry-script re-execution storm
- **Repro pair:** `probes/repro_storm_imported_register.nd` (storms) vs
  `probes/repro_storm_inline_register_CLEAN.nd` (clean — identical except registration site).
- A script whose workflow step calls `tool.invoke()` on a tool whose `tool.register()`
  executed inside an imported module re-executes the **entire entry script** in a loop
  (~35 times before limits kill it). Top-level side effects re-run each time. Secondary
  symptoms: `maximum recursion depth exceeded` inside `tool.invoke`, error locations
  attributed to the wrong file/function (`ITER_NEXT without iterator at geo_handler`
  pointing into `main.nd`), `Sandbox error: stdout limit exceeded`, and hundreds of
  orphaned graph snapshots in `.nodus/graphs/` (210 after two failed runs).
- Registering from the entry module with an **imported handler function** is clean, so
  the workaround is cheap, but nothing diagnoses this — the failure is a storm of
  unrelated-looking errors.

### B2. Step-level `with { retries: N }` never completes under `nodus run`
- **Repro:** `probes/repro_retry_step.nd`. A step that throws with `retries: 2`
  returns immediately: `failed=[]`, `attempts=1`, no retry ever executes, and an
  incomplete run is persisted to the `.nodus` store. The documented behavior
  (workflows guide §5 shows a synchronous "succeeded on attempt 3.0") is wrong; the
  skill reference admits retries are async and need a "sweep loop", but `nodus run`
  has no sweeper. Net effect: the flagship retry syntax is unusable from the CLI and
  silently reports success.

## P1 — High

### B3. Workflow state variables are invisible inside string interpolation
- **Repro:** `probes/repro_state.nd` (case t2). `state x = 0i; step a { x = 5i;
  print("\(x)") }` → runtime `Undefined variable: x`. Bare reads (`return x + 1i`)
  and cross-step reads work fine. Interpolation appears to lower into a scope where
  state rewriting isn't applied. Insidious because interpolation is the *recommended*
  way to print (single-arg `print`).

### B4. `let` in a `for` loop body does not create per-iteration bindings
- Closures created inside a loop all capture the final iteration's value
  (Sentinel's remediation tasks all targeted the last host until a factory-function
  workaround was added). Combined with the documented silent-shadow closure rule,
  closures over anything mutable are a minefield.

### B5. Coroutine errors are swallowed by `run_loop()`
- A worker coroutine that throws prints to stderr and dies; `run_loop()` returns
  normally and the calling step continues with partial results. No flag, no result
  status, nothing on the channel. Silent data loss in fan-out pipelines.

## P2 — Medium

### B6. `tool.register` accepts JSON-Schema-style schemas that explode at invoke time
- `schema: {type: "object", properties: {...}, required: [...]}` (the form shown in
  `docs/guide/ai-primitives.md`) registers fine, then every `tool.invoke` fails with
  the raw Python error `argument of type 'Record' is not iterable` (validation does
  `"type" in prop` on a Nodus Record). The undocumented "simple form"
  (`{"param": "string"}`) works.

### B7. `time.format()` produces garbage
- `time.format(time.now(), "%Y-%m-%d %H:%M:%S")` → `%Y-%54-%10 %22:%6:%S`
  (minute substituted for `%m`, month for `%M`, `%Y`/`%S` untouched, `%` left in).

### B8. `nodus test` crashes on Windows consoles
- `UnicodeEncodeError: 'charmap' codec can't encode character '✗'` — raw
  traceback. Workaround: `PYTHONIOENCODING=utf-8`.

### B9. `nodus test` cannot import project code from a `tests/` subdirectory
- Imports resolve relative to the test file's directory, ignoring the `nodus.toml`
  project root that `nodus run` honors; `../lib/x` is rejected as "escapes the
  project root" even when it doesn't. Tests must live in the project root.

## P3 — Low / paper cuts

- **B10.** `cb.create(name, config_map)` (documented form) → raw Python error
  `int() argument must be ... not 'Record'`. Actual signature:
  `cb.create(name, failure_threshold, recovery_timeout_secs)` (seconds, not ms).
- **B11.** `cb.call` never throws; failures return a plain map
  `{"kind": ..., "message": ...}` — indistinguishable in type from a legitimate
  map-shaped success value.
- **B12.** `identity.trace_id()` / `identity.session_id()` return `nil` under the CLI
  (docs say auto-generated when unset).
- **B13.** `mem.tag` / `mem.forget` documented in ai-primitives.md but not implemented
  (`Missing module export`).
- **B14.** `tool.execute` / `tool.available` documented in the skill's modules
  reference; real API is `invoke`/`call`/`has`. Builtin `tool_available()` exists but
  takes 0 args.
- **B15.** `std:effects` docs describe a different API than ships: real
  `action_id(action_type, payload, scope)` (3 args), `resolve` returns a record
  `{done, cached}` not a status string, `complete(id, status, result)` requires
  status `"success"` to count and **silently no-ops if `pending` wasn't called
  first**; documented `fx.get_result()` doesn't exist.
- **B16.** Failed-step reporting is inconsistent: workflow results list task ids
  (`["task_8"]`), goal results list step names (`["assemble"]`).
- **B17.** `nodus test` is not listed in `nodus --help`.
- **B18.** Workflow runs returning `retry_scheduled`/incomplete pile up forever in
  `.nodus/` (210 snapshots after two bad runs); no automatic cleanup and stale runs
  amplified B1's storm.
