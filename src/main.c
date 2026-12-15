#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include "ylang/compiler.h"

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef YLANG_VERSION
#define YLANG_VERSION "2.2.0"
#endif

static int set_environment(const char *name, const char *value)
{
#ifdef _WIN32
    return _putenv_s(name, value);
#else
    return setenv(name, value, 1);
#endif
}

static void usage(FILE *stream)
{
    fputs(
        "YLang v" YLANG_VERSION " — compiled language toolchain\n\n"
        "Usage:\n"
        "  ylang check <file.yl>\n"
        "  ylang build <file.yl> [-o executable] [--cc gcc|clang]\n"
        "  ylang build <file.yl> [--link-dir dir] [--link-lib lib]\n"
        "  ylang debug <file.yl> [-o executable] [--cc gcc|clang]\n"
        "  ylang build-asm <file.yl> [-o executable]\n"
        "  ylang emit-c <file.yl> [-o generated.c]\n"
        "  ylang emit-asm <file.yl> [-o generated.asm]\n"
        "  ylang fix <file.yl> -o fixed.yl\n"
        "  ylang help  |  ylang --help  |  ylang -h\n"
        "  ylang version  |  ylang --version  |  ylang -V\n\n"
        "Commands:\n"
        "  check      Parse the source and validate types without producing a binary.\n"
        "  build      Generate C and invoke GCC or Clang to create a native executable.\n"
        "  debug      Build with debug symbols and launch GDB (Linux) or LLDB (macOS).\n"
        "  build-asm  Build the supported subset with NASM and ld (Linux x86-64).\n"
        "  emit-c     Write the generated C source for inspection.\n"
        "  emit-asm   Emit experimental Linux x86-64 NASM assembly for the supported subset.\n"
        "  fix        Apply high-confidence safe fixes to a new source file.\n"
        "  help       Print this command reference.\n"
        "  version    Print the compiler version.\n",
        stream);
}

int main(int argc, char **argv)
{
    if (argc == 2 && (strcmp(argv[1], "--version") == 0 || strcmp(argv[1], "-V") == 0 ||
                      strcmp(argv[1], "version") == 0)) {
        puts("YLang compiler " YLANG_VERSION " (C backend: GCC/Clang; experimental NASM output)");
        return 0;
    }
    if (argc == 2 && (strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0 ||
                      strcmp(argv[1], "help") == 0)) {
        usage(stdout);
        return 0;
    }
    if (argc < 3) {
        usage(stderr);
        return 64;
    }
    const char *command = argv[1];
    if (strcmp(command, "check") != 0 && strcmp(command, "build") != 0 &&
        strcmp(command, "debug") != 0 && strcmp(command, "emit-c") != 0 &&
        strcmp(command, "emit-asm") != 0 && strcmp(command, "build-asm") != 0 &&
        strcmp(command, "fix") != 0) {
        fprintf(stderr, "ylang: unknown command '%s'\n\n", command);
        usage(stderr);
        return 64;
    }
    if (argc == 3 && (strcmp(argv[2], "--help") == 0 ||
                      strcmp(argv[2], "-h") == 0)) {
        usage(stdout);
        return 0;
    }
    const char *input = argv[2];
    const char *output = NULL;
    bool output_option_set = false;
    const char *cc = "gcc";
    bool cc_option_set = false;
    char link_dirs[4096] = "";
    char link_libs[4096] = "";
    bool link_option_set = false;
    for (int i = 3; i < argc; i++) {
        if (strcmp(argv[i], "-o") == 0) {
            if (i + 1 >= argc) {
                fputs("ylang: -o needs an output path\n", stderr);
                return 64;
            }
            output = argv[++i];
            if (output[0] == '\0') {
                fputs("ylang: -o needs a non-empty output path\n", stderr);
                return 64;
            }
            if (output_option_set) {
                fputs("ylang: -o may be specified only once\n", stderr);
                return 64;
            }
            output_option_set = true;
        } else if (strcmp(argv[i], "--cc") == 0) {
            if (i + 1 >= argc) {
                fputs("ylang: --cc needs gcc or clang\n", stderr);
                return 64;
            }
            if (cc_option_set) {
                fputs("ylang: --cc may be specified only once\n", stderr);
                return 64;
            }
            cc = argv[++i];
            cc_option_set = true;
            if (strcmp(cc, "gcc") != 0 && strcmp(cc, "clang") != 0) {
                fputs("ylang: supported native compilers are gcc and clang\n", stderr);
                return 64;
            }
        } else if (strcmp(argv[i], "--link-dir") == 0) {
            link_option_set = true;
            if (i + 1 >= argc || argv[i + 1][0] == '\0') {
                fputs("ylang: --link-dir needs a non-empty directory\n", stderr);
                return 64;
            }
            const char *dir = argv[++i];
            size_t used = strlen(link_dirs);
            size_t add = strlen(dir);
            if (used != 0U && used + 1U >= sizeof(link_dirs)) {
                fputs("ylang: too many or too long --link-dir options\n", stderr);
                return 64;
            }
            if (used != 0U) link_dirs[used++] = ';';
            if (used + add >= sizeof(link_dirs)) {
                fputs("ylang: too many or too long --link-dir options\n", stderr);
                return 64;
            }
            memcpy(link_dirs + used, dir, add + 1U);
        } else if (strcmp(argv[i], "--link-lib") == 0) {
            link_option_set = true;
            if (i + 1 >= argc || argv[i + 1][0] == '\0') {
                fputs("ylang: --link-lib needs a non-empty library name\n", stderr);
                return 64;
            }
            const char *lib = argv[++i];
            if (strchr(lib, '/') != NULL || strchr(lib, '\\') != NULL ||
                strchr(lib, ';') != NULL || strchr(lib, ':') != NULL) {
                fputs("ylang: --link-lib accepts a library name only, not a path or linker directive\n", stderr);
                return 64;
            }
            size_t used = strlen(link_libs);
            size_t add = strlen(lib);
            if (used != 0U && used + 1U >= sizeof(link_libs)) {
                fputs("ylang: too many or too long --link-lib options\n", stderr);
                return 64;
            }
            if (used != 0U) link_libs[used++] = ';';
            if (used + add >= sizeof(link_libs)) {
                fputs("ylang: too many or too long --link-lib options\n", stderr);
                return 64;
            }
            memcpy(link_libs + used, lib, add + 1U);
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            usage(stdout);
            return 0;
        } else {
            fprintf(stderr, "ylang: unexpected argument '%s'\n", argv[i]);
            usage(stderr);
            return 64;
        }
    }
    if (cc_option_set && strcmp(command, "build") != 0 &&
        strcmp(command, "debug") != 0) {
        fputs("ylang: --cc is only supported by build and debug\n", stderr);
        return 64;
    }
    if (link_option_set && strcmp(command, "build") != 0 &&
        strcmp(command, "debug") != 0) {
        fputs("ylang: --link-dir and --link-lib are only supported by build and debug\n", stderr);
        return 64;
    }
    if (strcmp(command, "check") == 0 && output) {
        fputs("ylang: check does not accept -o\n", stderr);
        return 64;
    }
    if (strcmp(command, "fix") == 0 && !output) {
        fputs("ylang: fix requires -o <fixed.yl>; the original file is never changed implicitly\n", stderr);
        return 64;
    }
    if (set_environment("YLANG_LINK_DIRS", link_dirs) != 0 ||
        set_environment("YLANG_LINK_LIBS", link_libs) != 0) {
        fputs("ylang: could not set native linker configuration\n", stderr);
        return 64;
    }
    return ylang_run(command, input, output, cc);
}
