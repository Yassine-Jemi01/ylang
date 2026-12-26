# YLang 2.4.0.1 — Maintenance Scope

YLang 2.4.0.1 is a patch release on top of the stable 2.4.0 line. It must preserve source compatibility and the documented 2.4 language model. This release is not a 3.0 preview and must not introduce a new backend, ownership model, syntax migration, or broad experimental feature.

## Goals

1. Fix confirmed compiler, runtime, standard-library, packaging, and cross-platform regressions.
2. Add focused regression tests for every confirmed fix.
3. Improve small standard-library gaps where the API can be implemented safely and consistently on supported platforms.
4. Keep Linux, macOS, and Windows behavior explicit; do not claim FreeBSD support without a native passing job.
5. Keep documentation, package metadata, editor grammar, and version strings synchronized.

## Candidate work

- [ ] Audit open bug reports, recent changes since v2.4.0, and existing release-gate failures.
- [ ] Add safe filesystem directory operations to `std.fs` if the cross-platform contract and tests are complete.
- [ ] Review I/O error reporting and atomic-write behavior.
- [ ] Review CLI argument validation, source loading, imports, and generated-output publication.
- [ ] Review owned-string and array cleanup paths under ASan/UBSan.
- [ ] Review YSPM package contents and install/uninstall safety.
- [ ] Review YLanglings path handling and editor diagnostics.
- [ ] Document `std.process` in the English and Arabic online book, including the command-injection boundary and 64 MiB capture behavior.
- [ ] Restrict Windows `std.process.run`/`output` handle inheritance to required child standard streams and capture pipe; test redirected stdin/stdout/stderr and sentinel-handle isolation.
- [ ] Run GCC, Clang, macOS, and native Windows checks on one exact candidate commit.

## Out of scope

- LLVM or another backend.
- Self-hosting.
- General borrowing/lifetime analysis or new ownership rules.
- General async/concurrency, sockets, or a new package resolver.
- Breaking syntax or standard-library API changes.
- Experimental features copied from the 3.0 development line.

## Acceptance rule

Every included change must have a regression test and pass the applicable release gates on the exact final candidate SHA. An item without reproducible evidence remains deferred.
