# Random

YLang's `random` built-ins provide a small, dependency-free pseudo-random API.

- `random.int(minimum, maximum) -> int`: uniformly selects an integer in the inclusive range. The runtime reports an error when the minimum exceeds the maximum.
- `random.float() -> float`: returns a value in the half-open interval `[0.0, 1.0)`.
- `random.bool() -> bool`: returns a pseudo-random boolean.
- `random.seed(value) -> void`: resets the generator state. Use this for reproducible tests and simulations.

The generator is a fast xorshift64* PRNG, not a cryptographically secure random source. Do not use it for passwords, tokens, keys, or security-sensitive values. The default seed is initialized from the current time and process address; call `random.seed` when deterministic output is required.
