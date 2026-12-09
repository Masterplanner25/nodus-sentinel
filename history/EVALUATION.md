# Nodus 4.0.2 — Language Evaluation

> A record of Nodus 4.0.2, June 2026, kept as it was written. Most of these bugs are fixed,
> and the files and probes it points to are not in this repository.

Evaluator context: autonomous build of a complete project (Sentinel, see
`ARCHITECTURE_REPORT.md` and `sentinel/`) against `nodus-lang 4.0.2` installed
fresh from PyPI on Windows 11 / Python 3.11. Bug inventory with repros: `BUGS.md`.

---

## 1. Scores (1–10)

| Axis | Score | One-line justification |
|---|---|---|
| Language Design | **6** | Small, consistent, easy to hold in your head; closure/scoping semantics undermine it. |
| Runtime Design | **4** | The right primitives, genuinely first-class — sabotaged by one critical bug and silent failure modes. |
| Documentation | **5** | Enormous, well-organized, and partly fictional. |
| Tooling | **6** | check/fmt/repl/ast/dis/lsp/dap/test/package-manager is a huge surface for a young language; the test runner has three defects. |
| AI-Native Features | **7** | The standout. Effects, tools, memory, identity, retry, breaker as stdlib — and annotations that actually work. |
| Production Readiness | **3** | One P0 bug corrupts execution itself; step retries don't work from the CLI; state stores poison themselves. |

### Language Design — 6

The good: the syntax is minimal and regular; `step name after dep { }` reads like the
DAG it builds; records-vs-maps is at least *consistent*; `42i`/`42` int/float
distinction is explicit; error records carry kind/message/path/line. I wrote ~430
lines and hit exactly one syntax error (using the reserved word `after` as a variable).

The bad is concentrated in scoping: assigning to an outer `let` inside a closure
silently creates a shadow; `let` in a loop body doesn't create per-iteration
bindings, so closures in loops all see the last value; workflow state variables are
readable as bare names *except* inside string interpolation, where they vanish
(B3). All three fail silently or at runtime. The single-line-expression rule and
missing `break`/`continue`/`+=` are tolerable in a DSL, but a DSL whose core demo
is "mutate state across steps and closures" cannot have three different
mutate-across-boundary footguns.

AI-friendliness of the *syntax* is high: I (an LLM) could generate near-correct
code on the first pass, and the shipped skill file teaches the quirks honestly.
AI-friendliness of the *failure modes* is low: wrong-file stack traces and storm
cascades (B1) defeat exactly the symptom→cause reasoning an LLM debugger relies on.
It took ~10 bisection runs to isolate a bug whose fix was one line.

### Runtime Design — 4

Workflows, goals, task graphs, coroutines, and channels are real language-level
constructs, not library wrappers — `nodus ast` shows workflow nodes, annotations
lower in the compiler, and the result map of a run is rich and uniform. Nested
schedulers (a coroutine pool inside a workflow step) worked. Dynamic graphs with
runtime-wired dependencies worked.

But: B1 (entry-script re-execution storm from a cross-module tool registration) is
a correctness catastrophe, not an inconvenience — top-level side effects re-execute
dozens of times. B2 makes the advertised step-retry syntax a silent no-op under
`nodus run`. Coroutine failures are swallowed (B5). Incomplete runs accumulate in
`.nodus/` forever and amplify B1 (B18). The durable-run machinery (persisted
graphs, rehydration, resume, dead-letters) is ambitious — likely the source of the
storm — and currently costs more than it delivers in CLI usage.

### Documentation — 5

In volume and structure this is better documentation than most 1.0 languages ship:
a spec, runtime architecture docs, governance/stability tiers, migration guides, a
13-section workflows guide, `llms.txt`/`llms-full.txt`, and a genuinely excellent
Claude/Codex skill with verified examples and error→fix tables.

But the AI-primitives guide — the document selling the language's headline
features — is wrong about nearly every API it shows: `fx.action_id(name, params)`
vs the real `action_id(type, payload, scope)`; `fx.resolve` returning `"pending"`
strings vs a `{done, cached}` record; a nonexistent `fx.get_result`; a
circuit-breaker config map (ms) vs positional args (seconds); `mem.tag`/`forget`
that don't exist. The verified-example sections are accurate; the prose guides
drift. For an AI-targeted language this is the worst possible failure shape,
because LLMs trust documentation verbatim — every doc error becomes a generated
bug.

### Tooling — 6

`nodus check` (fast, precise), `fmt`, `repl`, `ast`, `dis`, `debug`, `profile`,
LSP, DAP, a package manager, an HTTP server mode, and a test framework with
fixtures, parameterization, and a virtual clock. That surface is remarkable.
Deductions: `nodus test` isn't in `nodus --help`, crashes on default Windows
consoles (B8), and can't import project code from a `tests/` directory (B9); error
line attribution scrambles across modules under load (B1 symptom); `--trace` shows
bytecode rather than step-level events, which is rarely what an orchestration
debugger wants.

### AI-Native Features — 7

