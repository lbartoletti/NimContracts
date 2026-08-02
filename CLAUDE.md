# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

NimContracts is a design-by-contract (DbC) library for Nim. It provides the
`contractual` macro/pragma that transforms procs, funcs, converters, methods,
iterators, and loops to enforce `require` / `ensure` / `invariant` / `promise`
clauses at runtime. Violations raise `*Defect` exceptions (subtypes of `Defect`,
not `Exception` — see `contracts/declarations/exceptions.nim`).

Requires Nim >= 1.4.0.

## Commands

- `nimble test` — compile and run every `*.nim` under `tests/` (the `tests` task
  walks the dir tree, skips `nimcache/`, and `nim c -r`'s each file). Use this as
  the default check.
- `nim c -r tests/isqrt.nim` — run a single test file. Mirror the flags the
  `tests` task sets when debugging: `--linedir:on --stacktrace:on --linetrace:on
  --debuginfo --path:. --define:explainContracts:0`.
- `nim c -r -d:explainContracts tests/foo.nim` — emit diagnostics explaining how
  each contract was instrumented (see README §"explainContracts").
- `nim c -d:release tests/foo.nim` — verify a contract compiles away in release
  (`require`/`ensure`/`promise`/type-invariant checks are ghost-gated and
  disabled in release mode; `tests/tfunc.nim` is the regression test for
  `func` and documents the release expectation). **Exception:** loop/iterator
  `invariant` and `variant` checks are emitted directly in the loop body, not
  ghost-gated, so they remain active in release (see `docs/ROADMAP.md`
  Phase M's release note).

There is no separate lint/format step; the CI (`.github/workflows/test.yml`)
just runs `nimble test -Y`.

## Architecture

The library is a compile-time AST transformer built on `macros`. There is no
runtime module imported by users — everything is generated. Source is organized
via Nim `include` (textual inclusion into one module), **not** `import`:

- `contracts.nim` — public entry point. Includes `overview` (the module doc),
  `declarations`, `features`, `contexts`. Disables `warning[ResultShadowed]`.
- `contracts/declarations/` — `keywords.nim` (the `Keyword` enum mapping
  `require/ensure/invariant/promise/body` plus the per-construct keyword sets
  `ContractKeywordsProc` / `ContractKeywordsIter` / `ContractKeywordsNormal`),
  `exceptions.nim` (defect hierarchy), `messages.nim` (format strings).
- `contracts/contexts/` — the transformation engine. `handleContext.nim` +
  `contextType.nim` hold the context object passed between handlers.
  `oldValueBinding.nim` implements the `` `old ``-value (backtick "previously")
  mechanism; `contractConds.nim` builds the condition-checking code;
  `outsideContext.nim` handles clauses appearing outside a callable;
  `explain.nim` drives the `explainContracts` diagnostics.
- `contracts/contexts/handlers/` — one handler per construct kind, dispatched
  from `findContract` in `findCon.nim`:
  - `conProc.nim` — `proc`/`func`/`converter`/`method` (all `nnkProcDef`-family;
    `func`/`nnkFuncDef` is a no-side-effect proc handled identically — see the
    `fix(contracts): support func` commit and `tests/tfunc.nim`).
  - `conIter.nim` — `iterator` (`nnkIteratorDef`).
  - `conLoop.nim` — `while`/`for` (`nnkWhileStmt`/`nnkForStmt`) loop invariants.
  - `findCon.nim` — also defines the `contractual*` macro itself, which just
    calls `findContract` on the block. `promise(...)` calls become
    `CustomContractDefect`-raising instances.
- `contracts/features/` — `quantifiers.nim` (forall/exists), `ghostCode.nim`.

When adding support for a new callable/construct kind: add its `nnk*` case to
`findContract` in `findCon.nim`, write/extend the matching handler in
`handlers/`, and add a regression test under `tests/`. The keyword sets in
`keywords.nim` determine which clauses are legal for each kind.

## Conventions

- Contract violations are `Defect`s. Raise/inherit from `ContractDefect` (or a
  specific subtype) — never `Exception`/`CatchableError`.
- Match the existing `include`-based file layout and `macros`/AST style; do not
  convert `include`s to `import`s — the single-module inclusion is intentional
  (symbols like `findChild`, the `result` shadow, and `warning[ResultShadowed]`
  scope rely on it).
- See `development` for the project's own TODO/DONE list (iterator code-gen bug,
  type invariants, more OOP for docs).