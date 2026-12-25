# std.process

The initial `std.process` module provides synchronous process execution.

## API

- `process.run(program: string) -> int` starts an executable directly, without a command shell. The program is searched using the platform executable search path when it is not an explicit path. This first version launches the program without additional arguments. It returns the child exit code; it returns `-1` when the process cannot be started or its status cannot be collected.
- `process.shell(command: string) -> int` asks the platform command interpreter to execute the supplied command. It returns the shell command's exit code, or `-1` when the shell invocation fails.

## Security

Prefer `process.run` when a fixed executable is sufficient. It does not interpret shell metacharacters, variable expansion, pipes, redirections, or command substitutions. Do not build a shell command by concatenating untrusted input: `process.shell` intentionally invokes the platform shell and is vulnerable to command injection if input is not safely validated/quoted.

Both functions are synchronous and inherit the parent process's standard input, output, and error streams. They do not capture output, expose a process handle, or support timeouts/cancellation in this initial version.

## Example

```yl
import std.process;

fn int main() {
    let int status = process.run("git");
    print(status);

    let int shell_status = process.shell("printf 'hello\\n'");
    print(shell_status);
    return 0;
}
```

The direct launch API currently accepts only an executable name or path. Argument vectors and output capture are planned for a later iteration after YLang has a suitable string-array representation.
