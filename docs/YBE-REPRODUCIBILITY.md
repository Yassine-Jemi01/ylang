# YBE Reproducibility Verification

## Purpose

`tools/ybe_verify.py` checks whether a YBE manifest produces identical declared
output bytes when executed in multiple fresh copies of the same workspace.

It is an opt-in verification tool, not a cache feature and not a security
sandbox. Every manifest command is executed. Run it only for trusted manifests.

## Usage

```sh
python3 tools/ybe_verify.py tools/ybe.example.json --root .
python3 tools/ybe_verify.py tools/ybe.example.json --root . --runs 3
python3 tools/ybe_verify.py tools/ybe.example.json --root . --keep-workspaces
```

The manifest must be inside the workspace. The verifier copies the workspace
for each run, excluding Git metadata, the local YBE cache, and Python test
caches. Each copy is built with `ybe.py --no-cache`; cache reuse therefore
cannot hide nondeterministic actions. It then SHA-256 hashes every declared
output and compares the complete output set.

Exit codes:

- `0`: all declared outputs matched across all runs.
- `1`: invalid invocation, missing output, or build execution failure.
- `2`: at least one declared output differed between runs.

## Scope and limitations

This establishes repeatability only for the tested workspace snapshot,
host, toolchain, environment, and number of runs. It does not prove
cross-machine, cross-OS, cross-architecture, or long-term reproducibility.
Absolute paths, timestamps, random values, undeclared external files,
network responses, and inherited environment variables may affect outputs.
The current YBE engine hashes the inherited environment conservatively but
does not provide hermetic execution or OS-level sandboxing.

Workspace copies can be large, and commands may access the network or files
outside the copied workspace. The verifier does not prevent either behavior.


## Cache invalidation explanations

When `ybe.py --explain` sees a cache miss, it compares the current action
descriptor with the last successful descriptor for the same action ID. It
reports changed input paths, environment variable names, command/tool identity,
dependency outputs, platform identity, or output declarations when those
fields differ. The first build reports that no previous successful action
record exists.

The state index is stored under the cache's `actions/state` directory and is
written atomically only after a successful action or verified cache hit.
Environment values are stored as SHA-256 digests, not plaintext; diagnostics
show variable names only. Command arguments are stored as a digest rather than
raw text. `--no-cache` does not read or write this state.
