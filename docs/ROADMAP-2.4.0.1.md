# YLang 2.4.0.1 — Maintenance Scope

YLang 2.4.0.1 is a patch release on top of the stable 2.4.0 line. It must preserve source compatibility and the documented 2.4 language model. This release is not a 3.0 preview and must not introduce a new backend, ownership model, syntax migration, or broad experimental feature.

## Goals

1. Fix confirmed compiler, runtime, standard-library, packaging, and cross-platform regressions.
2. Add focused regression tests for every confirmed fix.
3. Improve small standard-library gaps where the API can be implemented safely and consistently on supported platforms.
4. Keep platform claims evidence-based. Linux, macOS, Windows UCRT64, and the tested FreeBSD native compiler/runtime surface each have explicit CI coverage; this does not imply full feature parity.
5. Keep documentation, package metadata, editor grammar, and version strings synchronized.

## Delivered maintenance work

- [x] Add cross-platform `std.fs` directory listing, creation, move/rename, removal, and path-type inspection.
- [x] Harden file I/O error reporting and atomic-write behavior with regression coverage.
- [x] Exercise CLI validation, source loading, imports, and generated-output behavior in regression suites.
- [x] Review owned-string and array cleanup paths under ASan/UBSan.
- [x] Validate YSPM package contents, installation/removal, dependency, and upgrade lifecycle.
- [x] Validate YLanglings path handling, CLI lifecycle, editor diagnostics, and curriculum checks.
- [x] Document `std.process` in the English and Arabic online book, including shell opt-in and the 64 MiB capture boundary.
- [x] Restrict Windows `std.process.run`/`output` handle inheritance and test redirected standard streams plus sentinel-handle isolation.
- [x] Pass Linux GCC/Clang, macOS Clang, Windows UCRT64, and FreeBSD native compiler/runtime CI checks.

The broader issue backlog remains maintained independently; this maintenance roadmap records the scoped work shipped in 2.4.0.1.

## Out of scope

- LLVM or another backend.
- Self-hosting.
- General borrowing/lifetime analysis or new ownership rules.
- General async/concurrency, sockets, or a new package resolver.
- Breaking syntax or standard-library API changes.
- Experimental features copied from the 3.0 development line.

## Acceptance rule

Every included change has regression coverage and passed the applicable release gates. The final post-merge validation commit is `a7fb73b356b749d4af6f757d4f227a7df21a638a`; GitHub Actions CI run #6842 (attempt 2), Nix Flake run #1970, and the Pages deployment #572 succeeded.
