#include "ylang/gui.h"

#include <stdio.h>

static int fail(const char *operation)
{
    fprintf(stderr, "GUI runtime smoke failed at %s: %s\n",
            operation, ylgui_last_error());
    return 1;
}

int main(void)
{
    if (!ylgui_init()) return fail("init");

    if (ylgui_window_create("invalid dimensions", 0, 32) != NULL) {
        fprintf(stderr, "GUI runtime accepted a zero-width window\n");
        ylgui_shutdown();
        return 1;
    }

    YlguiWindow *window = ylgui_window_create("YLang headless smoke", 96, 64);
    if (window == NULL) {
        int result = fail("window creation");
        ylgui_shutdown();
        return result;
    }

    if (!ylgui_clear(window, 12, 18, 24)) {
        int result = fail("clear");
        ylgui_window_destroy(window);
        ylgui_shutdown();
        return result;
    }
    if (!ylgui_draw_rect(window, 4, 5, 20, 16, 80, 160, 220)) {
        int result = fail("draw rectangle");
        ylgui_window_destroy(window);
        ylgui_shutdown();
        return result;
    }
    if (!ylgui_present(window)) {
        int result = fail("present");
        ylgui_window_destroy(window);
        ylgui_shutdown();
        return result;
    }
    if (!ylgui_window_poll(window)) {
        int result = fail("poll");
        ylgui_window_destroy(window);
        ylgui_shutdown();
        return result;
    }

    ylgui_window_destroy(window);
    ylgui_window_destroy(NULL);
    ylgui_shutdown();
    ylgui_shutdown();
    return 0;
}
