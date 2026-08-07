# Sentinel

## Language

This project uses **Nodus v4** (`nodus-lang 4.0.6`).

Install: `pip install "nodus-lang[retry]" nodus-circuit-breaker`

## Running scripts

```bash
nodus run --time-limit 30000 src/main.nd    # full pipeline (workflows need time-limit)
nodus run --time-limit 5000 script.nd       # shorter scripts
nodus check script.nd                       # syntax check only
nodus fmt script.nd                         # format in place
nodus test .                                # run sentinel_test.nd suite
```

## Critical rules — never violate

**Types and access**
- `{k: v}` is a **record** — use dot access: `r.key`
- `{"k": v}` is a **map** — use bracket access: `m["key"]`
- Never mix. Dot on a map → `"Field access is only supported on records"`.
- `json.parse()` returns a map — always bracket access.

**Operators and syntax**
- `+=`, `-=`, `*=`, `/=` work. `**` does not — use `math.pow()`.
- `print()` is single-argument. Use interpolation: `print("val: \(x)")`.
- Expressions cannot span newlines. Keep list literals and function calls on one line.
- No `break` or `continue`. Structure loops to avoid needing them.

**Numbers**
- Bare numbers are floats: `42` → `type()` = `"float"`, `str(42)` = `"42.0"`.
- Use `i` suffix for integers: `42i` → `type()` = `"int"`, `str(42i)` = `"42"`.
- Use integers for counters, indices, loop bounds, and workflow state.

**Imports**
- All imports must be at the top level of the file — never inside functions or steps.

**Closures**
- Assigning to an outer `let` inside a closure creates a nil local shadow, not a mutation.
- Use a map for shared mutable state: `let s = {"n": 0i}` then `s["n"] = s["n"] + 1i`.
- `let` inside a `for` loop does not create per-iteration bindings — use a factory fn
  to capture loop variables in closures (see `lib/remediate.nd`).

**Coroutines and channels**
- `spawn()` takes a coroutine value, not a function literal.
  Pattern: `let c = coroutine(fn() { ... })` → `spawn(c)` → `run_loop()`.
- Channels are language built-ins — `channel()`, `send()`, `recv()`, `close()`.
  Do not `import "std:channel"` — it does not exist.
- Default execution deadline is 200ms wall-clock (including sleep).
  Override: `nodus run --time-limit N script.nd`.

**Workflows**
- Workflow results are maps. Always bracket notation: `r["steps"]["step_name"]`.
- `checkpoint` is valid inside step bodies only, not at workflow body level.
- Step results must be JSON-serializable — return maps `{"k": v}`, not records `{k: v}`.
- `retry_delay_ms > 0` makes retries async. For synchronous retry, use `try/catch`
  inside the step body (see gate step in `src/main.nd`).

**State variables in workflows**
- Workflow `state` vars are readable by bare name in step bodies.
- Inside string interpolation `\(...)`, state vars are invisible — assign to a `let`
  local first, then interpolate the local.

## Skill

Full Nodus skill is at `.claude/commands/nodus.skill` — loaded automatically by Claude Code.
