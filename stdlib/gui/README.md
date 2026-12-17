# YLang GUI runtime

YLang provides an optional SDL2-backed GUI API through the compiler's built-in
`gui.*` namespace, plus a small C runtime for native integrations.

## YLang API

The compiler recognizes these calls directly; no import is required:

- `gui.init()` / `gui.shutdown()` — initialize and release the GUI runtime.
- `gui.create_window(title, width, height)` — create the single active window.
- `gui.poll()` — process events and report whether the window remains open.
- `gui.key_down(key)` — query a named SDL scancode.
- `gui.mouse_x()`, `gui.mouse_y()`, `gui.mouse_button_down(button)` — query input state.
- `gui.ticks_ms()` — read the monotonic SDL timer.
- `gui.clear(r, g, b)`, `gui.draw_rect(x, y, width, height, r, g, b)`, `gui.draw_line(...)`, `gui.draw_outline_rect(...)`, `gui.draw_point(...)`, `gui.draw_circle(...)`, `gui.fill_circle(...)`, `gui.present()` — draw and present a frame.
- `gui.last_error()` — retrieve the latest runtime error.
- `gui.close()` — destroy the active window.

See [the API contract](../../docs/GUI-API-SPEC.md), [YLang example](../../examples/gui.yl),
and [C example](../../examples/gui.c).

## C API

The optional C library exposes `ylgui_init`, window creation/polling,
clear/draw/present (including lines, points, outlines, and circles), window
destruction, shutdown, and error retrieval.
See [include/ylang/gui.h](../../include/ylang/gui.h).

## Build

Install SDL2 development headers and `pkg-config`, then run:

```sh
make gui gui-example
./build/gui-example
```

The compiler's ordinary non-GUI build and `ylang check` do not require SDL2.
Native GUI builds do. GUI/Game2D support is promoted for the tested SDL2 Linux
headless lifecycle; physical display and native macOS/Windows runtime behavior
remain platform-specific verification work. The API intentionally supports one
active window and does not provide a widget toolkit, arbitrary FFI, or a physics
engine.
