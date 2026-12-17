# std.ansi — ANSI escape sequences

`std.ansi` is a source-level module for composing ANSI/ECMA-48 terminal control sequences. It works in ordinary command-line programs and does not require `std.tui`, raw input mode, or a TUI initialization call.

## Example

```yl
import std.ansi;

fn int main() {
    terminal.write(ansi.fg_green());
    terminal.write_line("YLang is ready");
    terminal.write(ansi.reset());
    return 0;
}
```

The module returns escape sequences as strings. Write them with `terminal.write` or `terminal.write_line`, or compose them with ordinary strings.

## API

| Group | Functions |
|---|---|
| Styles | `reset`, `bold`, `dim`, `italic`, `underline`, `blink`, `reverse`, `conceal`, `strikethrough` |
| Foreground | `fg_black`, `fg_red`, `fg_green`, `fg_yellow`, `fg_blue`, `fg_magenta`, `fg_cyan`, `fg_white`, `fg_default` |
| Bright foreground | `fg_bright_black`, `fg_bright_red`, `fg_bright_green`, `fg_bright_yellow`, `fg_bright_blue`, `fg_bright_magenta`, `fg_bright_cyan`, `fg_bright_white` |
| Background | `bg_black`, `bg_red`, `bg_green`, `bg_yellow`, `bg_blue`, `bg_magenta`, `bg_cyan`, `bg_white`, `bg_default` |
| Bright background | `bg_bright_black`, `bg_bright_red`, `bg_bright_green`, `bg_bright_yellow`, `bg_bright_blue`, `bg_bright_magenta`, `bg_bright_cyan`, `bg_bright_white` |
| Screen and line | `clear_screen`, `clear_to_end_of_screen`, `clear_to_start_of_screen`, `clear_line`, `clear_to_end_of_line`, `clear_to_start_of_line` |
| Cursor | `cursor_home`, `cursor_up`, `cursor_down`, `cursor_right`, `cursor_left`, `cursor_next_line`, `cursor_previous_line`, `cursor_hide`, `cursor_show`, `cursor_save`, `cursor_restore` |
| Screen buffer | `alternate_screen_enter`, `alternate_screen_leave` |

Every function returns a `string`. Style/color sequences remain active until another sequence changes them; use `ansi.reset()` to restore the terminal's default rendition.

## Behavior and boundaries

- The module only constructs strings. It does not write output, change terminal modes, install signal handlers, or initialize raw-key input.
- ANSI sequences are returned unchanged even when stdout is redirected. The caller decides whether to emit them; this module does not perform TTY or terminal-capability detection.
- Terminal emulators differ in their support for styles and control sequences. Prefer basic SGR colors and styles when portability matters.
- Use `std.terminal` for line-oriented input/output. Use `std.tui` for raw key events, terminal dimensions, raw-mode lifecycle, and interactive screen loops. `std.ansi` can be used independently of both.
- The language's `\\e` string escape represents ESC (0x1B).

The C backend is supported. The module is installed with the other top-level `stdlib/*.yl` files.
