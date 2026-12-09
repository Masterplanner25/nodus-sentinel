# Security Policy

## Supported versions

Only the current `master`. This is an example project with no releases.

## Before reporting: what is by design

- **Nothing leaves the machine.** The pager, the geo service and the remediation are
  simulated. The pipeline reads `data/alerts.json` and writes to `out/` and `.nodus/`.
- **`nodus run` does not sandbox a script.** Sentinel runs with your permissions; read
  Nodus's own documentation before running someone else's `.nd` files.
- **"Exactly once" holds within one run.** Effects are kept in memory, so running the
  pipeline twice publishes twice.

## Reporting a vulnerability

Please **do not** open a public GitHub issue. Use
[private vulnerability reporting](https://github.com/Masterplanner25/nodus-sentinel/security/advisories/new).

Include a description, steps to reproduce, and the potential impact.

A vulnerability in [Nodus](https://github.com/Masterplanner25/Nodus) belongs to that
repository.
