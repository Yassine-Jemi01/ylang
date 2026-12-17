#define _XOPEN_SOURCE 700
#define _POSIX_C_SOURCE 200809L
#include "internal.h"

#include <errno.h>
#include <ctype.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define YLANG_MAX_MODULE_DEPTH 256U
#define YLANG_MAX_MODULE_COUNT 1024U

#ifndef YLANG_SHARE_DIR
#define YLANG_SHARE_DIR "/usr/local/share/ylang"
#endif

static void set_module_context(Compiler *compiler, Module *module)
{
    compiler->filename = module->path;
    compiler->source = module->source;
    compiler->source_length = module->source_length;
    compiler->current_module = module;
}

static char *canonical_path(Compiler *compiler, const char *path)
{
#ifdef _WIN32
    char *resolved = _fullpath(NULL, path, 0);
#else
    char *resolved = realpath(path, NULL);
#endif
    if (!resolved) return NULL;
    char *copy = arena_strndup(&compiler->arena, resolved, strlen(resolved));
    free(resolved);
    return copy;
}

static bool canonical_paths_equal(const char *left, const char *right);

static Module *find_module(Compiler *compiler, const char *canonical)
{
    for (size_t i = 0; i < compiler->module_count; i++) {
        Module *module = compiler->modules[i];
        if (module->canonical_path &&
            canonical_paths_equal(module->canonical_path, canonical)) return module;
    }
    return NULL;
}

static Module *new_module(Compiler *compiler, const char *path,
                          const char *canonical, char *source,
                          size_t source_length, bool is_root)
{
    Module *module = arena_alloc(&compiler->arena, sizeof(*module));
    module->path = arena_strndup(&compiler->arena, path, strlen(path));
    module->canonical_path = arena_strndup(&compiler->arena, canonical,
                                           strlen(canonical));
    module->source = source;
    module->source_length = source_length;
    module->id = compiler->module_count;
    module->is_root = is_root;
    compiler->modules = arena_vector_append(&compiler->arena,
        compiler->modules, compiler->module_count,
        sizeof(*compiler->modules), &module);
    compiler->module_count++;
    compiler->module_total_source_bytes += source_length;
    if (is_root) compiler->root_module = module;
    return module;
}

static bool path_separator_char(char ch)
{
#ifdef _WIN32
    return ch == '/' || ch == '\\';
#else
    return ch == '/';
#endif
}

static bool canonical_paths_equal(const char *left, const char *right)
{
#ifdef _WIN32
    while (*left && *right) {
        unsigned char a = (unsigned char)*left++;
        unsigned char b = (unsigned char)*right++;
        if (path_separator_char((char)a) && path_separator_char((char)b)) continue;
        if (tolower(a) != tolower(b)) return false;
    }
    return *left == '\0' && *right == '\0';
#else
    return strcmp(left, right) == 0;
#endif
}

static bool path_is_absolute(const char *path)
{
#ifdef _WIN32
    return path_separator_char(path[0]) ||
           (isalpha((unsigned char)path[0]) && path[1] == ':' &&
            path_separator_char(path[2]));
#else
    return path[0] == '/';
#endif
}

static const char *last_path_separator(const char *path)
{
    const char *slash = strrchr(path, '/');
#ifdef _WIN32
    const char *backslash = strrchr(path, '\\');
    if (!slash) return backslash;
    if (!backslash) return slash;
    return slash > backslash ? slash : backslash;
#else
    return slash;
#endif
}

static char *canonical_join(Compiler *compiler, const char *directory,
                            size_t directory_length, const char *requested)
{
    size_t requested_length = strlen(requested);
    size_t separator = directory_length > 0U &&
                       path_separator_char(directory[directory_length - 1U]) ? 0U : 1U;
    if (directory_length > SIZE_MAX - requested_length - separator - 1U) {
        errno = ENAMETOOLONG;
        return NULL;
    }
    size_t size = directory_length + separator + requested_length + 1U;
    char *joined = arena_alloc(&compiler->arena, size);
    memcpy(joined, directory, directory_length);
    size_t offset = directory_length;
#ifdef _WIN32
    if (separator) joined[offset++] = '\\';
#else
    if (separator) joined[offset++] = '/';
#endif
    memcpy(joined + offset, requested, requested_length + 1U);
    return canonical_path(compiler, joined);
}

