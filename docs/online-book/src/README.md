# The YLang Book

Welcome to **The YLang Book**, the official online guide to the YLang programming language, its compiler, and its tools.

This book is organized as a guided course and a technical reference. You can read it from the beginning to learn the language step by step, or use the chapter sidebar and search to jump directly to a feature. Code examples are copyable, the appearance can be changed, and previous/next navigation helps you move through the chapters.

The online edition is the canonical book. It is maintained alongside the compiler and its reference documents, so corrections can be published without maintaining a separate PDF edition. The tutorial explains how to use YLang; the reference chapters describe exact syntax, supported behavior, and known restrictions.

## Arabic edition

Read the separate [Arabic learning path](ar/start-here.html) or open the [Arabic documentation portal](https://yassine-jemi01.github.io/ylang/docs-ar.html). The Arabic edition has its own navigation and right-to-left layout.

## Which version does this book describe?

This edition documents **YLang 2.3.0**, the current stable release. Its [release notes](reference/CHANGELOG-2.3.0.md) summarize the compiler, standard-library, tooling, and documentation changes in this version. The [release roadmap](reference/ROADMAP-2.3.0.md) records the scope and explicit exclusions of that milestone.

## YLang 2.4 development status

YLang 2.4 is under active development and is **not a released version**. The [2.4 development changelog](reference/CHANGELOG-2.4.0.md) records the intended additions, while the [2.4 completion roadmap](reference/ROADMAP-2.4.0.md) is the authoritative list of accepted subsets, exclusions, and release gates. Stable 2.3.0 remains unchanged until 2.4 is released.

The 2.4 development scope promotes only bounded, documented subsets: immutable-by-default `let` with explicit `mut`; integer bitwise and shift operators on the C backend; structs and unit enums/exhaustive matching; C-backend `owned_string` cleanup; conservative local lexical `&T` / `&mut T` references; synchronous C-backend Binary I/O; bounded libcurl HTTP tasks/streaming and immutable JSON builders; and Linux SDL2 dummy-video GUI/Game2D plus mock/headless Voice lifecycle coverage. The exact limitations are documented in each reference chapter.

The following are **not** 2.4 release promises: non-lexical lifetime inference, general/path-sensitive alias analysis, returned or stored references, and a complete Rust-like borrow checker; full native Windows parity or MSVC; verified NixOS installation/runtime; full YSPM signature enforcement and a fully integrated secure package lifecycle (transaction/release hardening is tracked separately in an unmerged YSPM draft); a packaged Zed extension with real editor integration; and physical display/audio plus codec-specific streaming validation. The broader design proposals are also explicitly deferred: [C ABI FFI v1 (#144)](https://github.com/Yassine-Jemi01/ylang/issues/144), [additional raw-pointer safety/design work (#145)](https://github.com/Yassine-Jemi01/ylang/issues/145), [generics and traits (#146)](https://github.com/Yassine-Jemi01/ylang/issues/146), [dynamic arrays and aggregates (#147)](https://github.com/Yassine-Jemi01/ylang/issues/147), and [general async/concurrency/networking (#148)](https://github.com/Yassine-Jemi01/ylang/issues/148). The earlier follow-ups remain tracked separately: [general borrowing and lifetimes (#138)](https://github.com/Yassine-Jemi01/ylang/issues/138), [Windows parity (#139)](https://github.com/Yassine-Jemi01/ylang/issues/139), [NixOS and Flakes (#140)](https://github.com/Yassine-Jemi01/ylang/issues/140), [YSPM security lifecycle (#141)](https://github.com/Yassine-Jemi01/ylang/issues/141), [Zed runtime integration (#142)](https://github.com/Yassine-Jemi01/ylang/issues/142), and [physical multimedia/streaming validation (#143)](https://github.com/Yassine-Jemi01/ylang/issues/143).

YLang does not claim Rust-level memory safety and does not provide a security sandbox. `Option<T>` and `Result<T, E>` remain design proposals, not supported language constructs. A construct accepted by one compiler stage does not guarantee support by every backend or platform.

## A recommended reading path

1. Read the [Introduction](introduction.md) to understand YLang's goals and support boundaries.
2. [Install YLang](getting-started.md) and verify that the compiler and C toolchain work.
3. Write, check, build, and run [your first program](hello-world.md).
4. Learn the [compiler workflow](compiler-workflow.md) so you can distinguish source checking, code generation, and native compilation.
5. Practice by repairing small programs with [YLanglings](ylanglings.md), the offline compiler-backed exercise track.
6. Study [program structure](language-basics.md), [types and conversions](types.md), and [functions and modules](modules.md).
7. Explore the [standard library](standard-library.md), then use the reference chapters when you need exact details.
8. Try [GUI and Game2D](gui-game2d.md) only after the command-line workflow is working.

## How to use this book

- **Tutorial chapters** introduce a topic, explain why it matters, and walk through small examples.
- **Reference chapters** document syntax, contracts, error codes, platform requirements, and limitations.
- **Release notes and roadmaps** describe a particular release or proposal. A design document is not proof that a feature has shipped.
- **Compiler diagnostics** should be read with their complete error code and message; use the [Compiler Error Codes](reference/error-codes.md) chapter when investigating a failure.

For source code, issue reports, and release downloads, visit the [YLang GitHub repository](https://github.com/Yassine-Jemi01/ylang).

The book is continuously maintained with the project. If an example appears to disagree with the compiler, check the canonical [language specification](reference/language-spec.md) and report the mismatch with a minimal reproducible example.