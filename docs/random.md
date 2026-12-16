# Random

YLang's random module provides a small, dependency-free pseudo-random API.

Import it with `import std.random;` and use:

- `random.integer(minimum, maximum) -> int`: uniformly selects an integer in the inclusive range. The runtime reports an error when the minimum exceeds the maximum.
- `random.decimal() -> float`: returns a value in the half-open interval `[0.0, 1.0)`.
- `random.boolean() -> bool`: returns a pseudo-random boolean.
- `random.seed(value) -> void`: resets the generator state. Use this for reproducible tests and simulations.

The implementation uses a fast xorshift64* pseudo-random generator, not a cryptographically secure random source. Do not use it for passwords, tokens, keys, or other security-sensitive values. The default seed is initialized from the current time and process address; call `random.seed` when deterministic output is required.

The lower-level compiler built-ins are `random.integer`, `random.float`, `random.bool`, and `random.seed`. They are implementation primitives used by the standard-library wrappers.
