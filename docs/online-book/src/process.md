# Process Execution (std.process)

YLang 2.4.0.1 includes a small synchronous process API. Import it with `import std.process;`.

## Available functions

| Function | Return type | Behavior |
| --- | --- | --- |
| `process.run(program)` | `int` | Starts a program directly, waits for it, and returns its exit code. |
| `process.output(program)` | `owned_string` | Starts a program directly and captures its standard output. |
| `process.shell(command)` | `int` | Runs a command through the platform command interpreter and returns its exit code. |

The direct functions search for an executable using the platform search path when `program` is not an explicit path. The current API accepts only a program name or path: it does not accept an argument list, a custom working directory, or a custom environment.

`process.run` returns `-1` if the program cannot be started or its exit status cannot be collected. Otherwise, it returns the child process exit code, including non-zero codes returned by the child.

`process.output` captures stdout and leaves stderr connected to the parent process. It waits for the child but does not return its exit code. Captured output is limited to 64 MiB. If the program cannot be started, reading or waiting fails, or the output exceeds the limit, the function returns an empty owned string. Consequently, an empty result is ambiguous: it can mean valid empty stdout or a failure/limit condition.

`process.shell` returns `-1` if the shell invocation itself fails; otherwise it returns the command interpreter's exit status. Its command string is interpreted by the operating system's command shell.

## Example

```yl
import std.process;

fn int main() {
    let int status = process.run("git");
    print("git exit code:", status);

    let owned_string output = process.output("git");
    print(output);

    // Use shell only when shell syntax is required.
    let int shell_status = process.shell("echo hello");
    print(shell_status);
    return 0;
}
```

The example assumes that `git` is installed and available on the executable search path.

## Security

Prefer `process.run` or `process.output` when launching a known executable. They start the executable directly and do not interpret shell operators, pipes, redirections, variable expansion, or command substitution.

On Windows, `process.run` and `process.output` pass only the child's standard input, standard output (or the capture pipe), and standard error handles. Other inheritable handles in the YLang process are not passed to the child. Redirected standard streams remain connected to the child.

Use `process.shell` only when shell syntax is genuinely required. Never concatenate untrusted input into its command string: shell metacharacters can change the command being executed and cause command injection. Validate and safely quote any data that must be passed to a shell.

## Current limitations

- All three functions are synchronous and wait for completion.
- Direct execution accepts no additional arguments.
- There are no process handles, timeouts, cancellation, or signal-control APIs.
- `process.output` captures stdout only; stderr is inherited, and the child exit code is not returned.
- The 64 MiB output cap is strict. Excess bytes are drained to avoid blocking the child, discarded, and reported as an empty result.

See the [standard-library process reference](reference/PROCESS-MODULE.md) for the module contract and platform implementation notes.
