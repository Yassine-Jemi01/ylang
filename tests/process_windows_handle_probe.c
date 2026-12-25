#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
    char value[64];
    DWORD length = GetEnvironmentVariableA(
        "YL_PROCESS_HANDLE_SENTINEL", value, (DWORD)sizeof(value));
    if (length == 0U || length >= (DWORD)sizeof(value)) {
        fputs("HANDLE_TEST_ENV_MISSING\n", stdout);
        return 10;
    }

    char *end = NULL;
    unsigned long long raw = _strtoui64(value, &end, 10);
    if (!end || *end != '\0' || raw == 0ULL) {
        fputs("HANDLE_TEST_ENV_INVALID\n", stdout);
        return 11;
    }

    HANDLE candidate = (HANDLE)(uintptr_t)raw;
    DWORD flags = 0U;
    if (!GetHandleInformation(candidate, &flags) ||
        GetFileType(candidate) != FILE_TYPE_DISK) {
        fputs("HANDLE_ISOLATED\n", stdout);
        return 0;
    }

    static const char sentinel[] = "YL_PROCESS_HANDLE_SENTINEL_2_4_0_1";
    char contents[sizeof(sentinel)];
    DWORD bytes_read = 0U;
    if (ReadFile(candidate, contents, (DWORD)(sizeof(contents) - 1U),
                 &bytes_read, NULL) &&
        bytes_read == (DWORD)(sizeof(sentinel) - 1U) &&
        memcmp(contents, sentinel, sizeof(sentinel) - 1U) == 0) {
        fputs("HANDLE_LEAKED\n", stdout);
        return 1;
    }

    fputs("HANDLE_ISOLATED\n", stdout);
    return 0;
}
