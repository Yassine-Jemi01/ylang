# YLang Book — Deep Chapter Authoring Standard

This contributor guide defines how the learning book should teach YLang. It is not a language specification.

## Goal: teach, do not summarize

A reader should finish a chapter able to explain the concept and use it without guessing. Do not compress unrelated subjects into one page or replace teaching with a syntax list. The Rust book is a reference for progression: motivate one concept, introduce a small example, inspect it, show verified mistakes, improve the example, then apply the idea. Do not copy Rust text or imply YLang has Rust features it does not ship.

## One chapter, one main subject

- Give each chapter one primary learning objective.
- Split subjects that need different mental models. Functions and modules, for example, are separate chapters.
- A chapter may be long when the subject genuinely requires depth. Do not inflate it to hit an arbitrary page count.
- State prerequisites, introduce terms before using them, and teach ideas in dependency order.
- Start with a real problem, then move from the smallest working example to a complete program.

## Learning-chapter structure

Use the applicable parts of this structure:

1. **Why it exists:** the problem the feature solves.
2. **Mental model:** what happens and why, not only what to type.
3. **Syntax anatomy:** every meaningful keyword, name, type, parameter, operator, and punctuation mark.
4. **First working example:** the smallest complete program and its expected output.
5. **Walkthrough:** explain meaningful lines and trace the flow of execution.
6. **Variations:** change one thing at a time and explain the difference.
7. **Compiler feedback:** show invalid examples only when verified with the target compiler. Distinguish compile errors, runtime failures, and deliberately incomplete snippets.
8. **Edge cases and limits:** cover relevant boundaries, side effects, ownership, platform requirements, and unsupported behavior.
9. **Complete example:** combine the taught ideas without unexplained syntax.
10. **One integrated exercise:** one meaningful task with requirements, test data, expected behavior, and acceptance criteria—not five unrelated mini-exercises.
11. **Summary and next step:** recap the mental model and point to the next chapter or canonical reference.

Multiple worked examples are encouraged. The exercise count stays focused; depth comes from explanation, examples, and careful walkthroughs.

## Document every public API function separately

A standard-library chapter must not hide functions in a one-line list or a signature-only table. Give every public function its own subsection or clearly separated entry.

For each function, document every applicable item below:

- **Purpose:** what the function does and when to choose it.
- **Exact signature:** function name, parameter types, and return type in the shipped release.
- **Parameters:** each one separately, including accepted values, units, valid ranges, defaults, and whether it is consumed or mutated when known.
- **Return value:** type, meaning, ownership, and how failure is represented.
- **Behavior:** details such as ordering, encoding, rounding, buffering, blocking, or mutation.
- **Failure conditions:** invalid inputs, range errors, missing files, network failures, native-library errors, and documented failure modes.
- **Side effects:** console, filesystem, network, environment, global state, resource allocation, or mutation.
- **Resource rules:** what must be freed, closed, moved, or kept alive, and what cleanup is automatic.
- **Platform and version notes:** backend restrictions, optional dependencies, OS limits, and version availability.
- **Minimal working example:** code checked against the target release, plus expected output or a precise explanation when output is nondeterministic.
- **Call walkthrough:** explain every argument and the returned result.

Omit fields that do not apply. Never invent defaults, errors, return contracts, side effects, or performance guarantees. Unknown details must be checked against source, tests, and implementation before publication.

## Accuracy rules

- The stable compiler, tests, shipped standard-library source, and release-specific reference define implemented behavior.
- A roadmap, RFC, design note, issue, or experimental branch is not proof that a feature exists in the stable release.
- Mark limitations clearly. Do not call YLang Rust, claim a complete Rust-style borrow checker, or imply unsupported generics, traits, `impl`, `Option`, or `Result` exist.
- Every code block must use current recommended syntax and explicit local types.
- Never fabricate compiler diagnostics. Capture output from the real compiler or describe the error class without presenting invented text as an actual diagnostic.
- Keep shell commands separate from YLang source, and show filenames or working directories when relevant.
- State optional native packages, backend, OS, device, and network prerequisites.

## Arabic and English parity

- Every main learning chapter needs both English and Arabic editions.
- Both editions must teach the same concepts, constraints, examples, outputs, and exercise acceptance criteria.
- Keep code samples identical unless a deliberate locale-specific difference is needed; document that difference.
- Translate explanations naturally. Keep language keywords, API identifiers, commands, filenames, and compiler diagnostics unchanged.
- Never present an English reference link as a completed Arabic translation. Label untranslated material honestly.
- Update both summaries and all cross-links whenever chapters are added, split, renamed, or moved.

## Completion checklist

- [ ] One clear subject and learning outcome.
- [ ] Prerequisites and terminology explained before use.
- [ ] Syntax and every meaningful part of the examples explained.
- [ ] Examples checked with the target compiler and relevant tests where practical.
- [ ] Invalid examples marked and verified.
- [ ] API functions documented individually with exact contracts.
- [ ] Limits, side effects, resources, and platform requirements stated.
- [ ] One integrated exercise includes acceptance criteria.
- [ ] English and Arabic content have equivalent depth and code.
- [ ] Both book builds, links, and print/PDF output checked.
