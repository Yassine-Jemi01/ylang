#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 2 || !argv[1] || !*argv[1]) return 2;

    SECURITY_ATTRIBUTES security;
    memset(&security, 0, sizeof(security));
    security.nLength = sizeof(security);
    security.bInheritHandle = TRUE;

    const char *sentinel = "YL_PROCESS_HANDLE_SENTINEL_2_4_0_1";
    HANDLE handle = CreateFileA(
        "build/windows-smoke/process-handle-sentinel.tmp",
        GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        &security, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY, NULL);
    if (handle == INVALID_HANDLE_VALUE) return 3;

    DWORD written = 0U;
    BOOL wrote = WriteFile(handle, sentinel, (DWORD)strlen(sentinel),
                           &written, NULL);
    BOOL reset = SetFilePointer(handle, 0L, NULL, FILE_BEGIN) != INVALID_SET_FILE_POINTER;
    if (!wrote || written != (DWORD)strlen(sentinel) || !reset) {
        CloseHandle(handle);
        DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
        return 4;
    }

    char value[64];
    int value_length = snprintf(value, sizeof(value), "%llu",
                                (unsigned long long)(uintptr_t)handle);
    if (value_length <= 0 || (size_t)value_length >= sizeof(value) ||
        !SetEnvironmentVariableA("YL_PROCESS_HANDLE_SENTINEL", value)) {
        CloseHandle(handle);
        DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
        return 5;
    }

    size_t command_length = strlen(argv[1]);
    if (command_length > SIZE_MAX - 3U) {
        CloseHandle(handle);
        DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
        return 6;
    }
    char *command_line = malloc(command_length + 3U);
    if (!command_line) {
        CloseHandle(handle);
        DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
        return 7;
    }
    snprintf(command_line, command_length + 3U, "\"%s\"", argv[1]);

    STARTUPINFOA startup;
    PROCESS_INFORMATION process;
    memset(&startup, 0, sizeof(startup));
    memset(&process, 0, sizeof(process));
    startup.cb = sizeof(startup);
    BOOL created = CreateProcessA(NULL, command_line, NULL, NULL, TRUE,
                                  0U, NULL, NULL, &startup, &process);
    free(command_line);

    if (!created) {
        CloseHandle(handle);
        DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
        return 8;
    }

    DWORD waited = WaitForSingleObject(process.hProcess, INFINITE);
    DWORD exit_code = 9U;
    BOOL got_code = waited == WAIT_OBJECT_0 &&
                    GetExitCodeProcess(process.hProcess, &exit_code);
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    CloseHandle(handle);
    DeleteFileA("build/windows-smoke/process-handle-sentinel.tmp");
    return got_code ? (int)exit_code : 9;
}
