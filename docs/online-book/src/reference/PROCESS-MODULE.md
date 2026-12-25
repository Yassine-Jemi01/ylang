# std.process

The initial `std.process` module provides synchronous process execution.

## API

- `process.run(program: string) -> int` starts an executable directly, without a command shell. The program is searched using the platform executable search path when it is not an explicit path. This first version launches the program without additional arguments. It returns the child exit code; it returns `-1` when the process cannot be started or its status cannot be collected.
- `process.output(program: string) -> owned_string` starts an executable directly, captures its standard output, waits for completion, and returns an owned string. It accepts no additional arguments. Launch/read/wait failures return an empty owned string. If output exceeds 64 MiB, the excess is drained and discarded without being retained, then an empty owned string is returned.
- `process.shell(command: string) -> int` asks the platform command interpreter to execute the supplied command. It returns the shell command's exit code, or `-1` when the shell invocation fails.


On Windows, `process.run` and `process.output` use an explicit inherited-handle list containing only the child's standard input, standard output (or the capture pipe for `process.output`), and standard error. Other inheritable handles owned by the parent process are not passed to the child. If the parent has no standard input, output, or error handle, the child receives an inheritable `NUL` handle for that stream.

## Security

Prefer `process.run` or `process.output` when a fixed executable is sufficient. They do not interpret shell metacharacters, variable expansion, pipes, redirections, or command substitutions. Do not build a shell command by concatenating untrusted input: `process.shell` intentionally invokes the platform shell and is vulnerable to command injection if input is not safely validated/quoted.

`process.run` and `process.shell` inherit the parent process streams. `process.output` captures stdout and leaves stderr inherited. All three functions are synchronous; none expose a process handle or support timeouts/cancellation in this initial version. Captured output is limited to 64 MiB.

## Example

```yl
import std.process;

fn int main() {
    let int status = process.run("git");
    print(status);

    let owned_string captured = process.output("git");
    print(captured);

    // Use shell only when shell syntax is explicitly required.
    let int shell_status = process.shell("echo hello");
    print(shell_status);
    return 0;
}
```

The direct launch APIs currently accept only an executable name or path. Argument vectors are deferred until YLang has a suitable string-array representation.
