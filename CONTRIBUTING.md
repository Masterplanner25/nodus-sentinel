# Contributing to nodus-sentinel

This is an example project, not a package: nothing is released, so there is no version and
no changelog.

## Setup

Python 3.11 or newer.

```bash
git clone https://github.com/Masterplanner25/nodus-sentinel.git
cd nodus-sentinel
pip install -r requirements.txt
```

## Testing

```bash
nodus test                  # unit tests: tools, effects, streaming, publishing, paging
bash tests/pipeline.sh      # runs src/main.nd and checks what it did
```

Run both. The unit tests do not run the pipeline, and once all passed while it was
broken. `tests/pipeline.sh` deletes `out/` first.

## Rules worth knowing first

- **No application Python.** That is the point of the project.
- **Keep the workflows and the tool registration in `src/main.nd`**, and the other
  workarounds the README lists, until the Nodus issue each one names is fixed.
- **Keep the top level of `src/main.nd` to definitions.** Nodus runs it again to resume a
  stored run, and skips `main()`.
- **Do not run `nodus fmt` on these files.** It strips the blank lines.
- **Do not cap nodus-lang.** CI finds a release that breaks this.
- **If you change what the pipeline prints, change the README and `tests/pipeline.sh` too.**
- **`history/` is a record of Nodus 4.0.2.** Do not update it.

## Submitting changes

`master` is protected: every change, the maintainer's included, goes through a pull
request, and nothing merges until the `test` check passes on a branch up to date with
`master`.

1. Create a branch from `master` (or from a fork).
2. Add a test for any new behaviour.
3. Run both sets of tests.
4. Open a pull request saying what changes and why.

## Security

Report vulnerabilities privately; see [SECURITY.md](SECURITY.md).