static char *resolve_std_module_path(Compiler *compiler,
                                        const char *requested)
{
    const char *module = requested + 4U;
    if (strncmp(requested, "std.", 4U) != 0 || *module == '\0') return NULL;

    size_t length = strlen(module);
    if (length > SIZE_MAX - 4U) return NULL;
    char *relative = arena_alloc(&compiler->arena, length + 4U);
    for (size_t i = 0; i < length; i++) {
        unsigned char ch = (unsigned char)module[i];
        if (ch == '.') {
            relative[i] = '/';
        } else if ((ch >= 'a' && ch <= 'z') ||
                   (ch >= 'A' && ch <= 'Z') ||
                   (ch >= '0' && ch <= '9') || ch == '_') {
            relative[i] = (char)ch;
        } else {
            errno = EINVAL;
            return NULL;
        }
    }
    memcpy(relative + length, ".yl", 4U);

    /* Prefer the repository's source tree; this path is independent of
       YLANG_PATH and therefore deterministic for std.* imports. */
    char *resolved = canonical_join(compiler, "stdlib", 6U, relative);
    if (resolved) return resolved;

    /* Installed builds place modules below share/ylang/stdlib. */
    char *installed = canonical_join(compiler, YLANG_SHARE_DIR,
                                     strlen(YLANG_SHARE_DIR), "stdlib");
    if (!installed) return NULL;
    return canonical_join(compiler, installed, strlen(installed), relative);
}

static char *resolve_import_path(Compiler *compiler, Module *from,
                                 const char *requested)
{
    if (strncmp(requested, "std.", 4U) == 0)
        return resolve_std_module_path(compiler, requested);
    if (path_is_absolute(requested)) return canonical_path(compiler, requested);

    /* Prefer paths relative to the importing file. */
    const char *base = from->canonical_path ? from->canonical_path : from->path;
    const char *slash = last_path_separator(base);
    size_t directory_length;
    if (!slash) {
        base = ".";
        directory_length = 1U;
    } else if (slash == base) {
        directory_length = 1U;
    } else {
        directory_length = (size_t)(slash - base);
    }
    char *resolved = canonical_join(compiler, base, directory_length, requested);
    if (resolved) return resolved;

    /* YLANG_PATH uses the platform's conventional path-list separator. */
    const char *search_path = getenv("YLANG_PATH");
    if (!search_path || !*search_path) return NULL;
    const char *entry = search_path;
    while (*entry) {
#ifdef _WIN32
        const char *end = strchr(entry, ';');
#else
        const char *end = strchr(entry, ':');
#endif
        size_t entry_length = end ? (size_t)(end - entry) : strlen(entry);
        if (entry_length > 0U) {
            resolved = canonical_join(compiler, entry, entry_length, requested);
            if (resolved) return resolved;
        }
        if (!end) break;
        entry = end + 1;
    }
    return NULL;
}

static char *read_module_source(Compiler *compiler, const char *path,
                                size_t *length)
{
    FILE *file = fopen(path, "rb");
    if (!file) return NULL;
    if (fseek(file, 0, SEEK_END) != 0) {
        int saved = errno; fclose(file); errno = saved; return NULL;
    }
    long file_size = ftell(file);
    if (file_size < 0 || fseek(file, 0, SEEK_SET) != 0) {
        int saved = errno ? errno : EIO;
        fclose(file); errno = saved; return NULL;
    }
    if ((uintmax_t)file_size >= (uintmax_t)SIZE_MAX) {
        fclose(file); errno = EFBIG; return NULL;
    }
    size_t size = (size_t)file_size;
    if (compiler->module_total_source_bytes > YLANG_MAX_PROJECT_SOURCE_BYTES ||
        size > YLANG_MAX_PROJECT_SOURCE_BYTES - compiler->module_total_source_bytes) {
        fclose(file);
        errno = EFBIG;
        return NULL;
    }
    char *temporary = malloc(size + 1U);
    if (!temporary) { fclose(file); errno = ENOMEM; return NULL; }
    size_t got = fread(temporary, 1, size, file);
    bool okay = got == size && ferror(file) == 0;
    int saved = errno;
    fclose(file);
    if (!okay) {
        free(temporary); errno = saved ? saved : EIO; return NULL;
    }
    if (memchr(temporary, '\0', size) != NULL) {
        free(temporary); errno = EILSEQ; return NULL;
    }
    temporary[size] = '\0';
    char *source = arena_alloc(&compiler->arena, size + 1U);
    memcpy(source, temporary, size + 1U);
    free(temporary);
    *length = size;
    return source;
}

static Function *module_find_function(Module *module, const char *name)
{
    if (!module || !module->program) return NULL;
    for (size_t i = 0; i < module->program->function_count; i++) {
        Function *function = module->program->functions[i];
        if (strcmp(function->name, name) == 0) return function;
    }
    return NULL;
}

static VarDecl *module_find_global(Module *module, const char *name)
{
    if (!module || !module->program) return NULL;
    for (size_t i = 0; i < module->program->global_count; i++) {
        VarDecl *variable = module->program->globals[i];
        if (strcmp(variable->name, name) == 0) return variable;
    }
    return NULL;
}