This is the part of Nodus that justifies its existence. `@exactly_once` and
`@retry` are one-line annotations that delivered *verified* idempotency and retry
in Sentinel — the audit log shows the duplicate page suppressed and the flaky
service recovered. The effects protocol (action-id hashing with scopes), namespace
memory for cross-workflow handoff, the MCP-compatible dotted tool registry, and
identity propagation are exactly the infrastructure every agent system rebuilds by
hand. Nothing here is a wrapper; it's all reachable from the language.

Deductions: the documented APIs diverge from reality (above); `trace_id()` is nil
under the CLI so identity propagation only fully works embedded; tool schema
validation explodes on the documented schema format; `effect_complete` silently
no-ops without a prior `pending` — an idempotency primitive should never fail open.

### Production Readiness — 3

Install is clean, versioning/stability tiers exist, and the governance docs are
serious. But I cannot call a runtime production-ready when (a) a reasonable
project layout triggers unbounded re-execution of the entry script, (b) the
documented retry syntax silently does nothing, and (c) every failed run leaves
permanent state that degrades future runs. The "Experimental" label on
orchestration in `nodus stability` is honest — and decisive.

---

## 2. Improvement recommendations

**Fix first (correctness):**
1. **B1 storm.** Make cross-module tool registration either work or fail loudly at
   `register` time. Nothing may ever re-execute the entry module implicitly.
2. **B2 step retries.** `with { retries: N }` under `nodus run` should retry
   synchronously (or block on the scheduled retry). A retry that reports
   `failed=[]` while doing nothing is worse than no retry.
3. **B3/B4 scoping.** Make interpolation see state vars; give `for`-loop `let` a
   fresh binding per iteration; make assignment to a captured outer `let` a
   compile-time error instead of a silent shadow.
4. **B5.** Surface coroutine failures: `run_loop()` should return or raise them.
5. Validate tool schemas at registration; reject or normalize nested records (B6).

**Documentation:**
6. Run every snippet in `ai-primitives.md` through the existing `nodus_gate`
   doc-testing machinery — the infrastructure exists; this file evidently bypassed it.
7. Document the *real* effects protocol, incl. status `"success"` and the
   pending-before-complete requirement; document the simple-form tool schema; fix
   the circuit-breaker signature.
8. Document the result shape of `run_graph()` and the workflow-vs-goal failed-step
   naming inconsistency (B16).

**Runtime/UX:**
9. Auto-expire or cap `.nodus` run snapshots; add `nodus workflow cleanup` to the
   getting-started path (B18).
10. `time.format` rewrite with real strftime semantics (B7).
11. UTF-8-safe output on Windows (B8); honor `nodus.toml` project root in
    `nodus test` (B9); list `test` in `--help` (B17).
12. Set a default `trace_id` under the CLI so audit trails work without embedding (B12).
13. Step-level tracing (`--trace-steps`): task start/finish/retry events instead of
    bytecode.

**Language:**
14. Either give `goal` distinct semantics (success criteria, invariants — the
    Infinity-Algorithm story the docs gesture at) or fold it into `workflow`; today
    it's a synonym that costs a keyword.
15. Multi-line call/list literals. The single-line rule is the #1 ergonomic
    complaint an LLM has writing non-trivial handlers.

---

## 3. Final verdict

**Would I choose Nodus over building Sentinel directly in Python? Today: no.**

The honest ledger: authoring Sentinel in Nodus was *faster* than Python would have
been — the workflow DSL, the annotations, and the effects/memory/tool primitives
replaced what would be several hundred lines of Python scaffolding (a DAG runner,
an idempotency store, retry decorators, a tool registry) with language features
that mostly worked on the first try. The 430-line result is more legible than the
equivalent Python, and an LLM can both write and read it easily.

But the time saved authoring was repaid threefold debugging B1, a runtime bug
whose symptoms (recursion errors, wrong-file stack traces, re-executed side
effects, poisoned state stores) gave no path back to the cause. In Python, every
one of Sentinel's behaviors would be more verbose — and every failure would have a
stack trace pointing at the truth. For anything whose output matters, that trade
decides itself: a 4.0.2 user pays an unbounded debugging tax for a bounded
authoring saving.

**What kind of software becomes easier when Nodus exists?** The genuine answer:
small, durable, tool-dispatching agent pipelines — ingest→classify→enrich→act
flows with idempotent side effects, retries, and audit trails. That target is
real, growing, and badly served by general-purpose languages today; every agent
team hand-rolls this exact stack. Nodus's bet — make orchestration, effects, and
tools *language constructs* so that programs are short enough for LLMs to write
and verify whole — is the right bet, and `@exactly_once` proves the concept: it is
a one-line answer to a problem Python answers with a library, a decorator, a
database table, and a code review.

The gap is not vision or even design; it is runtime trustworthiness. If B1/B2-class
bugs are fixed and the docs are brought under the project's own doc-testing gate,
Nodus becomes a defensible choice for its niche — I would re-evaluate at that
point. At 4.0.2, it is a promising experimental DSL whose own `nodus stability`
output gives the correct guidance: the core language is stable; the orchestration
layer that is the reason to use it is experimental, and behaves like it.
