# YLang GUI runtime

The optional GUI runtime is a small SDL2-backed C library.

## API

- `ylgui_init()` / `ylgui_shutdown()` — initialize and release SDL.
- `ylgui_window_create(title, width, height)` — create a window.
- `ylgui_window_poll(window)` — process events and report whether it remains open.
- `ylgui_clear(window, r, g, b)` — clear the frame.
- `ylgui_draw_rect(window, x, y, width, height, r, g, b)` — draw a filled rectangle.
- `ylgui_draw_line(window, x1, y1, x2, y2, r, g, b)` — draw a line.
- `ylgui_draw_outline_rect(window, x, y, width, height, r, g, b)` — draw a rectangle outline.
- `ylgui_draw_point(window, x, y, r, g, b)` — draw one pixel.
- `ylgui_draw_circle(window, center_x, center_y, radius, r, g, b)` — draw an outline circle.
- `ylgui_fill_circle(window, center_x, center_y, radius, r, g, b)` — draw a filled circle.
- `ylgui_present(window)` — present the frame.
- `ylgui_window_destroy(window)` — release the window and renderer.
- `ylgui_last_error()` — retrieve a readable error message.

See [include/ylang/gui.h](../../include/ylang/gui.h) and [examples/gui.c](../../examples/gui.c).

## Build

Install SDL2 development headers and `pkg-config`, then run:

```sh
make gui gui-example
./build/gui-example
```

The runtime is an optional target so users who do not need GUI support do not need SDL2. The YLang C backend also exposes the checked `gui.*` builtins, including the drawing primitives above. GUI support remains optional and requires SDL2 only for programs that use it.
