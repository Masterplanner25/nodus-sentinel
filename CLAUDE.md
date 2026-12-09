# Sentinel

Runs on the current **nodus-lang** (floor in `requirements.txt`). What it does, how to run it
and the layout are in `README.md`; the rules for changes are in `CONTRIBUTING.md`.

```bash
pip install -r requirements.txt
nodus run --time-limit 30 src/main.nd    # full pipeline; --time-limit is seconds
nodus test                               # unit tests
bash tests/pipeline.sh                   # the pipeline, checked end to end (needs bash)
```

For the language itself, use the Nodus skill or
https://github.com/Masterplanner25/Nodus/tree/main/skills. Do not copy language rules into
this file: the last set was for 4.0.6, and most of it stopped being true.

## Before you change something

- **Passing unit tests do not mean the pipeline works.** They cannot import `src/main.nd`,
  where the workflows are. The pipeline was broken from Nodus 6.0.0 with every unit test
  passing. Run it.
- **A workflow can fail without saying so.** Check every step's status, as `finished()` in
  `src/main.nd` does; `failed` can be empty when a step never ran.
- **The README's three workarounds are for open Nodus bugs.** Check the issue is closed, and
  the release is out, before removing one.
- **Keep the top level of `src/main.nd` to definitions.** The work is in `main()`.
