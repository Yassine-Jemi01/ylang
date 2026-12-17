#ifndef YLANG_INTERNAL_H
#define YLANG_INTERNAL_H

#include "ylang/compiler.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#define YLANG_MAX_PROJECT_SOURCE_BYTES (64U * 1024U * 1024U)

typedef struct ArenaBlock {
    struct ArenaBlock *next;
    size_t used;
    size_t capacity;
    max_align_t aligner;
    unsigned char data[];
} ArenaBlock;

typedef struct {
    ArenaBlock *head;
} Arena;

struct Compiler {
    Arena arena;
    char *filename;
    char *source;
    size_t source_length;
    bool had_error;
    unsigned error_count;
    unsigned warning_count;
    Program *program;
    VarDecl **all_vars;
    size_t all_var_count;
    size_t next_var_id;
    Module **modules;
    size_t module_count;
    size_t module_load_depth;
    size_t module_total_source_bytes;
    Module *root_module;
    EnumDecl **enums;
    size_t enum_count;
    StructDecl **structs;
    size_t struct_count;
    CompositeType **composites;
    size_t composite_count;
    Module *current_module;
    bool uses_gui;
    bool uses_http;
    bool uses_voice;
    bool uses_json;
    bool uses_binary;
    bool uses_dynamic_array;
    bool uses_tui;
    bool quiet_diagnostics;
};

typedef struct {
    char *data;
    size_t length;
    size_t capacity;
} StringBuilder;

void *arena_alloc(Arena *arena, size_t size);
char *arena_strndup(Arena *arena, const char *text, size_t length);
void arena_destroy(Arena *arena);
/* Append to an arena-backed vector; items must originate from this helper. */
void *arena_vector_append(Arena *arena, void *items, size_t count,
                          size_t item_size, const void *item);

void sb_init(StringBuilder *sb);
void sb_append_n(StringBuilder *sb, const char *text, size_t length);
void sb_append(StringBuilder *sb, const char *text);
void sb_appendf(StringBuilder *sb, const char *format, ...);
void sb_destroy(StringBuilder *sb);

bool decode_escape_sequence(const char *text, size_t available,
                            unsigned char *value, size_t *consumed);
bool decode_unicode_escape_sequence(const char *text, size_t available,
                                    unsigned char output[4], size_t *output_length,
                                    size_t *consumed);
bool decode_quoted_literal(Token token, unsigned char **bytes, size_t *length);

void diagnostic(Compiler *c, Token token, const char *level,
                const char *code, const char *message, const char *suggestion);
char *token_copy(Compiler *c, Token token);
const char *type_name(YType type);
void ylang_compiler_init_types(Compiler *compiler);
int ylang_type_register_composite(Compiler *compiler, CompositeType *composite);
CompositeType *ylang_type_composite(Compiler *compiler, YType type);
YType ylang_type_make_tuple(Compiler *compiler, YType *elements, size_t count);
YType ylang_type_make_dynamic_array(Compiler *compiler, YType element);
YType ylang_type_make_raw_pointer(Compiler *compiler, YType pointee, bool is_mutable);
YType ylang_type_make_reference(Compiler *compiler, YType referent, bool is_mutable);
YType ylang_type_reference_element(Compiler *compiler, YType type);
bool ylang_type_reference_is_mutable(Compiler *compiler, YType type);
bool ylang_type_is_raw_pointer(Compiler *compiler, YType type);
bool ylang_type_pointer_is_mutable(Compiler *compiler, YType type);
YType ylang_type_pointer_element(Compiler *compiler, YType type);
bool ylang_type_pointer_compatible(Compiler *compiler, YType target, YType source);
bool ylang_type_is_valid_raw_pointer_target(Compiler *compiler, YType type);
const char *ylang_type_name(Compiler *compiler, YType type);
bool ylang_type_is_struct(Compiler *compiler, YType type);
StructDecl *ylang_type_struct(Compiler *compiler, YType type);
bool ylang_type_is_composite(Compiler *compiler, YType type);
const char *ylang_c_base_type(Compiler *compiler, YType type);
bool ylang_type_is_option(Compiler *c, YType type);
bool ylang_type_is_result(Compiler *c, YType type);
bool ylang_type_is_dynamic_array(Compiler *c, YType type);
bool ylang_type_is_slice(Compiler *c, YType type);
bool ylang_type_is_reference(Compiler *c, YType type);
bool ylang_type_is_tuple(Compiler *c, YType type);
bool ylang_type_contains_owned_storage(Compiler *c, YType type);
bool ylang_type_contains_reference(Compiler *c, YType type);

Program *parse_program(Compiler *c);
bool load_program_modules(Compiler *c, const char *input_path);
bool check_program(Compiler *c);
Function *find_function(Compiler *c, const char *name);
bool generate_c(Compiler *c, const char *path);

#endif
