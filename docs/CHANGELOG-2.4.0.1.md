# YLang 2.4.0.1 — Maintenance Release

YLang 2.4.0.1 is a compatibility-preserving maintenance update to YLang 2.4.0 Mango.

## Fixes

- Reject directories and other non-regular paths before sizing text-read buffers, preventing oversized or invalid allocations. Reset stale `errno` state and check rewind/close results so read failures are reported accurately.
- Fix the YSPM CI archive inspection so it checks the version-matched changelog and roadmap instead of hard-coding the 2.4.0 roadmap path.
- Update the unified installer’s shared source directory and banner for the 2.4.0.1 maintenance line.
- Add the 2.4.0.1 changelog, roadmap, and checklist to the generated online-book reference set, and synchronize the historical 2.4.0 book changelog with the stable source document.

- Add `std.fs.list_dir`, `create_dir`, `move_path`, `rename`, `remove`, `is_file`, and `is_dir` with POSIX and Windows runtime implementations.

- Separate generic parser expected-token errors (`E1006`) from malformed `switch` arm errors (`E1002`), with regression tests for both cases.

## Small standard-library improvements

- Add `string.line_count` and `string.line_at` so programs can iterate newline-delimited results such as `fs.list_dir` without requiring generic string arrays.
- Extend VS Code autocomplete and signature help to all seven `std.fs` operations; bump the language-support extension to 0.8.2.
- Provide basic directory inspection and mutation without shelling out to external utilities.

- Fix Windows UCRT64 regular-file checks by matching the CRT stat structure and function ABI.
- Add regression coverage for line extraction preserving carriage returns in CRLF input; line indexes remain zero-based.

## Compatibility

- The release remains on the YLang 2.4 language and C17 backend.
- No YLang 3.0 development features are included.
- Platform support claims are limited to systems with passing native release checks.

- Add the initial synchronous `std.process` API: direct executable launch via `process.run`, captured standard output via `process.output` (64 MiB limit), and explicitly opt-in shell execution via `process.shell`. Direct launch accepts an executable name/path without extra arguments; async handles, timeouts, and cancellation remain deferred.

- Fix `std.process.output` at the 64 MiB limit: continue draining excess child output without retaining it, preventing a full-pipe wait deadlock; add a 65 MiB regression test.