static bool module_owns_name(Module *module, const char *name)
{
    return module_find_function(module, name) != NULL ||
           module_find_global(module, name) != NULL;
}

static bool import_binding_seen_before(Module *module, size_t import_index,
                                       size_t name_index, const char *name)
{
    for (size_t i = 0; i <= import_index; i++) {
        ImportDecl *import = module->program->imports[i];
        if (import->is_module_import) {
            if (i < import_index && import->module_alias &&
                strcmp(import->module_alias, name) == 0) return true;
            continue;
        }
        size_t limit = i == import_index ? name_index : import->name_count;
        for (size_t j = 0; j < limit; j++)
            if (strcmp(import->names[j]->name, name) == 0) return true;
    }
    return false;
}

static bool bind_imports(Compiler *compiler, Module *module)
{
    bool okay = true;
    set_module_context(compiler, module);
    for (size_t i = 0; i < module->program->import_count; i++) {
        ImportDecl *import = module->program->imports[i];
        Module *target = import->target;
        if (import->is_module_import) {
            const char *alias = import->module_alias ? import->module_alias : "";
            if (alias[0] == '\0' ||
                import_binding_seen_before(module, i, 0U, alias) ||
                module_owns_name(module, alias)) {
                diagnostic(compiler, import->token, "error", "E1025",
                           "The imported module alias conflicts with another local binding.",
                           "Choose a unique module alias or rename the local declaration.");
                okay = false;
            }
            continue;
        }
        for (size_t j = 0; j < import->name_count; j++) {
            ImportName *name = import->names[j];
            if (import_binding_seen_before(module, i, j, name->name)) {
                diagnostic(compiler, name->token, "error", "E1025",
                           "This name is imported more than once into the same module.",
                           "Remove the duplicate import or use a distinct exported name.");
                okay = false;
                continue;
            }
            if (module_owns_name(module, name->name)) {
                diagnostic(compiler, name->token, "error", "E1025",
                           "An imported name conflicts with a function or global declared in this module.",
                           "Rename the local declaration or choose a different imported name.");
                okay = false;
                continue;
            }

            const char *source_name = name->source_name ?
                                      name->source_name : name->name;
            Function *function = module_find_function(target, source_name);
            VarDecl *variable = module_find_global(target, source_name);
            if (function && variable) {
                diagnostic(compiler, name->token, "error", "E1025",
                           "The imported name is ambiguous because the target module defines both a function and a global with that name.",
                           "Rename one of the declarations in the target module.");
                okay = false;
            } else if (function) {
                if (strcmp(function->name, "main") == 0) {
                    diagnostic(compiler, name->token, "error", "E1026",
                               "The program entry point 'main' cannot be imported.",
                               "Keep main() in the root source file.");
                    okay = false;
                } else {
                    name->function = function;
                }
            } else if (variable) {
                name->variable = variable;
            } else {
                diagnostic(compiler, name->token, "error", "E1024",
                           "The imported name was not found in the target module.",
                           "Check the spelling and make sure the target file declares this function or global.");
                okay = false;
            }
        }
    }
    return okay;
}

static bool load_module(Compiler *compiler, Module *module)
{
    compiler->module_load_depth++;
    module->loading = true;
    set_module_context(compiler, module);
    unsigned errors_before = compiler->error_count;
    module->program = parse_program(compiler);
    module->program->module = module;

    for (size_t i = 0; i < module->program->function_count; i++) {
        Function *function = module->program->functions[i];
        function->module = module;
        if (!module->is_root && strcmp(function->name, "main") == 0) {
            diagnostic(compiler, function->token, "error", "E1026",
                       "An imported module cannot define main().",
                       "Define main() only in the root program file.");
        }
        {
            /* Namespace every function, including root functions, so no source
               identifier can collide with a generated name from another module. */
            if (function->is_extern) continue;
            int needed = snprintf(NULL, 0, "yl_fn_m%zu_%s",
                                  module->id, function->name);
            if (needed < 0) {
                fputs("ylang: failed to create a module function name\n", stderr);
                module->loading = false;
                compiler->module_load_depth--;
                return false;
            }
            function->c_name = arena_alloc(&compiler->arena,
                                           (size_t)needed + 1U);
            (void)snprintf(function->c_name, (size_t)needed + 1U,
                           "yl_fn_m%zu_%s", module->id, function->name);
        }
    }
    for (size_t i = 0; i < module->program->global_count; i++)
        module->program->globals[i]->module = module;

    if (compiler->error_count != errors_before) {
        module->loading = false;
        compiler->module_load_depth--;
        return false;
    }

    bool okay = true;
    for (size_t i = 0; i < module->program->import_count; i++) {
        ImportDecl *import = module->program->imports[i];
        set_module_context(compiler, module);
        errno = 0;
        char *canonical = resolve_import_path(compiler, module, import->path);
        if (!canonical) {
            char suggestion[256];
            (void)snprintf(suggestion, sizeof(suggestion),
                           "Check that '%s' exists relative to '%s'.",
                           import->path, module->path);
            diagnostic(compiler, import->token, "error", "E1022",
                       "Cannot resolve the imported module file.", suggestion);
            okay = false;
            continue;
        }

        Module *target = find_module(compiler, canonical);
        if (target && target->loading) {
            diagnostic(compiler, import->token, "error", "E1023",
                       "Circular module imports are not supported.",
                       "Break the import cycle so module dependencies form a directed acyclic graph.");
            okay = false;
            continue;
        }
        if (!target) {
            if (compiler->module_load_depth >= YLANG_MAX_MODULE_DEPTH) {
                diagnostic(compiler, import->token, "error", "E1027",
                           "Maximum module import depth exceeded.",
                           "Keep import chains at or below 256 modules; split the dependency graph into shallower modules.");
                okay = false;
                continue;
            }
            if (compiler->module_count >= YLANG_MAX_MODULE_COUNT) {
                diagnostic(compiler, import->token, "error", "E1028",
                           "Maximum module count exceeded.",
                           "A YLang program may load at most 1024 source modules.");
                okay = false;
                continue;
            }
            size_t source_length = 0;
            char *source = read_module_source(compiler, canonical, &source_length);
            if (!source) {
                if (errno == EFBIG) {
                    diagnostic(compiler, import->token, "error", "E1029",
                               "Total imported source exceeds the 64 MiB limit.",
                               "Split the project into smaller source modules.");
                    okay = false;
                    continue;
                }
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                               "Could not read '%s': %s", canonical,
                               strerror(errno));
                diagnostic(compiler, import->token, "error", "E1022",
                           "Cannot read the imported module source.", suggestion);
                okay = false;
                continue;
            }
            target = new_module(compiler, canonical, canonical, source,
                                source_length, false);
            if (!load_module(compiler, target)) okay = false;
            set_module_context(compiler, module);
        }
        import->target = target;
        if (!target->loaded) okay = false;
    }

    if (okay && !bind_imports(compiler, module)) okay = false;
    module->loading = false;
    module->loaded = okay;
    set_module_context(compiler, module);
    compiler->module_load_depth--;
    return okay;
}

static void append_program_items(Compiler *compiler, Program *merged,
                                 Program *part)
{
    for (size_t i = 0; i < part->global_count; i++) {
        VarDecl *item = part->globals[i];
        merged->globals = arena_vector_append(&compiler->arena, merged->globals,
            merged->global_count, sizeof(*merged->globals), &item);
        merged->global_count++;
    }
    for (size_t i = 0; i < part->function_count; i++) {
        Function *item = part->functions[i];
        merged->functions = arena_vector_append(&compiler->arena, merged->functions,
            merged->function_count, sizeof(*merged->functions), &item);
        merged->function_count++;
    }
    for (size_t i = 0; i < part->import_count; i++) {
        ImportDecl *item = part->imports[i];
        merged->imports = arena_vector_append(&compiler->arena, merged->imports,
            merged->import_count, sizeof(*merged->imports), &item);
        merged->import_count++;
    }
}

bool load_program_modules(Compiler *compiler, const char *input_path)
{
    if (compiler->source_length > YLANG_MAX_PROJECT_SOURCE_BYTES) {
        Token root_token = {0};
        root_token.start = compiler->source;
        root_token.line = 1U;
        root_token.column = 1U;
        diagnostic(compiler, root_token, "error", "E1029",
                   "Total imported source exceeds the 64 MiB limit.",
                   "Split the project into smaller source modules.");
        return false;
    }
    char *canonical = canonical_path(compiler, input_path);
    if (!canonical) canonical = arena_strndup(&compiler->arena, input_path,
                                               strlen(input_path));
    Module *root = new_module(compiler, input_path, canonical, compiler->source,
                              compiler->source_length, true);
    bool okay = load_module(compiler, root);
    set_module_context(compiler, root);
    if (!okay || compiler->had_error) {
        compiler->program = root->program;
        return false;
    }

    Program *merged = arena_alloc(&compiler->arena, sizeof(*merged));
    merged->module = root;
    for (size_t i = 0; i < compiler->module_count; i++)
        append_program_items(compiler, merged, compiler->modules[i]->program);
    compiler->program = merged;
    return true;
}
