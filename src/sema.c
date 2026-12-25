#define _POSIX_C_SOURCE 200809L
#include "internal.h"

#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ------------------------- semantic analysis --------------------------- */
struct Scope {
    Scope *parent;
    VarDecl **vars;
    size_t count;
};

typedef struct {
    Compiler *compiler;
    Scope *scope;
    Function *function;
    unsigned loop_depth;
    unsigned break_depth;
    Expr *allowed_assignment;
    bool allow_array_name;
    Module *module;
    unsigned unsafe_depth;
    bool allow_borrow_expression;
} Checker;

static Scope *scope_new(Compiler *c, Scope *parent)
{
    Scope *scope = arena_alloc(&c->arena, sizeof(*scope));
    scope->parent = parent;
    return scope;
}

static VarDecl *scope_lookup(Scope *scope, const char *name)
{
    for (Scope *at = scope; at; at = at->parent) {
        for (size_t i = 0; i < at->count; i++) {
            if (strcmp(at->vars[i]->name, name) == 0) return at->vars[i];
        }
    }
    return NULL;
}

static void scope_release_borrows(Scope *scope)
{
    if (!scope) return;
    for (size_t i = scope->count; i > 0U; i--) {
        VarDecl *reference = scope->vars[i - 1U];
        VarDecl *owner = reference->borrowed_from;
        if (!owner) continue;
        if (reference->is_mutable_reference) {
            owner->mutably_borrowed = false;
        } else if (owner->shared_borrows > 0U) {
            owner->shared_borrows--;
        }
        reference->borrowed_from = NULL;
    }
}

static bool scope_add(Checker *checker, Scope *scope, VarDecl *var)
{
    for (size_t i = 0; i < scope->count; i++) {
        if (strcmp(scope->vars[i]->name, var->name) == 0) {
            diagnostic(checker->compiler, var->token, "error", "E2004",
                       "This name is already declared in the current scope.",
                       "Choose a different name or remove the duplicate declaration.");
            return false;
        }
    }
    scope->vars = arena_vector_append(&checker->compiler->arena,
                                      scope->vars, scope->count,
                                      sizeof(*scope->vars), &var);
    scope->count++;
    return true;
}

Function *find_function(Compiler *c, const char *name)
{
    for (size_t i = 0; i < c->program->function_count; i++) {
        Function *function = c->program->functions[i];
        if (strcmp(function->name, name) == 0) return function;
    }
    return NULL;
}

static unsigned edit_distance(const char *a, const char *b)
{
    size_t na = strlen(a), nb = strlen(b);
    if (na > 128 || nb > 128) return 1000;
    unsigned previous[129], current[129];
    for (size_t j = 0; j <= nb; j++) previous[j] = (unsigned)j;
    for (size_t i = 1; i <= na; i++) {
        current[0] = (unsigned)i;
        for (size_t j = 1; j <= nb; j++) {
            unsigned deletion = previous[j] + 1;
            unsigned insertion = current[j - 1] + 1;
            unsigned substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0U : 1U);
            unsigned best = deletion < insertion ? deletion : insertion;
            current[j] = best < substitution ? best : substitution;
        }
        memcpy(previous, current, (nb + 1) * sizeof(*previous));
    }
    return previous[nb];
}

static const char *nearest_variable(Checker *checker, const char *name)
{
    const char *best_name = NULL;
    unsigned best = 4;
    for (Scope *scope = checker->scope; scope; scope = scope->parent) {
        for (size_t i = 0; i < scope->count; i++) {
            const char *candidate = scope->vars[i]->name;
            unsigned distance = edit_distance(name, candidate);
            if (distance < best) {
                best = distance;
                best_name = candidate;
            }
        }
    }
    return best_name;
}

static EnumDecl *enum_for_type(Compiler *compiler, YType type)
{
    if (type < TYPE_ENUM_BASE || type >= TYPE_STRUCT_BASE) return NULL;
    for (size_t i = 0; i < compiler->enum_count; i++) {
        if (compiler->enums[i]->type == type) return compiler->enums[i];
    }
    return NULL;
}

static StructDecl *struct_for_type(Compiler *compiler, YType type)
{
    return ylang_type_struct(compiler, type);
}

static const char *semantic_type_name(Compiler *compiler, YType type)
{
    return ylang_type_name(compiler, type);
}

static bool sema_equality_supported(Compiler *compiler, YType type, unsigned depth)
{
    if (depth > 64U) return false;
    if (type == TYPE_ERROR || type == TYPE_VOID) return false;
    if (type == TYPE_STRUCT_BASE || ylang_type_is_struct(compiler, type)) return false;
    if (ylang_type_is_raw_pointer(compiler, type)) return true;
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (!composite) return true;
    if (composite->kind != COMPOSITE_TUPLE) return false;
    for (size_t i = 0; i < composite->element_count; i++) {
        if (!sema_equality_supported(compiler, composite->elements[i], depth + 1U))
            return false;
    }
    return true;
}

static StructField *sema_struct_field(StructDecl *structure, const char *name)
{
    if (!structure) return NULL;
    for (size_t i = 0; i < structure->field_count; i++) {
        if (strcmp(structure->fields[i]->name, name) == 0) return structure->fields[i];
    }
    return NULL;
}

/* Find the named struct variable that owns a possibly chained field target. */
static VarDecl *sema_member_root_variable(Expr *expr)
{
    while (expr && expr->kind == EXPR_MEMBER) {
        expr = expr->as.member.target;
    }
    if (!expr || expr->kind != EXPR_NAME) return NULL;
    return expr->as.name.variable;
}

static VarDecl *sema_place_root_variable(Expr *expr)
{
    if (!expr) return NULL;
    if (expr->kind == EXPR_NAME) return expr->as.name.variable;
    if (expr->kind == EXPR_MEMBER) return sema_member_root_variable(expr);
    if (expr->kind == EXPR_INDEX) return expr->as.index.variable;
    return NULL;
}

static Function *module_local_function(Module *module, const char *name)
{
    if (!module || !module->program) return NULL;
    for (size_t i = 0; i < module->program->function_count; i++) {
        Function *function = module->program->functions[i];
        if (strcmp(function->name, name) == 0) return function;
    }
    return NULL;
}

static ImportName *module_imported_name(Module *module, const char *name)
{
    if (!module || !module->program) return NULL;
    for (size_t i = 0; i < module->program->import_count; i++) {
        ImportDecl *import = module->program->imports[i];
        for (size_t j = 0; j < import->name_count; j++) {
            ImportName *symbol = import->names[j];
            if (strcmp(symbol->name, name) == 0) return symbol;
        }
    }
    return NULL;
}

static Function *resolve_function(Checker *checker, const char *name)
{
    if (!checker->module) return find_function(checker->compiler, name);
    Function *local = module_local_function(checker->module, name);
    if (local) return local;
    ImportName *symbol = module_imported_name(checker->module, name);
    if (symbol) return symbol->function;
    const char *dot = strchr(name, '.');
    if (!dot || dot == name || dot[1] == '\0' || strchr(dot + 1, '.') != NULL)
        return NULL;
    size_t alias_length = (size_t)(dot - name);
    for (size_t i = 0; i < checker->module->program->import_count; i++) {
        ImportDecl *import = checker->module->program->imports[i];
        if (!import->is_module_import || !import->module_alias ||
            strlen(import->module_alias) != alias_length ||
            strncmp(import->module_alias, name, alias_length) != 0) continue;
        return module_local_function(import->target, dot + 1);
    }
    return NULL;
}

static const char *nearest_function(Checker *checker, const char *name)
{
    const char *best_name = NULL;
    unsigned best = 4;
    Module *module = checker->module;
    if (!module || !module->program) return NULL;
    for (size_t i = 0; i < module->program->function_count; i++) {
        const char *candidate = module->program->functions[i]->name;
        unsigned distance = edit_distance(name, candidate);
        if (distance < best) { best = distance; best_name = candidate; }
    }
    for (size_t i = 0; i < module->program->import_count; i++) {
        ImportDecl *import = module->program->imports[i];
        for (size_t j = 0; j < import->name_count; j++) {
            ImportName *symbol = import->names[j];
            if (!symbol->function) continue;
            unsigned distance = edit_distance(name, symbol->name);
            if (distance < best) { best = distance; best_name = symbol->name; }
        }
    }
    return best_name;
}

static bool same_numeric_type(YType a, YType b)
{
    return (a == TYPE_INT && b == TYPE_INT) ||
           (a == TYPE_FLOAT && b == TYPE_FLOAT) ||
           (a == TYPE_BYTE && b == TYPE_BYTE) ||
           (a == TYPE_I8 && b == TYPE_I8) ||
           (a == TYPE_I16 && b == TYPE_I16) ||
           (a == TYPE_I32 && b == TYPE_I32) ||
           (a == TYPE_I64 && b == TYPE_I64) ||
           (a == TYPE_U8 && b == TYPE_U8) ||
           (a == TYPE_U16 && b == TYPE_U16) ||
           (a == TYPE_U32 && b == TYPE_U32) ||
           (a == TYPE_U64 && b == TYPE_U64);
}

static bool is_fixed_integer_type(YType type)
{
    return type == TYPE_BYTE || type == TYPE_I8 || type == TYPE_I16 ||
           type == TYPE_I32 || type == TYPE_I64 || type == TYPE_U8 ||
           type == TYPE_U16 || type == TYPE_U32 || type == TYPE_U64;
}

static bool switch_integer_type(YType type)
{
    return type == TYPE_INT || type == TYPE_BYTE || type == TYPE_I8 ||
           type == TYPE_I16 || type == TYPE_I32 || type == TYPE_I64 ||
           type == TYPE_U8 || type == TYPE_U16 || type == TYPE_U32;
}

static bool switch_value_fits_type(int64_t value, YType type)
{
    switch (type) {
        case TYPE_BYTE:
        case TYPE_U8: return value >= 0 && value <= 255;
        case TYPE_I8: return value >= INT8_MIN && value <= INT8_MAX;
        case TYPE_U16: return value >= 0 && value <= UINT16_MAX;
        case TYPE_I16: return value >= INT16_MIN && value <= INT16_MAX;
        case TYPE_U32: return value >= 0 && (uint64_t)value <= UINT32_MAX;
        case TYPE_I32: return value >= INT32_MIN && value <= INT32_MAX;
        case TYPE_INT:
        case TYPE_I64: return true;
        default: return false;
    }
}

static bool is_unsigned_fixed_integer_type(YType type)
{
    return type == TYPE_BYTE || type == TYPE_U8 || type == TYPE_U16 ||
           type == TYPE_U32 || type == TYPE_U64;
}

static bool ffi_abi_type(YType type)
{
    return type == TYPE_INT || type == TYPE_FLOAT || type == TYPE_BOOL ||
           type == TYPE_CHAR || type == TYPE_BYTE || type == TYPE_STRING ||
           type == TYPE_VOID;
}

static bool fit_fixed_integer_literal(Compiler *c, Expr *expr, YType target);

static bool is_raw_pointer_type(Compiler *compiler, YType type)
{
    return ylang_type_is_raw_pointer(compiler, type);
}

static bool is_pointer_compatible(Compiler *compiler, YType target, YType source)
{
    return ylang_type_pointer_compatible(compiler, target, source);
}

static bool is_reference_compatible(Compiler *compiler, YType target,
                                    YType source)
{
    YType target_element = ylang_type_reference_element(compiler, target);
    YType source_element = ylang_type_reference_element(compiler, source);
    return target_element != TYPE_ERROR && target_element == source_element &&
           !ylang_type_reference_is_mutable(compiler, target) &&
           ylang_type_reference_is_mutable(compiler, source);
}

static bool is_string_type(YType type)
{
    return type == TYPE_STRING || type == TYPE_BORROWED_STRING ||
           type == TYPE_OWNED_STRING;
}

static bool is_movable_string_type(YType type)
{
    return type == TYPE_STRING || type == TYPE_OWNED_STRING;
}

static bool is_owned_temporary_expression(Expr *expr)
{
    return expr && expr->type == TYPE_OWNED_STRING &&
           expr->kind != EXPR_NAME && !expr->is_borrowed_value;
}

static void diagnose_lost_owned_temporary(Compiler *compiler, Expr *expr)
{
    diagnostic(compiler, expr->token, "error", "E2119",
               "This owned_string temporary would lose its owner.",
               "Store it in an owned_string variable, pass it to an owned_string parameter, return it, or use it directly in print.");
}

static bool expr_contains_call_or_assignment(Expr *expr)
{
    if (!expr) return false;
    switch (expr->kind) {
        case EXPR_CALL: case EXPR_ASSIGN: return true;
        case EXPR_UNARY:
            return expr_contains_call_or_assignment(expr->as.unary.right);
        case EXPR_BINARY:
            return expr_contains_call_or_assignment(expr->as.binary.left) ||
                   expr_contains_call_or_assignment(expr->as.binary.right);
        case EXPR_FSTRING:
            for (size_t i = 0; i < expr->as.fstring.count; i++) {
                if (expr_contains_call_or_assignment(expr->as.fstring.parts[i].expression)) return true;
            }
            return false;
        default: return false;
    }
}

static bool constant_integer_value(Expr *expr, int64_t *value);
static YType check_expr(Checker *checker, Expr *expr);
static void check_stmt(Checker *checker, Stmt *stmt);

typedef struct {
    const char *name;
    size_t arity;
} MathBuiltin;

static const MathBuiltin math_builtins[] = {
    {"math.sqrt", 1}, {"math.sin", 1}, {"math.cos", 1}, {"math.tan", 1},
    {"math.asin", 1}, {"math.acos", 1}, {"math.atan", 1}, {"math.exp", 1},
    {"math.log", 1}, {"math.log10", 1}, {"math.floor", 1}, {"math.ceil", 1},
    {"math.round", 1}, {"math.abs", 1}, {"math.sinh", 1}, {"math.cosh", 1},
    {"math.tanh", 1}, {"math.pow", 2}, {"math.atan2", 2}, {"math.min", 2},
    {"math.max", 2}, {"math.hypot", 2}, {"math.clamp", 3}
};

static const MathBuiltin *find_math_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(math_builtins) / sizeof(math_builtins[0]); i++) {
        if (strcmp(name, math_builtins[i].name) == 0) return &math_builtins[i];
    }
    return NULL;
}

typedef struct {
    const char *name;
    size_t arity;
    YType result;
    YType argument;
} RandomBuiltin;

static const RandomBuiltin random_builtins[] = {
    {"random.integer", 2, TYPE_INT, TYPE_INT},
    {"random.float", 0, TYPE_FLOAT, TYPE_ERROR},
    {"random.bool", 0, TYPE_BOOL, TYPE_ERROR},
    {"random.seed", 1, TYPE_VOID, TYPE_INT}
};

static const RandomBuiltin *find_random_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(random_builtins) / sizeof(random_builtins[0]); i++) {
        if (strcmp(name, random_builtins[i].name) == 0) return &random_builtins[i];
    }
    return NULL;
}

typedef struct {
    const char *name;
    size_t arity;
    YType result;
    YType args[3];
} BinaryBuiltin;

static const BinaryBuiltin binary_builtins[] = {
    {"io.binary_size", 1, TYPE_INT, {TYPE_STRING}},
    {"io.read_u8", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.write_u8", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.read_binary_hex", 3, TYPE_OWNED_STRING, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_binary_hex", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_STRING}},
    {"io.read_u16_le", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.read_u16_be", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.read_u32_le", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.read_u32_be", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.read_u64_le", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.read_u64_be", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}},
    {"io.write_u16_le", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_u16_be", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_u32_le", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_u32_be", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_u64_le", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.write_u64_be", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.stream_open_read", 1, TYPE_INT, {TYPE_STRING}},
    {"io.stream_open_write", 1, TYPE_INT, {TYPE_STRING}},
    {"io.stream_close", 1, TYPE_BOOL, {TYPE_INT}},
    {"io.buffer_slice", 3, TYPE_INT, {TYPE_INT, TYPE_INT, TYPE_INT}},
    {"io.buffer_new", 1, TYPE_INT, {TYPE_INT}},
    {"io.buffer_length", 1, TYPE_INT, {TYPE_INT}},
    {"io.buffer_capacity", 1, TYPE_INT, {TYPE_INT}},
    {"io.buffer_get", 2, TYPE_INT, {TYPE_INT, TYPE_INT}},
    {"io.buffer_set", 3, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT}},
    {"io.buffer_push", 2, TYPE_BOOL, {TYPE_INT, TYPE_INT}},
    {"io.buffer_resize", 2, TYPE_BOOL, {TYPE_INT, TYPE_INT}},
    {"io.buffer_clear", 1, TYPE_BOOL, {TYPE_INT}},
    {"io.buffer_free", 1, TYPE_BOOL, {TYPE_INT}},
    {"io.buffer_load", 3, TYPE_INT, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.buffer_save", 3, TYPE_INT, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"io.buffer_append_file", 2, TYPE_INT, {TYPE_STRING, TYPE_INT}}
};

static const BinaryBuiltin *find_binary_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(binary_builtins) / sizeof(binary_builtins[0]); i++)
        if (strcmp(name, binary_builtins[i].name) == 0) return &binary_builtins[i];
    return NULL;
}

typedef struct {
    const char *name;
    size_t arity;
    YType result;
} StringBuiltin;


typedef struct { const char *name; size_t arity; YType result; YType args[3]; } JsonBuiltin;
static const JsonBuiltin json_builtins[] = {
    {"json.parse",1,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.stringify",1,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.pretty",1,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.object",0,TYPE_OWNED_STRING,{TYPE_VOID,TYPE_VOID,TYPE_VOID}},
    {"json.array",0,TYPE_OWNED_STRING,{TYPE_VOID,TYPE_VOID,TYPE_VOID}},
    {"json.set",3,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_STRING,TYPE_STRING}},
    {"json.remove",2,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.push",2,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.valid",1,TYPE_BOOL,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.get",2,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.get_string",2,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.get_int",2,TYPE_INT,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.get_float",2,TYPE_FLOAT,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.get_bool",2,TYPE_BOOL,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.has",2,TYPE_BOOL,{TYPE_STRING,TYPE_STRING,TYPE_VOID}},
    {"json.array_length",1,TYPE_INT,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.at",2,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_INT,TYPE_VOID}},
    {"json.escape",1,TYPE_OWNED_STRING,{TYPE_STRING,TYPE_VOID,TYPE_VOID}},
    {"json.last_error",0,TYPE_STRING,{TYPE_VOID,TYPE_VOID,TYPE_VOID}}
};
static const JsonBuiltin *find_json_builtin(const char *name) {
    for(size_t i=0;i<sizeof(json_builtins)/sizeof(json_builtins[0]);i++)
        if(strcmp(name,json_builtins[i].name)==0) return &json_builtins[i];
    return NULL;
}

static const StringBuiltin string_builtins[] = {
    {"string.length", 1, TYPE_INT},
    {"string.line_count", 1, TYPE_INT},
    {"string.line_at", 2, TYPE_OWNED_STRING},
    {"string.own", 1, TYPE_OWNED_STRING},
    {"owned_string.concat", 2, TYPE_OWNED_STRING},
    {"owned_string.replace", 3, TYPE_OWNED_STRING},
    {"owned_string.upper", 1, TYPE_OWNED_STRING},
    {"owned_string.lower", 1, TYPE_OWNED_STRING},
    {"io.read_line_owned", 0, TYPE_OWNED_STRING},
    {"io.read_file_owned", 1, TYPE_OWNED_STRING},
    {"io.try_read_file", 1, TYPE_OWNED_STRING},
    {"io.write_file_atomic", 2, TYPE_BOOL},
    {"io.last_error", 0, TYPE_STRING},
    {"string.contains", 2, TYPE_BOOL},
    {"string.starts_with", 2, TYPE_BOOL},
    {"string.ends_with", 2, TYPE_BOOL},
    {"string.concat", 2, TYPE_STRING},
    {"string.replace", 3, TYPE_STRING},
    {"string.upper", 1, TYPE_STRING},
    {"string.lower", 1, TYPE_STRING},
    {"string.parse_int", 1, TYPE_INT},
    {"string.is_int", 1, TYPE_BOOL},
    {"terminal.read_line", 1, TYPE_OWNED_STRING},
    {"terminal.read_int", 1, TYPE_INT},
    {"terminal.read_float", 1, TYPE_FLOAT},
    {"terminal.read_bool", 1, TYPE_BOOL},
    {"terminal.write", 1, TYPE_BOOL},
    {"terminal.write_line", 1, TYPE_BOOL},
    {"terminal.clear", 0, TYPE_BOOL},
    {"terminal.is_interactive", 0, TYPE_BOOL},
    {"io.read_line", 0, TYPE_STRING},
    {"io.read_file", 1, TYPE_STRING},
    {"io.write_file", 2, TYPE_BOOL},
    {"io.file_exists", 1, TYPE_BOOL},
    {"fs.list_dir", 1, TYPE_OWNED_STRING},
    {"fs.create_dir", 1, TYPE_BOOL},
    {"fs.move_path", 2, TYPE_BOOL},
    {"fs.rename", 2, TYPE_BOOL},
    {"fs.remove", 1, TYPE_BOOL},
    {"fs.is_file", 1, TYPE_BOOL},
    {"fs.is_dir", 1, TYPE_BOOL},
    {"process.run", 1, TYPE_INT},
    {"process.shell", 1, TYPE_INT},
    {"process.output", 1, TYPE_OWNED_STRING},
    {"path.exists", 1, TYPE_BOOL},
    {"path.basename", 1, TYPE_STRING},
    {"path.extension", 1, TYPE_STRING},
    {"image.open", 1, TYPE_BOOL},
    {"env.get", 1, TYPE_STRING},
    {"http.get", 1, TYPE_OWNED_STRING},
    {"http.get_with_headers", 2, TYPE_OWNED_STRING},
    {"http.post", 2, TYPE_OWNED_STRING},
    {"http.post_with_headers", 3, TYPE_OWNED_STRING},
    {"http.request", 4, TYPE_OWNED_STRING},
    {"http.request_async", 4, TYPE_HTTP_TASK},
    {"http.status", 0, TYPE_INT},
    {"http.response_headers", 0, TYPE_STRING},
    {"http.last_error", 0, TYPE_STRING}
};

static const StringBuiltin *find_string_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(string_builtins) / sizeof(string_builtins[0]); i++) {
        if (strcmp(name, string_builtins[i].name) == 0) return &string_builtins[i];
    }
    return NULL;
}

typedef struct {
    const char *name;
    size_t arity;
    YType result;
    YType args[7];
} GuiBuiltin;

typedef GuiBuiltin VoiceBuiltin;
static const VoiceBuiltin voice_builtins[] = {
    {"voice.init", 0, TYPE_BOOL, {TYPE_VOID}},
    {"voice.play", 1, TYPE_BOOL, {TYPE_STRING}},
    {"voice.play_stream", 1, TYPE_BOOL, {TYPE_HTTP_STREAM}},
    {"voice.pause", 0, TYPE_VOID, {TYPE_VOID}},
    {"voice.resume", 0, TYPE_VOID, {TYPE_VOID}},
    {"voice.stop", 0, TYPE_VOID, {TYPE_VOID}},
    {"voice.is_playing", 0, TYPE_BOOL, {TYPE_VOID}},
    {"voice.is_paused", 0, TYPE_BOOL, {TYPE_VOID}},
    {"voice.is_finished", 0, TYPE_BOOL, {TYPE_VOID}},
    {"voice.set_volume", 1, TYPE_BOOL, {TYPE_INT}},
    {"voice.last_error", 0, TYPE_STRING, {TYPE_VOID}},
    {"voice.shutdown", 0, TYPE_VOID, {TYPE_VOID}}
};

static const VoiceBuiltin *find_voice_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(voice_builtins) / sizeof(voice_builtins[0]); i++)
        if (strcmp(name, voice_builtins[i].name) == 0) return &voice_builtins[i];
    return NULL;
}

typedef GuiBuiltin TuiBuiltin;
static const TuiBuiltin tui_builtins[] = {
    {"tui.init", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.shutdown", 0, TYPE_VOID, {TYPE_VOID}},
    {"tui.read_key", 0, TYPE_INT, {TYPE_VOID}},
    {"tui.poll_key", 0, TYPE_INT, {TYPE_VOID}},
    {"tui.width", 0, TYPE_INT, {TYPE_VOID}},
    {"tui.height", 0, TYPE_INT, {TYPE_VOID}},
    {"tui.clear", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.write", 1, TYPE_BOOL, {TYPE_STRING}},
    {"tui.set_cursor", 2, TYPE_BOOL, {TYPE_INT, TYPE_INT}},
    {"tui.hide_cursor", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.show_cursor", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.sleep_ms", 1, TYPE_BOOL, {TYPE_INT}},
    {"tui.last_error", 0, TYPE_STRING, {TYPE_VOID}},
    {"tui.set_fg", 1, TYPE_BOOL, {TYPE_INT}},
    {"tui.set_bg", 1, TYPE_BOOL, {TYPE_INT}},
    {"tui.reset_style", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.clear_line", 0, TYPE_BOOL, {TYPE_VOID}},
    {"tui.scroll", 1, TYPE_BOOL, {TYPE_INT}},
    {"tui.bell", 0, TYPE_BOOL, {TYPE_VOID}}
};

static const TuiBuiltin *find_tui_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(tui_builtins) / sizeof(tui_builtins[0]); i++)
        if (strcmp(name, tui_builtins[i].name) == 0) return &tui_builtins[i];
    return NULL;
}

static const GuiBuiltin gui_builtins[] = {
    {"gui.init", 0, TYPE_BOOL, {TYPE_VOID}},
    {"gui.create_window", 3, TYPE_BOOL, {TYPE_STRING, TYPE_INT, TYPE_INT}},
    {"gui.poll", 0, TYPE_BOOL, {TYPE_VOID}},
    {"gui.key_down", 1, TYPE_BOOL, {TYPE_STRING}},
    {"gui.mouse_x", 0, TYPE_INT, {TYPE_VOID}},
    {"gui.mouse_y", 0, TYPE_INT, {TYPE_VOID}},
    {"gui.mouse_button_down", 1, TYPE_BOOL, {TYPE_INT}},
    {"gui.ticks_ms", 0, TYPE_INT, {TYPE_VOID}},
    {"gui.clear", 3, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.draw_rect", 7, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.draw_line", 7, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.draw_outline_rect", 7, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.draw_point", 5, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.draw_circle", 6, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.fill_circle", 6, TYPE_BOOL, {TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT}},
    {"gui.present", 0, TYPE_BOOL, {TYPE_VOID}},
    {"gui.last_error", 0, TYPE_STRING, {TYPE_VOID}},
    {"gui.close", 0, TYPE_VOID, {TYPE_VOID}},
    {"gui.shutdown", 0, TYPE_VOID, {TYPE_VOID}}
};

static const GuiBuiltin *find_gui_builtin(const char *name)
{
    for (size_t i = 0; i < sizeof(gui_builtins) / sizeof(gui_builtins[0]); i++) {
        if (strcmp(name, gui_builtins[i].name) == 0) return &gui_builtins[i];
    }
    return NULL;
}

static YType check_expr(Checker *checker, Expr *expr)
{
    if (!expr) return TYPE_VOID;
    Compiler *c = checker->compiler;
    switch (expr->kind) {
        case EXPR_ERROR: expr->type = TYPE_ERROR; return expr->type;
        case EXPR_ENUM_VALUE:
            expr->type = expr->as.enum_value.enumeration->type;
            return expr->type;
        case EXPR_STRUCT_INIT: {
            StructDecl *structure = expr->as.struct_init.structure;
            if (!structure) {
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (expr->as.struct_init.count != structure->field_count) {
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                    "Struct %s expects %zu field value(s), but received %zu.",
                    structure->name, structure->field_count, expr->as.struct_init.count);
                diagnostic(c, expr->token, "error", "E2074",
                           "Incorrect number of struct constructor arguments.", suggestion);
            }
            for (size_t i = 0; i < expr->as.struct_init.count; i++) {
                Expr *argument = expr->as.struct_init.args[i];
                YType actual = check_expr(checker, argument);
                if (i < structure->field_count &&
                    ylang_type_contains_owned_storage(c, structure->fields[i]->type)) {
                    if (argument->is_borrowed_value) {
                        diagnostic(c, argument->token, "error", "E2210",
                                   "Cannot initialize an owning struct field from borrowed storage.",
                                   "Clone the value explicitly, or transfer a named owner with move(name).");
                    } else if (argument->kind == EXPR_NAME) {
                        diagnostic(c, argument->token, "error", "E2115",
                                   "Struct field initialization would copy ownership.",
                                   "Use move(name) to transfer the existing owner into the field.");
                    }
                }
                if (i < structure->field_count && actual != TYPE_ERROR &&
                    actual != structure->fields[i]->type) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "Field '%s' expects %s, but received %s.",
                        structure->fields[i]->name, semantic_type_name(c, structure->fields[i]->type),
                        semantic_type_name(c, actual));
                    diagnostic(c, argument->token, "error", "E2075",
                               "Struct field initializer type mismatch.", suggestion);
                }
            }
            expr->type = structure->type;
            return expr->type;
        }
        case EXPR_MEMBER: {
            YType target_type = check_expr(checker, expr->as.member.target);
            CompositeType *composite = ylang_type_composite(c, target_type);
            if (composite && composite->kind == COMPOSITE_TUPLE) {
                if (!expr->as.member.is_tuple_index) {
                    diagnostic(c, expr->token, "error", "E2173",
                               "Tuple elements are accessed by numeric index.",
                               "Use .0, .1, and so on instead of a field name.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.member.tuple_index >= composite->element_count) {
                    char suggestion[160];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "This tuple has %zu element(s), indexed 0 through %zu.",
                        composite->element_count, composite->element_count - 1U);
                    diagnostic(c, expr->token, "error", "E2173",
                               "Tuple element index is out of range.", suggestion);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                expr->type = composite->elements[expr->as.member.tuple_index];
                return expr->type;
            }
            if (composite) {
                diagnostic(c, expr->token, "error", "E2076",
                           "This value type does not support field access with '.'.",
                           "Use tuple indices for tuples, or call the documented library operation for this composite type.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            StructDecl *structure = struct_for_type(c, target_type);
            if (!structure) {
                diagnostic(c, expr->token, "error", "E2076",
                           "Field access requires a struct value.",
                           "Use field access only on a variable or expression whose type is a declared struct.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (expr->as.member.is_tuple_index) {
                diagnostic(c, expr->token, "error", "E2077",
                           "Struct fields are accessed by name, not numeric index.",
                           "Write the field name after '.', such as point.x.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            StructField *field = sema_struct_field(structure, expr->as.member.name);
            if (!field) {
                diagnostic(c, expr->token, "error", "E2077",
                           "This struct has no field with that name.",
                           "Check the field spelling against the struct declaration.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            expr->as.member.field = field;
            expr->type = field->type;
            expr->is_borrowed_value =
                ylang_type_contains_owned_storage(c, field->type);
            return expr->type;
        }
        case EXPR_INT: {
            char *text = token_copy(c, expr->token);
            errno = 0;
            char *end = NULL;
            int base = text[0] == '0' &&
                       (text[1] == 'x' || text[1] == 'X') ? 16 : 10;
            (void)strtoll(text, &end, base);
            if (errno == ERANGE || !end || *end != '\0') {
                errno = 0;
                end = NULL;
                unsigned long long unsigned_value = strtoull(text, &end, base);
                if (errno != ERANGE && end && *end == '\0' &&
                    unsigned_value <= (unsigned long long)UINT64_MAX) {
                    expr->type = TYPE_U64;
                    return expr->type;
                }
                diagnostic(c, expr->token, "error", "E2010",
                           "Integer literal is outside the signed 64-bit range.",
                           "Use a value between -9223372036854775808 and 9223372036854775807.");
                expr->type = TYPE_ERROR;
            } else expr->type = TYPE_INT;
            return expr->type;
        }
        case EXPR_FLOAT: {
            char *text = token_copy(c, expr->token);
            errno = 0;
            char *end = NULL;
            double value = strtod(text, &end);
            if (errno == ERANGE || !end || *end != '\0' || !isfinite(value)) {
                diagnostic(c, expr->token, "error", "E2011",
                           "Floating-point literal is invalid or out of range.",
                           "Use a finite numeric literal such as 3.14.");
                expr->type = TYPE_ERROR;
            } else expr->type = TYPE_FLOAT;
            return expr->type;
        }
        case EXPR_BOOL: expr->type = TYPE_BOOL; return expr->type;
        case EXPR_NULL: expr->type = TYPE_NULL; return expr->type;
        case EXPR_STRING: {
            unsigned char *bytes = NULL;
            size_t length = 0U;
            if (decode_quoted_literal(expr->token, &bytes, &length)) {
                for (size_t i = 0; i < length; i++) {
                    if (bytes[i] == 0U) {
                        diagnostic(c, expr->token, "error", "E2015",
                                   "String literals cannot contain NUL bytes.",
                                   "Use a byte buffer for binary data; keep string values NUL-free.");
                        expr->type = TYPE_ERROR;
                        free(bytes);
                        return expr->type;
                    }
                }
            }
            free(bytes);
            expr->type = TYPE_STRING;
            return expr->type;
        }
        case EXPR_CHAR: {
            unsigned char *bytes = NULL;
            size_t length = 0;
            const bool valid = decode_quoted_literal(expr->token, &bytes, &length) &&
                               length == 1U;
            free(bytes);
            if (!valid) {
                diagnostic(c, expr->token, "error", "E2012",
                           "Character literals must decode to exactly one byte.",
                           "Use a character such as 'A', an escape such as '\\n', or a two-digit hex escape such as '\\x41'.");
                expr->type = TYPE_ERROR;
            } else {
                expr->type = TYPE_CHAR;
            }
            return expr->type;
        }
        case EXPR_FSTRING:
            for (size_t i = 0; i < expr->as.fstring.count; i++) {
                FPart *part = &expr->as.fstring.parts[i];
                if (part->expression) {
                    YType type = check_expr(checker, part->expression);
                    if (type == TYPE_VOID) {
                        diagnostic(c, part->expression->token, "error", "E2013",
                                   "A void expression cannot be inserted into an f-string.",
                                   "Use a value-returning expression inside '{...}'.");
                    }
                    if ((ylang_type_is_composite(c, type) &&
                         !ylang_type_is_raw_pointer(c, type)) ||
                        ylang_type_is_struct(c, type)) {
                        diagnostic(c, part->expression->token, "error", "E2013",
                                   "This aggregate value cannot be inserted into an f-string.",
                                   "Interpolate a scalar, string, or raw pointer value instead.");
                    }
                    if (expr_contains_call_or_assignment(part->expression)) {
                        diagnostic(c, part->expression->token, "error", "E2014",
                                   "Function calls and assignments are not allowed inside f-string interpolations yet.",
                                   "Compute the value in a separate statement, then interpolate the variable.");
                    }
                }
            }
            expr->type = TYPE_STRING;
            return expr->type;
        case EXPR_NAME: {
            VarDecl *var = scope_lookup(checker->scope, expr->as.name.name);
            if (!var) {
                const char *near = nearest_variable(checker, expr->as.name.name);
                if (near) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                                   "Did you mean '%s'? Check the spelling and declaration.", near);
                    diagnostic(c, expr->token, "error", "E2020",
                               "Unknown variable name.", suggestion);
                } else {
                    diagnostic(c, expr->token, "error", "E2020",
                               "Unknown variable name.",
                               "Declare the variable with 'let type name' before using it.");
                }
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            expr->as.name.name = var->name;
            expr->as.name.variable = var;
            if (var->mutably_borrowed) {
                diagnostic(c, expr->token, "error", "E2192",
                           "Cannot access an owner while it is mutably borrowed.",
                           "Use the active &mut reference, or end its lexical scope before accessing the owner again.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (ylang_type_reference_element(c, var->type) != TYPE_ERROR &&
                ylang_type_reference_is_mutable(c, var->type) &&
                var->shared_borrows > 0U) {
                diagnostic(c, expr->token, "error", "E2212",
                           "Cannot use a mutable reference while it is reborrowed as shared.",
                           "Use the shared reborrow inside its scope, then use the original mutable reference after that scope ends.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (var->moved) {
                diagnostic(c, expr->token, "error", "E2110",
                           "This value was already moved and cannot be used again.",
                           "Use the new owner, or assign a fresh value before reading this variable.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (var->is_array && !checker->allow_array_name) {
                diagnostic(c, expr->token, "error", "E2029",
                           "An array must be indexed before it can be used as a value.",
                           "Use an element such as values[0], or add array support to the function you want to call.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (!var->initialized) {
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                               "Assign a value to '%s' before reading it.", var->name);
                diagnostic(c, expr->token, "error", "E2021",
                           "This variable may be used before it is initialized.", suggestion);
            }
            expr->type = var->type;
            return expr->type;
        }
        case EXPR_ASSIGN: {
            if (checker->allowed_assignment != expr) {
                diagnostic(c, expr->token, "error", "E2023",
                           "Assignment is a statement, not a nested value expression.",
                           "Move the assignment to its own statement, then use the variable.");
            }
            Expr *target = expr->as.assign.target;
            bool assignment_through_reference = target &&
                target->kind == EXPR_UNARY &&
                target->as.unary.op.type == TOKEN_STAR;
            VarDecl *var = NULL;
            YType target_type = TYPE_ERROR;
            if (target && target->kind == EXPR_NAME) {
                var = scope_lookup(checker->scope, target->as.name.name);
                if (var) {
                    target->as.name.variable = var;
                    target->as.name.name = var->name;
                    target->type = var->type;
                    target_type = var->type;
                }
            } else if (target && target->kind == EXPR_INDEX) {
                (void)check_expr(checker, target);
                var = target->as.index.variable;
                target_type = target->type;
            } else if (target && target->kind == EXPR_UNARY &&
                       target->as.unary.op.type == TOKEN_STAR) {
                target_type = check_expr(checker, target);
                Expr *reference_expr = target->as.unary.right;
                YType reference_type = reference_expr ? reference_expr->type : TYPE_ERROR;
                if (!ylang_type_reference_is_mutable(c, reference_type)) {
                    diagnostic(c, target->token, "error", "E2201",
                               "Cannot write through a shared reference.",
                               "Use an '&mut T' reference to modify the referenced value.");
                }
                if (reference_expr && reference_expr->kind == EXPR_NAME)
                    var = reference_expr->as.name.variable;
            } else if (target && target->kind == EXPR_MEMBER) {
                target_type = check_expr(checker, target);
                var = sema_member_root_variable(target);
                YType container_type = target->as.member.target ?
                    target->as.member.target->type : TYPE_ERROR;
                bool supported_member = ylang_type_is_struct(c, container_type) ||
                    ylang_type_is_tuple(c, container_type);
                if (!var || !supported_member) {
                    diagnostic(c, expr->token, "error", "E2078",
                               "Only a field path rooted at a named struct or tuple variable can be assigned.",
                               "Store the value in a mutable variable, then assign to its field or tuple element.");
                }
            }
            if (!var) {
                diagnostic(c, expr->token, "error", "E2092",
                           "Cannot assign to an unknown variable, invalid array element, or unsupported field target.",
                           "Declare the variable first and use a valid variable, array element, or struct field.");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            expr->as.assign.variable = var;
            if (ylang_type_is_struct(c, target_type) &&
                ylang_type_contains_owned_storage(c, target_type) &&
                (target->kind == EXPR_NAME || target->kind == EXPR_MEMBER)) {
                diagnostic(c, target->token, "error", "E2118",
                           "Whole owning structs cannot be reassigned in this stage.",
                           "Create a new owner or update an individual owned_string field; whole-struct replacement needs transactional drop glue.");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (target && target->kind == EXPR_INDEX &&
                ylang_type_contains_owned_storage(c, target_type)) {
                diagnostic(c, target->token, "error", "E2118",
                           "Owning array elements cannot be replaced in this ownership stage.",
                           "Initialize each owned_string element once; reassignment and element-level moves require dedicated array drop glue.");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (ylang_type_reference_element(c, target_type) != TYPE_ERROR) {
                diagnostic(c, expr->token, "error", "E2204",
                           "Reference bindings cannot be reassigned in this stage.",
                           "Create the reference once at its declaration; explicit reborrowing and reassignment will be added later.");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (ylang_type_is_dynamic_array(c, target_type) &&
                !assignment_through_reference) {
                diagnostic(c, expr->token, "error", "E2178",
                           "Array<int> bindings cannot be reassigned.",
                           "Use array.push/array.resize to change contents, or create a new owner with move(name).");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (expr->as.assign.is_compound &&
                target_type != TYPE_INT && target_type != TYPE_FLOAT) {
                diagnostic(c, expr->token, "error", "E2095",
                           "The '+=' operator requires an int or float target.",
                           "Use '+=' only with matching int or float values.");
            }
            if (var->is_array && target && target->kind == EXPR_NAME) {
                diagnostic(c, expr->token, "error", "E2037",
                           "Whole-array assignment is not supported.",
                           "Assign to a specific element, for example values[0] = 5;.");
                (void)check_expr(checker, expr->as.assign.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            Expr *right_expr = expr->as.assign.right;
            bool self_move = target && target->kind == EXPR_NAME &&
                right_expr && right_expr->kind == EXPR_CALL &&
                strcmp(right_expr->as.call.name, "move") == 0 &&
                !resolve_function(checker, "move") &&
                right_expr->as.call.count == 1U &&
                right_expr->as.call.args[0]->kind == EXPR_NAME &&
                strcmp(target->as.name.name,
                       right_expr->as.call.args[0]->as.name.name) == 0;
            YType right = check_expr(checker, right_expr);
            if (right_expr && right_expr->is_borrowed_value &&
                ylang_type_contains_owned_storage(c, target_type)) {
                diagnostic(c, right_expr->token, "error", "E2210",
                           "Cannot assign borrowed storage into an owning binding.",
                           "Clone the value explicitly before assigning it to an owner.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (self_move) {
                diagnostic(c, expr->token, "error", "E2114",
                           "A binding cannot be moved into itself.",
                           "Move into a different destination variable.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (assignment_through_reference && target_type != TYPE_ERROR &&
                ylang_type_contains_owned_storage(c, target_type) &&
                target_type != TYPE_OWNED_STRING &&
                !ylang_type_is_dynamic_array(c, target_type)) {
                diagnostic(c, expr->token, "error", "E2208",
                           "Cannot replace this owning storage through a reference yet.",
                           "This type needs dedicated drop glue before reference-based replacement can be safe.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (!assignment_through_reference &&
                (var->shared_borrows > 0U || var->mutably_borrowed)) {
                diagnostic(c, expr->token, "error", "E2200",
                           "Cannot assign to a value while it is borrowed.",
                           "End every reference binding that borrows this owner before assigning to it.");
            }
            if (!assignment_through_reference && var->is_const) {
                if (var->is_compile_time_const) {
                    diagnostic(c, expr->token, "error", "E2022",
                               "Cannot assign to an immutable binding.",
                               "Keep 'const' and remove this assignment, or declare it mutable.");
                } else {
                    diagnostic(c, expr->token, "error", "E2022",
                               "Cannot assign to an immutable binding.",
                               "Use 'mut' when the binding must be reassigned.");
                }
            }
            if (target_type == TYPE_OWNED_STRING && right == TYPE_OWNED_STRING &&
                right_expr && right_expr->kind == EXPR_NAME) {
                diagnostic(c, right_expr->token, "error", "E2115",
                           "Assigning an owned_string variable would copy ownership.",
                           "Use move(name) to transfer ownership, or string.own(value) to clone a string.");
            }
            if (right == TYPE_NULL && is_raw_pointer_type(c, target_type)) {
                right = target_type;
                right_expr->type = target_type;
            } else if (is_pointer_compatible(c, target_type, right) &&
                       target_type != right) {
                right = target_type;
                right_expr->type = target_type;
            }
            if (right != TYPE_ERROR && target_type != TYPE_ERROR && right != target_type) {
                if (is_fixed_integer_type(target_type) &&
                    (right_expr->kind == EXPR_INT || right_expr->kind == EXPR_UNARY) &&
                    fit_fixed_integer_literal(c, right_expr, target_type)) {
                    right = target_type;
                }
            }
            if (assignment_through_reference &&
                ylang_type_is_dynamic_array(c, target_type)) {
                if (right_expr && right_expr->kind == EXPR_NAME) {
                    diagnostic(c, right_expr->token, "error", "E2177",
                               "Assigning an Array<int> variable copies ownership.",
                               "Transfer the replacement explicitly with move(name), or create a new array.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                expr->assignment_replaces_dynamic_array = true;
            }
            if (right != TYPE_ERROR && target_type != TYPE_ERROR && right != target_type) {
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                    "The assignment target has type %s, but the assigned expression has type %s.",
                    semantic_type_name(c, target_type), semantic_type_name(c, right));
                diagnostic(c, expr->token, "error", "E2001",
                           "Assignment type mismatch.", suggestion);
            }
            var->initialized = true;
            var->moved = false;
            expr->type = target_type;
            return expr->type;
        }
        case EXPR_UNARY: {
            TokenType op = expr->as.unary.op.type;
            Expr *operand = expr->as.unary.right;
            if (op == TOKEN_MINUS && operand && operand->kind == EXPR_INT) {
                char *literal = token_copy(c, operand->token);
                errno = 0;
                char *end = NULL;
                int base = literal[0] == '0' &&
                    (literal[1] == 'x' || literal[1] == 'X') ? 16 : 10;
                unsigned long long magnitude = strtoull(literal, &end, base);
                if (errno != ERANGE && end != literal && *end == '\0' &&
                    magnitude == (unsigned long long)INT64_MAX + 1ULL) {
                    expr->is_min_int = true;
                    operand->type = TYPE_INT;
                    expr->type = TYPE_INT;
                    return expr->type;
                }
            }
            if (op == TOKEN_AMPERSAND) {
                if (!checker->allow_borrow_expression) {
                    diagnostic(c, expr->token, "error", "E2193",
                               "A borrow expression requires a local reference initializer or synchronous call argument.",
                               "Write 'let reference: &T = &value;', or pass '&value' to a function parameter of type '&T'.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                Expr *place = operand;
                if (!place || (place->kind != EXPR_NAME &&
                               place->kind != EXPR_MEMBER &&
                               place->kind != EXPR_INDEX)) {
                    diagnostic(c, expr->token, "error", "E2194",
                               "Borrowing requires a named variable, field, or indexed element.",
                               "Borrow a stable local place such as '&value', '&point.x', or '&items[0]'.");
                    (void)check_expr(checker, operand);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                YType place_type = check_expr(checker, place);
                VarDecl *owner = sema_place_root_variable(place);
                if (place_type == TYPE_ERROR || !owner || owner->is_global) {
                    diagnostic(c, expr->token, "error", "E2194",
                               "Borrowing requires an initialized local variable.",
                               "Borrow a local value whose lifetime is controlled by the current function.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->is_mutable_borrow) {
                    if (place->kind == EXPR_INDEX && owner->is_array &&
                        ylang_type_contains_owned_storage(c, place_type)) {
                        diagnostic(c, expr->token, "error", "E2211",
                                   "Mutable element borrows are not supported for owning arrays yet.",
                                   "Read an owned array element through a shared borrow, or wait for element-level replacement and drop tracking.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    if (owner->is_const) {
                        diagnostic(c, expr->token, "error", "E2195",
                                   "Cannot mutably borrow an immutable binding.",
                                   "Declare the owner with 'let mut' before creating an '&mut' reference.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    if (owner->mutably_borrowed || owner->shared_borrows > 0U) {
                        diagnostic(c, expr->token, "error", "E2196",
                                   "Mutable borrow conflicts with an existing borrow.",
                                   "End all existing borrows before creating an exclusive '&mut' reference.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    owner->mutably_borrowed = true;
                } else {
                    if (owner->mutably_borrowed) {
                        diagnostic(c, expr->token, "error", "E2197",
                                   "Shared borrow conflicts with an active mutable borrow.",
                                   "End the mutable borrow before creating a shared '&' reference.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    owner->shared_borrows++;
                }
                expr->borrowed_owner = owner;
                expr->borrow_acquired = true;
                expr->type = ylang_type_make_reference(c, place_type,
                                                       expr->is_mutable_borrow);
                return expr->type;
            }
            YType right = check_expr(checker, operand);
            if (op == TOKEN_STAR) {
                YType referent = ylang_type_reference_element(c, right);
                if (referent == TYPE_ERROR) {
                    diagnostic(c, expr->token, "error", "E2198",
                               "Safe dereference requires a YLang reference.",
                               "Use '*' only with '&T' or '&mut T'; raw pointers require ptr.deref inside unsafe.");
                    expr->type = TYPE_ERROR;
                } else {
                    expr->type = referent;
                    expr->is_borrowed_value =
                        ylang_type_contains_owned_storage(c, referent);
                }
                return expr->type;
            }
            if (op == TOKEN_AWAIT) {
                if (right != TYPE_HTTP_TASK && right != TYPE_ERROR) {
                    diagnostic(c, expr->token, "error", "E2123",
                               "await requires an http_task handle.",
                               "Create a task with http.request_async(method, url, body, headers), then write 'await task'.");
                    expr->type = TYPE_ERROR;
                } else {
                    expr->type = TYPE_OWNED_STRING;
                }
            } else if (op == TOKEN_TILDE) {
                if (right != TYPE_INT && !is_fixed_integer_type(right) && right != TYPE_ERROR) {
                    diagnostic(c, expr->token, "error", "E2155",
                               "Bitwise complement '~' requires an int operand or a fixed-width integer operand.",
                               "Use '~' with int or a fixed-width integer value.");
                    expr->type = TYPE_ERROR;
                } else expr->type = right;
            } else if (op == TOKEN_MINUS) {
                if (is_unsigned_fixed_integer_type(right)) {
                    diagnostic(c, expr->token, "error", "E2030",
                               "Unary '-' cannot be used with an unsigned fixed-width integer.",
                               "Use an unsigned value without a sign or an explicit signed type.");
                    expr->type = TYPE_ERROR;
                } else if (right != TYPE_INT && right != TYPE_FLOAT &&
                           !is_fixed_integer_type(right) && right != TYPE_ERROR) {
                    diagnostic(c, expr->token, "error", "E2030",
                               "Unary '-' requires a numeric value.",
                               "Use int or float, or remove the minus sign.");
                    expr->type = TYPE_ERROR;
                } else expr->type = right;
            } else {
                if (right != TYPE_BOOL && right != TYPE_ERROR) {
                    diagnostic(c, expr->token, "error", "E2031",
                               "Logical negation requires a bool value.",
                               "Use a comparison such as 'age >= 18' to produce bool.");
                    expr->type = TYPE_ERROR;
                } else expr->type = TYPE_BOOL;
            }
            return expr->type;
        }
        case EXPR_BINARY: {
            YType left = check_expr(checker, expr->as.binary.left);
            YType right = check_expr(checker, expr->as.binary.right);
            TokenType op = expr->as.binary.op.type;
            if (left == TYPE_ERROR || right == TYPE_ERROR) {
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (is_owned_temporary_expression(expr->as.binary.left)) {
                diagnose_lost_owned_temporary(c, expr->as.binary.left);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (is_owned_temporary_expression(expr->as.binary.right)) {
                diagnose_lost_owned_temporary(c, expr->as.binary.right);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (is_fixed_integer_type(left) &&
                (expr->as.binary.right->kind == EXPR_INT ||
                 expr->as.binary.right->kind == EXPR_UNARY) &&
                fit_fixed_integer_literal(c, expr->as.binary.right, left)) {
                right = left;
            } else if (is_fixed_integer_type(right) &&
                       (expr->as.binary.left->kind == EXPR_INT ||
                        expr->as.binary.left->kind == EXPR_UNARY) &&
                       fit_fixed_integer_literal(c, expr->as.binary.left, right)) {
                left = right;
            }
            if (op == TOKEN_SHIFT_LEFT || op == TOKEN_SHIFT_RIGHT) {
                if (is_fixed_integer_type(left) || is_fixed_integer_type(right)) {
                    if (!is_fixed_integer_type(left) ||
                        !is_fixed_integer_type(right) ||
                        left != right) {
                        diagnostic(c, expr->token, "error", "E2155",
                                   "Fixed-width shift operands require the same integer type.",
                                   "Use matching fixed-width values on both sides of a shift.");
                        expr->type = TYPE_ERROR;
                    } else {
                        int64_t shift_count = 0;
                        if (constant_integer_value(expr->as.binary.right, &shift_count) &&
                            (shift_count < 0 || shift_count >= 64)) {
                            diagnostic(c, expr->as.binary.right->token, "error", "E2155",
                                       "Bitwise shift count is outside the valid range.",
                                       "Use a shift count between 0 and 63.");
                            expr->type = TYPE_ERROR;
                        } else expr->type = left;
                    }
                } else if (left != TYPE_INT || right != TYPE_INT) {
                    diagnostic(c, expr->token, "error", "E2155",
                               "Shift operators '<<' and '>>' require two int operands.",
                               "Use integer values on both sides of a shift operator.");
                    expr->type = TYPE_ERROR;
                } else {
                    int64_t shift_count = 0;
                    if (constant_integer_value(expr->as.binary.right, &shift_count) &&
                        (shift_count < 0 || shift_count >= 64)) {
                        diagnostic(c, expr->as.binary.right->token, "error", "E2155",
                                   "Bitwise shift count is outside the valid range.",
                                   "Use a shift count between 0 and 63.");
                        expr->type = TYPE_ERROR;
                    } else expr->type = TYPE_INT;
                }
                return expr->type;
            }
            if (op == TOKEN_AMPERSAND || op == TOKEN_PIPE || op == TOKEN_CARET) {
                if (is_fixed_integer_type(left) || is_fixed_integer_type(right)) {
                    if (!is_fixed_integer_type(left) ||
                        !is_fixed_integer_type(right) ||
                        left != right) {
                        diagnostic(c, expr->token, "error", "E2155",
                                   "Fixed-width bitwise operands require the same integer type.",
                                   "Use matching fixed-width values on both sides.");
                        expr->type = TYPE_ERROR;
                    } else expr->type = left;
                } else if (left != TYPE_INT || right != TYPE_INT) {
                    diagnostic(c, expr->token, "error", "E2155",
                               "Bitwise operators '&', '|', and '^' require two int operands.",
                               "Use integer values on both sides of a bitwise operator.");
                    expr->type = TYPE_ERROR;
                } else expr->type = TYPE_INT;
                return expr->type;
            }
            if (op == TOKEN_AND || op == TOKEN_OR) {
                if (left != TYPE_BOOL || right != TYPE_BOOL) {
                    diagnostic(c, expr->token, "error", "E2032",
                               "Logical operators 'and' and 'or' require bool operands.",
                               "Compare values first, for example 'age >= 18 and enabled'.");
                    expr->type = TYPE_ERROR;
                } else expr->type = TYPE_BOOL;
                return expr->type;
            }
            if (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                op == TOKEN_SLASH || op == TOKEN_PERCENT) {
                if (op == TOKEN_PERCENT) {
                    if (is_fixed_integer_type(left) || is_fixed_integer_type(right)) {
                        if (!is_fixed_integer_type(left) ||
                            !is_fixed_integer_type(right) ||
                            left != right) {
                            diagnostic(c, expr->token, "error", "E2033",
                                       "Fixed-width modulo operands require the same integer type.",
                                       "Use matching fixed-width values on both sides of '%'.");
                            expr->type = TYPE_ERROR;
                        } else expr->type = left;
                    } else if (left != TYPE_INT || right != TYPE_INT) {
                        diagnostic(c, expr->token, "error", "E2033",
                                   "The '%' operator requires two int operands.",
                                   "Use int values on both sides of '%'.");
                        expr->type = TYPE_ERROR;
                    } else expr->type = TYPE_INT;
                } else if (!same_numeric_type(left, right)) {
                    diagnostic(c, expr->token, "error", "E2034",
                               "Arithmetic operands must have the same numeric type.",
                               "Use two int values or two float values; convert explicitly when needed.");
                    expr->type = TYPE_ERROR;
                } else expr->type = left;
                return expr->type;
            }
            if (op == TOKEN_LESS || op == TOKEN_LESS_EQUAL ||
                op == TOKEN_GREATER || op == TOKEN_GREATER_EQUAL) {
                if (!(same_numeric_type(left, right) ||
                      (left == TYPE_CHAR && right == TYPE_CHAR) ||
                      (left == TYPE_CHR && right == TYPE_CHR) ||
                      (is_string_type(left) && is_string_type(right)))) {
                    diagnostic(c, expr->token, "error", "E2035",
                               "Ordered comparisons require matching numeric types, two chars, or two strings.",
                               "Make both operands the same compatible type.");
                    expr->type = TYPE_ERROR;
                } else expr->type = TYPE_BOOL;
                return expr->type;
            }
            if (op == TOKEN_EQUAL_EQUAL || op == TOKEN_BANG_EQUAL) {
                if (left == TYPE_NULL && is_raw_pointer_type(c, right)) {
                    left = right;
                    expr->as.binary.left->type = right;
                } else if (right == TYPE_NULL && is_raw_pointer_type(c, left)) {
                    right = left;
                    expr->as.binary.right->type = left;
                }
                if (is_pointer_compatible(c, left, right) && left != right) {
                    right = left;
                    expr->as.binary.right->type = left;
                } else if (is_pointer_compatible(c, right, left) && left != right) {
                    left = right;
                    expr->as.binary.left->type = right;
                }
                bool comparable_string_pair = is_string_type(left) && is_string_type(right);
                bool pointer_pair = is_raw_pointer_type(c, left) &&
                                    is_raw_pointer_type(c, right) && left == right;
                expr->is_raw_pointer_comparison = pointer_pair;
                bool tuple_pair = left == right && ylang_type_is_tuple(c, left) &&
                                  sema_equality_supported(c, left, 0U);
                bool struct_pair = left == right && ylang_type_is_struct(c, left);
                if ((!comparable_string_pair && !tuple_pair && !pointer_pair &&
                     left != right) ||
                    left == TYPE_VOID || ylang_type_is_struct(c, left) ||
                    (ylang_type_is_composite(c, left) && !tuple_pair && !pointer_pair)) {
                    diagnostic(c, expr->token, "error", "E2036",
                               struct_pair
                                   ? "Struct values do not support equality comparisons yet."
                                   : (ylang_type_is_tuple(c, left)
                                       ? "This tuple contains values that do not support equality comparison."
                                       : "Equality comparisons require matching comparable non-void types."),
                               struct_pair
                                   ? "Compare the struct's fields explicitly, for example 'point.x == other.x'."
                                   : (ylang_type_is_tuple(c, left)
                                       ? "Use tuple equality only when every element is a comparable scalar, string, enum, raw pointer, or nested comparable tuple."
                                       : "Compare values of the same comparable type."));
                    expr->type = TYPE_ERROR;
                } else expr->type = TYPE_BOOL;
                return expr->type;
            }
            expr->type = TYPE_ERROR;
            return expr->type;
        }
        case EXPR_ARRAY: {
            if (expr->as.array.count == 0) {
                diagnostic(c, expr->token, "error", "E2024",
                           "An array literal must contain at least one element.",
                           "Initialize the array with one or more values.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            YType element_type = check_expr(checker, expr->as.array.items[0]);
            for (size_t i = 1; i < expr->as.array.count; i++) {
                YType item_type = check_expr(checker, expr->as.array.items[i]);
                if (item_type != TYPE_ERROR && element_type != TYPE_ERROR &&
                    item_type != element_type) {
                    diagnostic(c, expr->as.array.items[i]->token, "error", "E2025",
                               "All array elements must have the same type.",
                               "Use one element type throughout the array literal.");
                    element_type = TYPE_ERROR;
                }
            }
            expr->type = element_type;
            return expr->type;
        }
        case EXPR_TUPLE: {
            if (expr->as.tuple.count < 2U) {
                diagnostic(c, expr->token, "error", "E2172",
                           "A tuple literal must contain at least two values.",
                           "Write a tuple such as (1, 2).");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            if (expr->as.tuple.count > 64U) {
                diagnostic(c, expr->token, "error", "E2172",
                           "This tuple has too many elements.",
                           "Use at most 64 elements per tuple, or use a struct for larger records.");
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            YType *element_types = arena_alloc(&c->arena,
                expr->as.tuple.count * sizeof(*element_types));
            bool valid = true;
            for (size_t i = 0; i < expr->as.tuple.count; i++) {
                Expr *item = expr->as.tuple.items[i];
                YType item_type = check_expr(checker, item);
                if (item_type == TYPE_NULL) {
                    diagnostic(c, item->token, "error", "E2172",
                               "A null literal needs an explicit raw-pointer type context and cannot be inferred inside a tuple.",
                               "Declare a typed pointer variable initialized to null, then place that variable in the tuple.");
                    valid = false;
                } else if (item_type == TYPE_VOID) {
                    diagnostic(c, item->token, "error", "E2172",
                               "A void expression cannot be stored in a tuple.",
                               "Use a value-producing expression for every tuple element.");
                    valid = false;
                } else if (item_type == TYPE_BORROWED_STRING ||
                           ylang_type_contains_owned_storage(c, item_type)) {
                    diagnostic(c, item->token, "error", "E2172",
                               "This owning or borrowed value cannot currently be stored in a tuple.",
                               "Use a scalar, struct, enum, raw pointer, or nested tuple in tuples until aggregate drop glue is implemented.");
                    valid = false;
                }
                if (is_owned_temporary_expression(item)) {
                    diagnose_lost_owned_temporary(c, item);
                    valid = false;
                }
                element_types[i] = item_type;
            }
            if (!valid) {
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            expr->type = ylang_type_make_tuple(c, element_types,
                                               expr->as.tuple.count);
            return expr->type;
        }
        case EXPR_INDEX: {
            Expr *target = expr->as.index.target;
            if (!target || target->kind != EXPR_NAME) {
                diagnostic(c, expr->token, "error", "E2026",
                           "Only named fixed-size arrays can be indexed.",
                           "Index an array variable such as values[0].");
                (void)check_expr(checker, expr->as.index.index);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            bool previous_array_access = checker->allow_array_name;
            checker->allow_array_name = true;
            (void)check_expr(checker, target);
            checker->allow_array_name = previous_array_access;
            VarDecl *var = target->as.name.variable;
            expr->as.index.variable = var;
            YType index_type = check_expr(checker, expr->as.index.index);
            if (!var || !var->is_array) {
                diagnostic(c, expr->token, "error", "E2027",
                           "Indexing requires an array variable.",
                           "Declare an array with syntax such as 'let int values[] = [1, 2, 3];'.");
                expr->type = TYPE_ERROR;
            } else if (index_type != TYPE_INT && index_type != TYPE_ERROR) {
                diagnostic(c, expr->as.index.index->token, "error", "E2028",
                           "Array indices must have type int.",
                           "Use an integer index such as values[0].");
                expr->type = TYPE_ERROR;
            } else {
                expr->type = var->type;
                expr->is_borrowed_value =
                    ylang_type_contains_owned_storage(c, var->type);
            }
            return expr->type;
        }
        case EXPR_CALL: {
            if (strcmp(expr->as.call.name, "std.chr") == 0 ||
                strcmp(expr->as.call.name, "std.ord") == 0) {
                const bool make_character = strcmp(expr->as.call.name, "std.chr") == 0;
                if (expr->as.call.count != 1U) {
                    diagnostic(c, expr->token, "error", "E2180",
                               "Unicode conversion expects exactly one argument.",
                               make_character ? "Use std::chr(code) with one int Unicode scalar value."
                                              : "Use std::ord(character) with one chr value.");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                YType argument_type = check_expr(checker, expr->as.call.args[0]);
                YType expected_type = make_character ? TYPE_INT : TYPE_CHR;
                if (argument_type != expected_type && argument_type != TYPE_ERROR) {
                    diagnostic(c, expr->as.call.args[0]->token, "error", "E2181",
                               "Unicode conversion argument has the wrong type.",
                               make_character ? "std::chr expects an int Unicode code point."
                                              : "std::ord expects a chr Unicode character.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                expr->type = make_character ? TYPE_CHR : TYPE_INT;
                return expr->type;
            }
            if (strncmp(expr->as.call.name, "array.", 6U) == 0) {
                const char *name = expr->as.call.name;
                size_t expected = strcmp(name, "array.new") == 0 ? 1U :
                    (strcmp(name, "array.push") == 0 || strcmp(name, "array.get") == 0 ||
                     strcmp(name, "array.resize") == 0 ? 2U :
                    (strcmp(name, "array.set") == 0 ? 3U :
                    (strcmp(name, "array.length") == 0 || strcmp(name, "array.free") == 0 ? 1U : SIZE_MAX)));
                if (expected == SIZE_MAX) {
                    diagnostic(c, expr->token, "error", "E2176",
                               "Unknown dynamic array operation.",
                               "Use array.new, array.push, array.get, array.set, array.resize, array.length, or array.free.");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.call.count != expected) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        name, expected, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2176",
                               "Incorrect number of dynamic array arguments.", suggestion);
                }

                if (strcmp(name, "array.new") == 0) {
                    YType capacity_type = expr->as.call.count
                        ? check_expr(checker, expr->as.call.args[0]) : TYPE_ERROR;
                    if (capacity_type != TYPE_INT && capacity_type != TYPE_ERROR) {
                        diagnostic(c, expr->as.call.args[0]->token, "error", "E2176",
                                   "array.new expects an int initial capacity.",
                                   "Use array.new(0) or array.new(capacity).");
                    }
                    c->uses_dynamic_array = true;
                    expr->type = ylang_type_make_dynamic_array(c, TYPE_INT);
                    return expr->type;
                }

                Expr *owner_expr = expr->as.call.count ? expr->as.call.args[0] : NULL;
                YType owner_type = owner_expr ? check_expr(checker, owner_expr) : TYPE_ERROR;
                const bool read_only_operation =
                    strcmp(name, "array.get") == 0 ||
                    strcmp(name, "array.length") == 0;
                YType referenced_type = ylang_type_is_reference(c, owner_type)
                    ? ylang_type_reference_element(c, owner_type) : TYPE_ERROR;
                const bool borrowed_array =
                    read_only_operation && ylang_type_is_dynamic_array(c, referenced_type);
                const bool owned_array = ylang_type_is_dynamic_array(c, owner_type);
                if (!owner_expr || owner_expr->kind != EXPR_NAME ||
                    !owner_expr->as.name.variable ||
                    (!owned_array && !borrowed_array)) {
                    diagnostic(c, expr->token, "error", "E2176",
                               "This array operation requires a named Array<int> owner.",
                               "array.get and array.length also accept a named &Array<int> or &mut Array<int> reference; mutation and freeing require the owner.");
                    for (size_t i = 1; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }

                expr->array_owner_is_reference = borrowed_array;
                c->uses_dynamic_array = true;
                bool valid = true;
                VarDecl *owner_var = owner_expr->as.name.variable;
                bool mutating_operation =
                    strcmp(name, "array.push") == 0 ||
                    strcmp(name, "array.set") == 0 ||
                    strcmp(name, "array.resize") == 0;
                bool freeing_operation = strcmp(name, "array.free") == 0;
                if ((mutating_operation || freeing_operation) &&
                    (owner_var->shared_borrows > 0U || owner_var->mutably_borrowed)) {
                    diagnostic(c, owner_expr->token, "error", "E2207",
                               "Cannot mutate or free an Array<int> while it is borrowed.",
                               "End every reference binding to the array before mutating or freeing its storage.");
                    valid = false;
                }
                if (mutating_operation && owner_var->is_const) {
                    diagnostic(c, owner_expr->token, "error", "E2179",
                               "Mutating an Array<int> requires a mutable binding.",
                               "Declare the owner with 'mut values: Array<int>' before calling push, set, or resize.");
                    valid = false;
                }
                for (size_t i = 1; i < expr->as.call.count; i++) {
                    YType actual = check_expr(checker, expr->as.call.args[i]);
                    if (actual != TYPE_INT && actual != TYPE_ERROR) {
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2176",
                                   "Array indices, lengths, and Array<int> values must have type int.",
                                   "Pass an int value to this operation.");
                        valid = false;
                    }
                }
                if (!valid) {
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }

                if (strcmp(name, "array.free") == 0) {
                    VarDecl *owner = owner_expr->as.name.variable;
                    owner->moved = true;
                    owner->initialized = false;
                    expr->type = TYPE_BOOL;
                } else if (strcmp(name, "array.get") == 0 ||
                           strcmp(name, "array.length") == 0) {
                    expr->type = TYPE_INT;
                } else {
                    expr->type = TYPE_BOOL;
                }
                return expr->type;
            }

            if (strcmp(expr->as.call.name, "move") == 0 &&
                !resolve_function(checker, "move")) {
                if (expr->as.call.count != 1U) {
                    diagnostic(c, expr->token, "error", "E2111",
                               "move() expects exactly one owned value variable.",
                               "Use move(name) to transfer an owned string or Array<int> to a new owner.");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                Expr *argument = expr->as.call.args[0];
                if (argument->kind != EXPR_NAME) {
                    (void)check_expr(checker, argument);
                    diagnostic(c, argument->token, "error", "E2112",
                               "move() currently requires a named owned value.",
                               "Move a local binding directly, for example move(message) or move(values).");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                YType argument_type = check_expr(checker, argument);
                VarDecl *source = argument->as.name.variable;
                if (argument_type == TYPE_ERROR || !source) {
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                bool movable_string = is_movable_string_type(argument_type) &&
                                      !source->is_array;
                bool movable_array = ylang_type_is_dynamic_array(c, argument_type);
                bool movable_struct = ylang_type_is_struct(c, argument_type) &&
                                      ylang_type_contains_owned_storage(c, argument_type);
                if (!movable_string && !movable_array && !movable_struct) {
                    diagnostic(c, argument->token, "error", "E2112",
                               "move() requires a supported owned string, owning struct, or Array<int> variable.",
                               "Use move(name) to transfer an owned value to a new binding, function parameter, or return value.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                bool is_parameter = false;
                if (checker->function) {
                    for (size_t i = 0; i < checker->function->param_count; i++) {
                        if (checker->function->params[i] == source) {
                            is_parameter = true;
                            break;
                        }
                    }
                }
                if (source->is_global ||
                    (movable_string && argument_type != TYPE_OWNED_STRING && is_parameter)) {
                    diagnostic(c, argument->token, "error", "E2113",
                               "move() cannot transfer a global or a borrowed string parameter.",
                               "Use move() on a local owned value, or on an owned function parameter.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (source->shared_borrows > 0U || source->mutably_borrowed) {
                    diagnostic(c, argument->token, "error", "E2199",
                               "Cannot move a value while it is borrowed.",
                               "End every reference binding that borrows this owner before moving it.");
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (!source->initialized) {
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                source->moved = true;
                source->initialized = false;
                expr->type = argument_type;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "ptr.address_of") == 0 ||
                strcmp(expr->as.call.name, "ptr.address_of_mut") == 0 ||
                strcmp(expr->as.call.name, "ptr.deref") == 0 ||
                strcmp(expr->as.call.name, "ptr.write") == 0 ||
                strcmp(expr->as.call.name, "ptr.offset") == 0) {
                const char *name = expr->as.call.name;
                if (strcmp(name, "ptr.address_of") == 0 ||
                    strcmp(name, "ptr.address_of_mut") == 0) {
                    if (expr->as.call.count != 1U) {
                        diagnostic(c, expr->token, "error", "E2164",
                                   "Pointer address creation expects exactly one addressable place.",
                                   "Use ptr.address_of(value) or ptr.address_of_mut(value) with a named variable or field.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    Expr *arg = expr->as.call.args[0];
                    YType arg_type = check_expr(checker, arg);
                    VarDecl *source = sema_member_root_variable(arg);
                    bool mutable_pointer = strcmp(name, "ptr.address_of_mut") == 0;
                    if (arg_type == TYPE_ERROR) {
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    if (!source || !ylang_type_is_valid_raw_pointer_target(c, arg_type)) {
                        diagnostic(c, arg->token, "error", "E2164",
                                   "Raw pointers require a named variable or field with a non-owning storable type.",
                                   "Take the address of a scalar, enum, struct, tuple, or another raw pointer; temporaries and owned values are not addressable.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    if (mutable_pointer && source->is_const) {
                        diagnostic(c, arg->token, "error", "E2165",
                                   "A mutable raw pointer requires a mutable source place.",
                                   "Declare the root variable with mut before taking a mutable pointer.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    expr->type = ylang_type_make_raw_pointer(c, arg_type, mutable_pointer);
                    return expr->type;
                }
                if (strcmp(name, "ptr.deref") == 0) {
                    if (expr->as.call.count != 1U) {
                        diagnostic(c, expr->token, "error", "E2166",
                                   "ptr.deref expects exactly one raw pointer.",
                                   "Pass a value returned by ptr.address_of or ptr.address_of_mut.");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    YType pointer_type = check_expr(checker, expr->as.call.args[0]);
                    bool valid_pointer = is_raw_pointer_type(c, pointer_type);
                    if (!valid_pointer && pointer_type != TYPE_ERROR) {
                        diagnostic(c, expr->as.call.args[0]->token, "error", "E2166",
                                   "ptr.deref requires a raw pointer.",
                                   "Pass a value returned by ptr.address_of or ptr.address_of_mut.");
                    }
                    if (valid_pointer && checker->unsafe_depth == 0U) {
                        diagnostic(c, expr->token, "error", "E2167",
                                   "Raw pointer dereference is only allowed inside unsafe.",
                                   "Place the dereference in an unsafe { ... } block.");
                    }
                    expr->type = valid_pointer ?
                        ylang_type_pointer_element(c, pointer_type) : TYPE_ERROR;
                    return expr->type;
                }
                if (strcmp(name, "ptr.write") == 0) {
                    if (expr->as.call.count != 2U) {
                        diagnostic(c, expr->token, "error", "E2168",
                                   "ptr.write expects a mutable pointer and a matching value.",
                                   "Use ptr.write(pointer, value).");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    Expr *pointer_arg = expr->as.call.args[0];
                    Expr *value_arg = expr->as.call.args[1];
                    YType pointer_type = check_expr(checker, pointer_arg);
                    YType value_type = check_expr(checker, value_arg);
                    bool valid_pointer = is_raw_pointer_type(c, pointer_type);
                    bool valid = valid_pointer &&
                                 ylang_type_pointer_is_mutable(c, pointer_type);
                    YType pointee = valid_pointer ?
                        ylang_type_pointer_element(c, pointer_type) : TYPE_ERROR;
                    if (!valid && pointer_type != TYPE_ERROR) {
                        diagnostic(c, pointer_arg->token, "error", "E2168",
                                   "ptr.write requires a mutable raw pointer.",
                                   "Create it with ptr.address_of_mut and do not convert away its mutability.");
                    }
                    if (value_type == TYPE_NULL && is_raw_pointer_type(c, pointee)) {
                        value_type = pointee;
                        value_arg->type = pointee;
                    } else if (is_pointer_compatible(c, pointee, value_type) &&
                               pointee != value_type) {
                        value_type = pointee;
                        value_arg->type = pointee;
                    }
                    if (valid_pointer && value_type != TYPE_ERROR &&
                        value_type != pointee) {
                        diagnostic(c, value_arg->token, "error", "E2168",
                                   "ptr.write value type must exactly match the pointer's pointee type.",
                                   "Pass a value with the same type as the pointer target.");
                        valid = false;
                    } else if (value_type == TYPE_ERROR) {
                        valid = false;
                    }
                    if (valid_pointer && checker->unsafe_depth == 0U) {
                        diagnostic(c, expr->token, "error", "E2167",
                                   "Raw pointer writes are only allowed inside unsafe.",
                                   "Place the write in an unsafe { ... } block.");
                    }
                    expr->type = valid ? TYPE_VOID : TYPE_ERROR;
                    return expr->type;
                }
                if (strcmp(name, "ptr.offset") == 0) {
                    if (expr->as.call.count != 2U) {
                        diagnostic(c, expr->token, "error", "E2169",
                                   "ptr.offset expects a raw pointer and an int offset.",
                                   "Use ptr.offset(pointer, count).");
                        expr->type = TYPE_ERROR;
                        return expr->type;
                    }
                    YType pointer_type = check_expr(checker, expr->as.call.args[0]);
                    YType offset_type = check_expr(checker, expr->as.call.args[1]);
                    bool valid_pointer = is_raw_pointer_type(c, pointer_type);
                    bool valid = valid_pointer && offset_type == TYPE_INT;
                    if ((!valid_pointer && pointer_type != TYPE_ERROR) ||
                        (offset_type != TYPE_INT && offset_type != TYPE_ERROR)) {
                        diagnostic(c, expr->token, "error", "E2169",
                                   "ptr.offset requires a raw pointer and an int offset.",
                                   "Use ptr.offset(pointer, count).");
                    }
                    if (valid_pointer && checker->unsafe_depth == 0U) {
                        diagnostic(c, expr->token, "error", "E2170",
                                   "Raw pointer offset is only allowed inside unsafe.",
                                   "Place ptr.offset(...) inside unsafe { ... } and keep the result within the same object or one-past it.");
                    }
                    expr->type = valid ? pointer_type : TYPE_ERROR;
                    return expr->type;
                }
            }
            if (strncmp(expr->as.call.name, "voice.", 6) == 0) {
                c->uses_voice = true;
                if (strcmp(expr->as.call.name, "voice.play_stream") == 0) c->uses_http = true;
                const VoiceBuiltin *builtin = find_voice_builtin(expr->as.call.name);
                if (!builtin) {
                    diagnostic(c, expr->token, "error", "E2130",
                               "Unknown Voice function.",
                               "Use voice.init(), voice.play(...), voice.play_stream(...), voice.pause(), voice.resume(), voice.stop(), voice.is_playing(), voice.is_paused(), voice.is_finished(), voice.set_volume(...), voice.last_error(), or voice.shutdown().");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.call.count != builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        builtin->name, builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2131",
                               "Incorrect number of Voice arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType actual = check_expr(checker, expr->as.call.args[i]);
                    if (actual == TYPE_OWNED_STRING &&
                        is_owned_temporary_expression(expr->as.call.args[i]) &&
                        i < builtin->arity && builtin->args[i] == TYPE_STRING) {
                        diagnose_lost_owned_temporary(c, expr->as.call.args[i]);
                    }
                    if (i < builtin->arity && actual != TYPE_ERROR &&
                        actual != builtin->args[i] &&
                        !(builtin->args[i] == TYPE_STRING && is_string_type(actual))) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of %s expects %s, but received %s.",
                            i + 1, builtin->name, semantic_type_name(c, builtin->args[i]),
                            semantic_type_name(c, actual));
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2132",
                                   "Voice argument type mismatch.", suggestion);
                    }
                }
                expr->type = builtin->result;
                return expr->type;
            }
            if (strncmp(expr->as.call.name, "tui.", 4) == 0) {
                c->uses_tui = true;
                const TuiBuiltin *builtin = find_tui_builtin(expr->as.call.name);
                if (!builtin) {
                    diagnostic(c, expr->token, "error", "E2152",
                               "Unknown TUI function.",
                               "Use tui.init, tui.read_key, tui.poll_key, tui.width, tui.height, tui.clear, tui.write, tui.set_cursor, tui.hide_cursor, tui.show_cursor, tui.sleep_ms, tui.last_error, or tui.shutdown.");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.call.count != builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        builtin->name, builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2153",
                               "Incorrect number of TUI arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType actual = check_expr(checker, expr->as.call.args[i]);
                    if (actual == TYPE_OWNED_STRING &&
                        is_owned_temporary_expression(expr->as.call.args[i]) &&
                        i < builtin->arity && builtin->args[i] == TYPE_STRING) {
                        diagnose_lost_owned_temporary(c, expr->as.call.args[i]);
                    }
                    if (i < builtin->arity && actual != TYPE_ERROR &&
                        actual != builtin->args[i] &&
                        !(builtin->args[i] == TYPE_STRING && is_string_type(actual))) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of %s expects %s, but received %s.",
                            i + 1, builtin->name, semantic_type_name(c, builtin->args[i]),
                            semantic_type_name(c, actual));
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2154",
                                   "TUI argument type mismatch.", suggestion);
                    }
                }
                expr->type = builtin->result;
                return expr->type;
            }
            if (strncmp(expr->as.call.name, "gui.", 4) == 0) {
                c->uses_gui = true;
                const GuiBuiltin *builtin = find_gui_builtin(expr->as.call.name);
                if (!builtin) {
                    diagnostic(c, expr->token, "error", "E2089",
                               "Unknown GUI function.",
                               "Use a documented gui.* function such as gui.init() or gui.create_window(...).");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.call.count != builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        builtin->name, builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2085",
                               "Incorrect number of GUI function arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType actual = check_expr(checker, expr->as.call.args[i]);
                    if (actual == TYPE_OWNED_STRING &&
                        is_owned_temporary_expression(expr->as.call.args[i]) &&
                        i < builtin->arity && builtin->args[i] == TYPE_STRING) {
                        diagnose_lost_owned_temporary(c, expr->as.call.args[i]);
                    }
                    if (i < builtin->arity && actual != TYPE_ERROR &&
                        actual != builtin->args[i] &&
                        !(builtin->args[i] == TYPE_STRING && is_string_type(actual))) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of %s expects %s, but received %s.",
                            i + 1, builtin->name, semantic_type_name(c, builtin->args[i]),
                            semantic_type_name(c, actual));
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2090",
                                   "GUI argument type mismatch.", suggestion);
                    }
                }
                expr->type = builtin->result;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "to_float") == 0 ||
                strcmp(expr->as.call.name, "to_int") == 0 ||
                strcmp(expr->as.call.name, "to_string") == 0) {
                const char *name = expr->as.call.name;
                if (expr->as.call.count != 1) {
                    diagnostic(c, expr->token, "error", "E2086",
                               "A conversion function expects exactly one argument.",
                               "Pass one value, for example to_float(42).");
                }
                YType arg_type = expr->as.call.count ? check_expr(checker, expr->as.call.args[0]) : TYPE_ERROR;
                for (size_t i = 1; i < expr->as.call.count; i++) (void)check_expr(checker, expr->as.call.args[i]);
                if (arg_type == TYPE_OWNED_STRING && expr->as.call.count > 0U &&
                    is_owned_temporary_expression(expr->as.call.args[0])) {
                    diagnose_lost_owned_temporary(c, expr->as.call.args[0]);
                }
                if (strcmp(name, "to_float") == 0) {
                    if (arg_type != TYPE_INT && arg_type != TYPE_ERROR)
                        diagnostic(c, expr->token, "error", "E2045", "to_float expects an int argument.",
                                   "Use to_float(integer_value); float values do not need conversion.");
                    expr->type = TYPE_FLOAT;
                } else if (strcmp(name, "to_int") == 0) {
                    if (arg_type != TYPE_FLOAT && arg_type != TYPE_ERROR)
                        diagnostic(c, expr->token, "error", "E2045", "to_int expects a float argument.",
                                   "Use to_int(float_value); conversion truncates toward zero and checks range.");
                    expr->type = TYPE_INT;
                } else {
                    if (arg_type != TYPE_INT && arg_type != TYPE_FLOAT && arg_type != TYPE_BOOL &&
                        arg_type != TYPE_CHAR && arg_type != TYPE_CHR && arg_type != TYPE_BYTE && !is_string_type(arg_type) && arg_type != TYPE_ERROR)
                        diagnostic(c, expr->token, "error", "E2045", "to_string cannot convert this type.",
                                   "Supported types are int, float, bool, char, chr, byte, string, and owned_string.");
                    expr->type = arg_type == TYPE_OWNED_STRING ?
                        TYPE_OWNED_STRING : TYPE_STRING;
                }
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "length") == 0) {
                if (expr->as.call.count != 1) {
                    diagnostic(c, expr->token, "error", "E2087",
                               "length expects exactly one array argument.",
                               "Use length(values) to get the number of elements.");
                    for (size_t i = 0; i < expr->as.call.count; i++)
                        (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                Expr *arg = expr->as.call.args[0];
                bool previous = checker->allow_array_name;
                checker->allow_array_name = true;
                (void)check_expr(checker, arg);
                checker->allow_array_name = previous;
                if (arg->kind != EXPR_NAME || !arg->as.name.variable ||
                    !arg->as.name.variable->is_array) {
                    diagnostic(c, arg->token, "error", "E2096",
                               "length requires an array variable.",
                               "Pass a declared array, for example length(values).");
                    expr->type = TYPE_ERROR;
                } else {
                    expr->type = TYPE_INT;
                }
                return expr->type;
            }
            if (strncmp(expr->as.call.name, "http.stream_", 12U) == 0) {
                c->uses_http = true;
                const char *name = expr->as.call.name;
                size_t expected = 0U;
                YType result_type = TYPE_ERROR;
                if (strcmp(name, "http.stream_open") == 0) { expected = 4U; result_type = TYPE_HTTP_STREAM; }
                else if (strcmp(name, "http.stream_read") == 0) { expected = 2U; result_type = TYPE_OWNED_STRING; }
                else if (strcmp(name, "http.stream_read_buffer") == 0) { expected = 3U; result_type = TYPE_INT; }
                else if (strcmp(name, "http.stream_wait_headers") == 0) { expected = 1U; result_type = TYPE_BOOL; }
                else if (strcmp(name, "http.stream_done") == 0) { expected = 1U; result_type = TYPE_BOOL; }
                else if (strcmp(name, "http.stream_status") == 0) { expected = 1U; result_type = TYPE_INT; }
                else if (strcmp(name, "http.stream_headers") == 0 || strcmp(name, "http.stream_error") == 0) { expected = 1U; result_type = TYPE_STRING; }
                else if (strcmp(name, "http.stream_close") == 0) { expected = 1U; result_type = TYPE_VOID; }
                else {
                    diagnostic(c, expr->token, "error", "E2150",
                               "Unknown HTTP streaming function.",
                               "Use stream_open, stream_read, stream_read_buffer, stream_wait_headers, stream_done, stream_status, stream_headers, stream_error, or stream_close.");
                    for (size_t i = 0; i < expr->as.call.count; i++) (void)check_expr(checker, expr->as.call.args[i]);
                    expr->type = TYPE_ERROR;
                    return expr->type;
                }
                if (expr->as.call.count != expected) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion), "%s expects %zu argument(s), but received %zu.", name, expected, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2088", "Incorrect number of HTTP streaming arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType arg_type = check_expr(checker, expr->as.call.args[i]);
                    bool valid = arg_type == TYPE_ERROR;
                    if (strcmp(name, "http.stream_open") == 0) valid = valid || is_string_type(arg_type);
                    else if (strcmp(name, "http.stream_read") == 0)
                        valid = valid || (i == 0U ? arg_type == TYPE_HTTP_STREAM : arg_type == TYPE_INT);
                    else if (strcmp(name, "http.stream_read_buffer") == 0)
                        valid = valid || (i == 0U ? arg_type == TYPE_HTTP_STREAM : arg_type == TYPE_INT);
                    else valid = valid || arg_type == TYPE_HTTP_STREAM;
                    if (!valid) {
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2151",
                                   "Invalid argument type for HTTP streaming function.",
                                   strcmp(name, "http.stream_open") == 0
                                     ? "stream_open expects string arguments."
                                     : (strcmp(name, "http.stream_read") == 0
                                         ? "stream_read expects an http_stream and an int byte limit."
                                         : (strcmp(name, "http.stream_read_buffer") == 0
                                             ? "stream_read_buffer expects an http_stream, a byte-buffer handle, and an int byte limit."
                                             : "This function expects an http_stream handle.")));
                    }
                }
                expr->type = result_type;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "http.cancel") == 0) {
                c->uses_http = true;
                if (expr->as.call.count != 1U) {
                    diagnostic(c, expr->token, "error", "E2124",
                               "http.cancel expects exactly one task handle.",
                               "Pass an http_task returned by http.request_async(...).");
                    for (size_t i = 0; i < expr->as.call.count; i++) (void)check_expr(checker, expr->as.call.args[i]);
                } else {
                    YType handle_type = check_expr(checker, expr->as.call.args[0]);
                    if (handle_type != TYPE_HTTP_TASK && handle_type != TYPE_ERROR) {
                        diagnostic(c, expr->as.call.args[0]->token, "error", "E2125",
                                   "http.cancel requires an http_task handle.",
                                   "Pass the value returned by http.request_async(...).");
                    }
                }
                expr->type = TYPE_BOOL;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "i8") == 0 ||
                strcmp(expr->as.call.name, "i16") == 0 ||
                strcmp(expr->as.call.name, "i32") == 0 ||
                strcmp(expr->as.call.name, "i64") == 0 ||
                strcmp(expr->as.call.name, "u8") == 0 ||
                strcmp(expr->as.call.name, "u16") == 0 ||
                strcmp(expr->as.call.name, "u32") == 0 ||
                strcmp(expr->as.call.name, "u64") == 0 ||
                strcmp(expr->as.call.name, "byte") == 0) {
                YType target =
                    strcmp(expr->as.call.name, "i8") == 0 ? TYPE_I8 :
                    strcmp(expr->as.call.name, "i16") == 0 ? TYPE_I16 :
                    strcmp(expr->as.call.name, "i32") == 0 ? TYPE_I32 :
                    strcmp(expr->as.call.name, "i64") == 0 ? TYPE_I64 :
                    strcmp(expr->as.call.name, "u8") == 0 ? TYPE_U8 :
                    strcmp(expr->as.call.name, "u16") == 0 ? TYPE_U16 :
                    strcmp(expr->as.call.name, "u32") == 0 ? TYPE_U32 :
                    strcmp(expr->as.call.name, "u64") == 0 ? TYPE_U64 :
                    TYPE_BYTE;
                if (expr->as.call.count != 1U) {
                    char message[160];
                    (void)snprintf(message, sizeof(message),
                        "%s() expects exactly one integer argument.", expr->as.call.name);
                    diagnostic(c, expr->token, "error", "E2134",
                               message,
                               "Use an explicit fixed-width conversion.");
                    expr->type = target;
                    return expr->type;
                }
                YType input = check_expr(checker, expr->as.call.args[0]);
                if (input != TYPE_INT && !is_fixed_integer_type(input) &&
                    input != TYPE_ERROR) {
                    diagnostic(c, expr->as.call.args[0]->token, "error", "E2134",
                               "Fixed-width constructors require an integer argument.",
                               "Convert int or another fixed-width integer explicitly; conversions are checked at runtime.");
                }
                expr->type = target;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "byte") == 0) {
                if (expr->as.call.count != 1U) {
                    diagnostic(c, expr->token, "error", "E2134",
                               "byte() expects exactly one integer argument.",
                               "Use byte(value) to perform a checked conversion from 0 through 255.");
                }
                YType input = expr->as.call.count ? check_expr(checker, expr->as.call.args[0]) : TYPE_ERROR;
                for (size_t i = 1; i < expr->as.call.count; i++) (void)check_expr(checker, expr->as.call.args[i]);
                if (input != TYPE_INT && input != TYPE_ERROR)
                    diagnostic(c, expr->token, "error", "E2134",
                               "byte() expects an int argument.",
                               "Convert the integer explicitly before constructing a byte.");
                expr->type = TYPE_BYTE;
                return expr->type;
            }
            if (strcmp(expr->as.call.name, "io.read_bytes") == 0 ||
                strcmp(expr->as.call.name, "io.write_bytes") == 0 ||
                strcmp(expr->as.call.name, "io.stream_read") == 0 ||
                strcmp(expr->as.call.name, "io.stream_write") == 0) {
                c->uses_binary = true;
                bool stream = strncmp(expr->as.call.name, "io.stream_", 10U) == 0;
                size_t expected = stream ? 2U : 3U;
                if (expr->as.call.count != expected)
                    diagnostic(c, expr->token, "error", "E2088",
                               "Binary buffer function received the wrong number of arguments.",
                               stream ? "Use io.stream_read(handle, bytes) or io.stream_write(handle, bytes)." :
                                        "Use io.read_bytes(path, offset, bytes) or io.write_bytes(path, offset, bytes).");
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    Expr *arg = expr->as.call.args[i];
                    if (i == (stream ? 1U : 2U)) {
                        bool previous = checker->allow_array_name;
                        checker->allow_array_name = true;
                        (void)check_expr(checker, arg);
                        checker->allow_array_name = previous;
                        VarDecl *array = arg->kind == EXPR_NAME ? arg->as.name.variable : NULL;
                        if (!array || !array->is_array || array->type != TYPE_BYTE)
                            diagnostic(c, arg->token, "error", "E2135",
                                       "Binary buffer operations require a byte array variable.",
                                       "Declare a buffer such as let byte data[] = [byte(0), byte(255)];");
                    } else {
                        YType actual = check_expr(checker, arg);
                        YType wanted = (i == 0U) ? (stream ? TYPE_INT : TYPE_STRING) : TYPE_INT;
                        if (actual != wanted && actual != TYPE_ERROR &&
                            !(wanted == TYPE_STRING && is_string_type(actual)))
                            diagnostic(c, arg->token, "error", "E2133",
                                       "Binary buffer argument type mismatch.",
                                       stream ? "The stream handle must be int." : "Pass a path string and integer byte offset.");
                    }
                }
                expr->type = TYPE_INT;
                return expr->type;
            }
            const BinaryBuiltin *binary_builtin = find_binary_builtin(expr->as.call.name);
            if (binary_builtin) {
                c->uses_binary = true;
                if (expr->as.call.count != binary_builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        binary_builtin->name, binary_builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2088",
                               "Incorrect number of binary I/O arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType actual = check_expr(checker, expr->as.call.args[i]);
                    YType expected = i < binary_builtin->arity ? binary_builtin->args[i] : TYPE_ERROR;
                    if (actual == TYPE_OWNED_STRING &&
                        is_owned_temporary_expression(expr->as.call.args[i]) &&
                        expected == TYPE_STRING) diagnose_lost_owned_temporary(c, expr->as.call.args[i]);
                    if (actual != TYPE_ERROR && i < binary_builtin->arity &&
                        actual != expected && !(expected == TYPE_STRING && is_string_type(actual))) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of %s expects %s, but received %s.",
                            i + 1, binary_builtin->name, semantic_type_name(c, expected),
                            semantic_type_name(c, actual));
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2133",
                                   "Binary I/O argument type mismatch.", suggestion);
                    }
                }
                expr->type = binary_builtin->result;
                return expr->type;
            }
            const JsonBuiltin *json_builtin = find_json_builtin(expr->as.call.name);
            if (json_builtin) {
                c->uses_json = true;
                if (expr->as.call.count != json_builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion,sizeof(suggestion),"%s expects %zu argument(s), but received %zu.",
                        json_builtin->name,json_builtin->arity,expr->as.call.count);
                    diagnostic(c,expr->token,"error","E2150","Incorrect number of JSON arguments.",suggestion);
                }
                for(size_t i=0;i<expr->as.call.count;i++) {
                    YType actual=check_expr(checker,expr->as.call.args[i]);
                    YType expected=i<json_builtin->arity?json_builtin->args[i]:TYPE_ERROR;
                    bool okay=expected==TYPE_STRING?is_string_type(actual):actual==expected;
                    if(actual!=TYPE_ERROR && !okay) {
                        char suggestion[256];
                        (void)snprintf(suggestion,sizeof(suggestion),"Argument %zu of %s expects %s, but received %s.",
                            i+1U,json_builtin->name,semantic_type_name(c,expected),semantic_type_name(c,actual));
                        diagnostic(c,expr->as.call.args[i]->token,"error","E2151","JSON argument type mismatch.",suggestion);
                    }
                    if(actual==TYPE_OWNED_STRING && is_owned_temporary_expression(expr->as.call.args[i]))
                        diagnose_lost_owned_temporary(c,expr->as.call.args[i]);
                }
                expr->type=json_builtin->result;
                return expr->type;
            }
            const StringBuiltin *string_builtin = find_string_builtin(expr->as.call.name);
            if (string_builtin) {
                if (strncmp(string_builtin->name, "http.", 5U) == 0) {
                    c->uses_http = true;
                }
                bool optional_terminal_prompt =
                    strncmp(string_builtin->name, "terminal.read_", 14U) == 0 &&
                    (strcmp(string_builtin->name, "terminal.read_line") == 0 ||
                     strcmp(string_builtin->name, "terminal.read_int") == 0 ||
                     strcmp(string_builtin->name, "terminal.read_float") == 0 ||
                     strcmp(string_builtin->name, "terminal.read_bool") == 0);
                bool valid_arity = optional_terminal_prompt
                    ? (expr->as.call.count == 0U || expr->as.call.count == 1U)
                    : expr->as.call.count == string_builtin->arity;
                if (!valid_arity) {
                    char suggestion[256];
                    if (optional_terminal_prompt) {
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "%s accepts zero arguments or one optional prompt, but received %zu.",
                            string_builtin->name, expr->as.call.count);
                    } else {
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "%s expects %zu argument(s), but received %zu.",
                            string_builtin->name, string_builtin->arity,
                            expr->as.call.count);
                    }
                    diagnostic(c, expr->token, "error", "E2088",
                               "Incorrect number of standard-library arguments.", suggestion);
                }
                bool string_line_at = strcmp(string_builtin->name, "string.line_at") == 0;
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType arg_type = check_expr(checker, expr->as.call.args[i]);
                    if (arg_type == TYPE_OWNED_STRING &&
                        is_owned_temporary_expression(expr->as.call.args[i])) {
                        diagnose_lost_owned_temporary(c, expr->as.call.args[i]);
                    }
                    if (arg_type == TYPE_ERROR) continue;
                    if (string_line_at && i == 1U) {
                        if (arg_type != TYPE_INT) {
                            diagnostic(c, expr->as.call.args[i]->token, "error", "E2042",
                                       "string.line_at index must be an int.",
                                       "Pass a zero-based int line index.");
                        }
                    } else if (!is_string_type(arg_type)) {
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2044",
                                   "This standard-library function requires string arguments.",
                                   "Pass string values or string literals.");
                    }
                }
                expr->type = string_builtin->result;
                return expr->type;
            }
            const RandomBuiltin *random_builtin = find_random_builtin(expr->as.call.name);
            if (random_builtin) {
                if (expr->as.call.count != random_builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        random_builtin->name, random_builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2100",
                               "Incorrect number of random function arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType arg_type = check_expr(checker, expr->as.call.args[i]);
                    if (arg_type != TYPE_ERROR && arg_type != random_builtin->argument) {
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2101",
                                   "This random function requires integer arguments.",
                                   "Pass int values or integer literals.");
                    }
                }
                expr->type = random_builtin->result;
                return expr->type;
            }
            const MathBuiltin *math_builtin = find_math_builtin(expr->as.call.name);
            if (math_builtin) {
                if (expr->as.call.count != math_builtin->arity) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "%s expects %zu argument(s), but received %zu.",
                        math_builtin->name, math_builtin->arity, expr->as.call.count);
                    diagnostic(c, expr->token, "error", "E2097",
                               "Incorrect number of math function arguments.", suggestion);
                }
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    YType arg_type = check_expr(checker, expr->as.call.args[i]);
                    if (arg_type != TYPE_ERROR && arg_type != TYPE_FLOAT) {
                        diagnostic(c, expr->as.call.args[i]->token, "error", "E2098",
                                   "Math functions require float arguments.",
                                   "Use a float value, for example math.sqrt(9.0). YLang does not implicitly convert int to float.");
                    }
                }
                expr->type = TYPE_FLOAT;
                return expr->type;
            }
            Function *function = resolve_function(checker, expr->as.call.name);
            if (!function) {
                const char *near = nearest_function(checker, expr->as.call.name);
                if (edit_distance(expr->as.call.name, "print") <= 2) {
                    diagnostic(c, expr->token, "error", "E2040",
                               "Unknown function name; 'print' is a built-in statement, not a function.",
                               "Did you mean 'print(value);'? Use print as a statement.");
                } else if (near) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                                   "Did you mean function '%s'?", near);
                    diagnostic(c, expr->token, "error", "E2040",
                               "Call to an unknown function.", suggestion);
                } else {
                    diagnostic(c, expr->token, "error", "E2040",
                               "Call to an unknown function.",
                               "Define the function with the 'function' keyword.");
                }
                for (size_t i = 0; i < expr->as.call.count; i++)
                    (void)check_expr(checker, expr->as.call.args[i]);
                expr->type = TYPE_ERROR;
                return expr->type;
            }
            expr->as.call.function = function;
            if (expr->as.call.count != function->param_count) {
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                               "Function '%s' expects %zu argument(s), but received %zu.",
                               function->name, function->param_count, expr->as.call.count);
                diagnostic(c, expr->token, "error", "E2041",
                           "Incorrect number of function arguments.", suggestion);
            }
            size_t shared = expr->as.call.count < function->param_count ?
                            expr->as.call.count : function->param_count;
            for (size_t i = 0; i < expr->as.call.count; i++) {
                Expr *arg = expr->as.call.args[i];
                bool array_parameter = i < shared && function->params[i]->is_array;
                bool previous_allow_array = checker->allow_array_name;
                bool previous_allow_borrow = checker->allow_borrow_expression;
                checker->allow_array_name = array_parameter;
                checker->allow_borrow_expression =
                    i < shared &&
                    ylang_type_reference_element(c, function->params[i]->type) != TYPE_ERROR &&
                    arg->kind == EXPR_UNARY &&
                    arg->as.unary.op.type == TOKEN_AMPERSAND;
                if (checker->allow_borrow_expression && arg->is_mutable_borrow &&
                    !ylang_type_reference_is_mutable(c, function->params[i]->type)) {
                    Expr *root = arg->as.unary.right;
                    while (root && (root->kind == EXPR_MEMBER ||
                                    root->kind == EXPR_INDEX)) {
                        root = root->kind == EXPR_MEMBER ?
                            root->as.member.target : root->as.index.target;
                    }
                    VarDecl *borrowed_place = root && root->kind == EXPR_NAME ?
                        scope_lookup(checker->scope, root->as.name.name) :
                        sema_place_root_variable(arg->as.unary.right);
                    if (borrowed_place && !borrowed_place->is_const) {
                        /* The callee only receives shared access, so downgrade
                           a mutable place borrow before registering its lifetime. */
                        arg->is_mutable_borrow = false;
                    }
                }
                YType arg_type = check_expr(checker, arg);
                checker->allow_array_name = previous_allow_array;
                checker->allow_borrow_expression = previous_allow_borrow;
                if (i < shared && arg->is_borrowed_value &&
                    ylang_type_contains_owned_storage(c, function->params[i]->type)) {
                    diagnostic(c, arg->token, "error", "E2210",
                               "Cannot pass a borrowed reference value to an owning parameter.",
                               "Pass the reference to a '&T' parameter, or explicitly clone the value before transferring ownership.");
                }
                if (i >= shared || arg_type == TYPE_ERROR) continue;
                VarDecl *param = function->params[i];
                YType current_referent = ylang_type_reference_element(c, arg_type);
                if (current_referent != TYPE_ERROR) {
                    VarDecl *current_binding =
                        arg->kind == EXPR_UNARY &&
                        arg->as.unary.op.type == TOKEN_AMPERSAND ?
                            arg->borrowed_owner :
                        arg->kind == EXPR_NAME ? arg->as.name.variable : NULL;
                    VarDecl *current_owner = current_binding && current_binding->borrowed_from ?
                        current_binding->borrowed_from : current_binding;
                    bool current_exclusive =
                        ylang_type_reference_is_mutable(c, param->type);
                    for (size_t previous = 0; previous < i; previous++) {
                        Expr *previous_arg = expr->as.call.args[previous];
                        YType previous_type = previous_arg ? previous_arg->type : TYPE_ERROR;
                        YType previous_referent =
                            ylang_type_reference_element(c, previous_type);
                        if (previous_referent == TYPE_ERROR) continue;
                        VarDecl *previous_binding =
                            previous_arg->kind == EXPR_UNARY &&
                            previous_arg->as.unary.op.type == TOKEN_AMPERSAND ?
                                previous_arg->borrowed_owner :
                            previous_arg->kind == EXPR_NAME ?
                                previous_arg->as.name.variable : NULL;
                        VarDecl *previous_owner = previous_binding && previous_binding->borrowed_from ?
                            previous_binding->borrowed_from : previous_binding;
                        bool previous_exclusive =
                            ylang_type_reference_is_mutable(c,
                                function->params[previous]->type);
                        if (current_owner && current_owner == previous_owner &&
                            (current_exclusive || previous_exclusive)) {
                            diagnostic(c, arg->token, "error", "E2206",
                                       "A function call cannot receive overlapping exclusive references.",
                                       "Pass at most one '&mut' reference to a given owner in the same call.");
                        }
                    }
                }
                if (is_reference_compatible(c, param->type, arg_type)) {
                    /* A synchronous call may temporarily view an exclusive
                       reference as shared; the caller retains its binding. */
                    arg_type = param->type;
                    arg->type = param->type;
                } else if (arg_type == TYPE_NULL && is_raw_pointer_type(c, param->type)) {
                    arg_type = param->type;
                    arg->type = param->type;
                } else if (is_pointer_compatible(c, param->type, arg_type) &&
                           param->type != arg_type) {
                    arg_type = param->type;
                    arg->type = param->type;
                }
                if (is_fixed_integer_type(param->type) &&
                    (arg->kind == EXPR_INT || arg->kind == EXPR_UNARY) &&
                    fit_fixed_integer_literal(c, arg, param->type)) {
                    arg_type = param->type;
                }
                if (param->is_array) {
                    if (arg->kind != EXPR_NAME || !arg->as.name.variable ||
                        !arg->as.name.variable->is_array) {
                        diagnostic(c, arg->token, "error", "E2094",
                                   "This parameter expects an array argument.",
                                   "Pass a declared array variable, for example sum(values).");
                    } else if (arg->as.name.variable->type != param->type) {
                        diagnostic(c, arg->token, "error", "E2099",
                                   "Function array element type mismatch.",
                                   "Pass an array whose element type matches the parameter declaration.");
                    }
                } else if (ylang_type_is_dynamic_array(c, param->type)) {
                    if (arg_type != param->type) {
                        diagnostic(c, arg->token, "error", "E2177",
                                   "Function parameter expects Array<int>.",
                                   "Pass an Array<int> value.");
                    } else if (arg->kind == EXPR_NAME) {
                        diagnostic(c, arg->token, "error", "E2177",
                                   "Passing an Array<int> variable copies ownership.",
                                   "Transfer the array explicitly with move(name).");
                    }
                } else if (param->type == TYPE_OWNED_STRING &&
                           arg_type == TYPE_OWNED_STRING && arg->kind == EXPR_NAME) {
                    diagnostic(c, arg->token, "error", "E2115",
                               "Passing an owned_string variable copies ownership.",
                               "Transfer it explicitly with move(name), or create a new owned string with string.own(...).");
                } else if (ylang_type_is_struct(c, param->type) &&
                           ylang_type_contains_owned_storage(c, param->type) &&
                           arg_type == param->type && arg->kind == EXPR_NAME) {
                    diagnostic(c, arg->token, "error", "E2115",
                               "Passing an owning struct variable copies ownership.",
                               "Transfer it explicitly with move(name), or pass a fresh struct constructor.");
                } else if (param->type == TYPE_BORROWED_STRING) {
                    if (!is_string_type(arg_type)) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of '%s' expects a string view, but received %s.",
                            i + 1, function->name, semantic_type_name(c, arg_type));
                        diagnostic(c, arg->token, "error", "E2042",
                                   "Function argument type mismatch.", suggestion);
                    } else if (arg_type == TYPE_OWNED_STRING &&
                               is_owned_temporary_expression(arg)) {
                        diagnose_lost_owned_temporary(c, arg);
                    }
                } else if (param->type == TYPE_STRING) {
                    if (arg_type != TYPE_STRING) {
                        char suggestion[256];
                        (void)snprintf(suggestion, sizeof(suggestion),
                            "Argument %zu of '%s' expects legacy string, but received %s.",
                            i + 1, function->name, semantic_type_name(c, arg_type));
                        diagnostic(c, arg->token, "error", "E2042",
                                   "Function argument type mismatch.", suggestion);
                    }
                } else if (arg_type != param->type) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "Argument %zu of '%s' expects %s, but received %s.",
                        i + 1, function->name, semantic_type_name(c, param->type),
                        semantic_type_name(c, arg_type));
                    diagnostic(c, arg->token, "error", "E2042",
                               "Function argument type mismatch.", suggestion);
                }
            }
            for (size_t i = 0; i < expr->as.call.count; i++) {
                Expr *argument = expr->as.call.args[i];
                if (!argument || argument->kind != EXPR_UNARY ||
                    argument->as.unary.op.type != TOKEN_AMPERSAND ||
                    !argument->borrow_acquired || !argument->borrowed_owner) continue;
                VarDecl *owner = argument->borrowed_owner;
                if (argument->is_mutable_borrow) {
                    owner->mutably_borrowed = false;
                } else if (owner->shared_borrows > 0U) {
                    owner->shared_borrows--;
                }
                argument->borrow_acquired = false;
                argument->borrowed_owner = NULL;
            }
            expr->type = function->return_type;
            return expr->type;
        }
    }
    expr->type = TYPE_ERROR;
    return expr->type;
}

static bool stmt_ends_current_block(Stmt *stmt);

static bool stmt_can_fallthrough(Stmt *stmt)
{
    if (!stmt) return true;
    switch (stmt->kind) {
        case STMT_RETURN:
        case STMT_CONTINUE:
            /* continue leaves the switch arm toward the enclosing loop; it
               cannot reach the statement immediately after the switch. */
            return false;
        case STMT_BLOCK:
            for (size_t i = 0; i < stmt->as.block.count; i++) {
                Stmt *item = stmt->as.block.items[i];
                if (!stmt_can_fallthrough(item)) return false;
                if (stmt_ends_current_block(item)) return true;
            }
            return true;
        case STMT_IF:
            if (!stmt->as.if_stmt.else_branch) return true;
            return stmt_can_fallthrough(stmt->as.if_stmt.then_branch) ||
                   stmt_can_fallthrough(stmt->as.if_stmt.else_branch);
        case STMT_MATCH:
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
                if (stmt_can_fallthrough(stmt->as.match_stmt.arms[i]->body)) return true;
            }
            return stmt->as.match_stmt.arm_count == 0;
        case STMT_SWITCH: {
            bool has_default = false;
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
                SwitchArm *arm = stmt->as.switch_stmt.arms[i];
                if (arm->is_default) has_default = true;
                if (stmt_can_fallthrough(arm->body)) return true;
            }
            /* Without default, the unmatched selector path reaches the next
               statement even when every explicit arm returns. */
            return !has_default;
        }
        default:
            return true;
    }
}

/* break and continue end the current lexical block even though their
   ownership state must still be considered by the enclosing loop. */
static bool stmt_ends_current_block(Stmt *stmt)
{
    if (!stmt) return false;
    switch (stmt->kind) {
        case STMT_RETURN:
        case STMT_BREAK:
        case STMT_CONTINUE:
            return true;
        case STMT_BLOCK:
            for (size_t i = 0; i < stmt->as.block.count; i++) {
                Stmt *item = stmt->as.block.items[i];
                if (stmt_ends_current_block(item) ||
                    !stmt_can_fallthrough(item)) return true;
            }
            return false;
        case STMT_IF:
            return stmt->as.if_stmt.else_branch &&
                   stmt_ends_current_block(stmt->as.if_stmt.then_branch) &&
                   stmt_ends_current_block(stmt->as.if_stmt.else_branch);
        case STMT_MATCH:
            if (stmt->as.match_stmt.arm_count == 0) return false;
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
                if (!stmt_ends_current_block(stmt->as.match_stmt.arms[i]->body))
                    return false;
            }
            return true;
        case STMT_SWITCH:
            /* A switch ends the surrounding block only when every selector
               path is known not to reach the statement after it. */
            return !stmt_can_fallthrough(stmt);
        default:
            return false;
    }
}

/* A continue path does not fall through its lexical block, but it does
   reach the enclosing loop's condition/increment. Include its ownership state
   when joining the loop exit; do not confuse it with a return-only body. */
static bool stmt_contains_loop_continue(Stmt *stmt)
{
    if (!stmt) return false;
    switch (stmt->kind) {
        case STMT_CONTINUE:
            return true;
        case STMT_BLOCK:
            for (size_t i = 0; i < stmt->as.block.count; i++) {
                Stmt *item = stmt->as.block.items[i];
                if (stmt_contains_loop_continue(item)) return true;
                if (stmt_ends_current_block(item) ||
                    !stmt_can_fallthrough(item)) return false;
            }
            return false;
        case STMT_IF:
            return stmt_contains_loop_continue(stmt->as.if_stmt.then_branch) ||
                   stmt_contains_loop_continue(stmt->as.if_stmt.else_branch);
        case STMT_MATCH:
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
                if (stmt_contains_loop_continue(stmt->as.match_stmt.arms[i]->body))
                    return true;
            }
            return false;
        case STMT_SWITCH:
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
                if (stmt_contains_loop_continue(stmt->as.switch_stmt.arms[i]->body))
                    return true;
            }
            return false;
        /* A continue inside a nested loop targets that nested loop. */
        case STMT_LOOP:
        case STMT_WHILE:
        case STMT_FOR:
            return false;
        default:
            return false;
    }
}

static bool stmt_guarantees_return(Stmt *stmt)
{
    if (!stmt) return false;
    if (stmt->kind == STMT_RETURN) return true;
    if (stmt->kind == STMT_BLOCK) {
        for (size_t i = 0; i < stmt->as.block.count; i++) {
            Stmt *item = stmt->as.block.items[i];
            if (stmt_guarantees_return(item)) return true;
            /* Do not count returns after break/continue or another
               terminating statement: those statements are unreachable. */
            if (stmt_ends_current_block(item) || !stmt_can_fallthrough(item))
                return false;
        }
    }
    if (stmt->kind == STMT_IF) {
        return stmt->as.if_stmt.else_branch &&
               stmt_guarantees_return(stmt->as.if_stmt.then_branch) &&
               stmt_guarantees_return(stmt->as.if_stmt.else_branch);
    }
    if (stmt->kind == STMT_MATCH) {
        if (stmt->as.match_stmt.arm_count == 0) return false;
        for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
            if (!stmt_guarantees_return(stmt->as.match_stmt.arms[i]->body)) return false;
        }
        return true;
    }
    if (stmt->kind == STMT_SWITCH) {
        bool has_default = false;
        if (stmt->as.switch_stmt.arm_count == 0) return false;
        for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
            SwitchArm *arm = stmt->as.switch_stmt.arms[i];
            if (arm->is_default) has_default = true;
            if (!stmt_guarantees_return(arm->body)) return false;
        }
        return has_default;
    }
    return false;
}

static bool constant_integer_value(Expr *expr, int64_t *value)
{
    if (!expr || !value) return false;
    if (expr->kind == EXPR_ENUM_VALUE && expr->as.enum_value.variant) {
        *value = expr->as.enum_value.variant->value;
        return true;
    }
    if (expr->kind == EXPR_INT) {
        char *literal = malloc(expr->token.length + 1U);
        if (!literal) return false;
        memcpy(literal, expr->token.start, expr->token.length);
        literal[expr->token.length] = '\0';
        errno = 0;
        char *end = NULL;
        long long parsed = strtoll(literal, &end,
            literal[0] == '0' && (literal[1] == 'x' || literal[1] == 'X') ? 16 : 10);
        bool valid = errno == 0 && end && *end == '\0';
        free(literal);
        if (!valid) return false;
        *value = (int64_t)parsed;
        return true;
    }
    if (expr->kind == EXPR_UNARY) {
        int64_t operand = 0;
        TokenType op = expr->as.unary.op.type;
        Expr *right = expr->as.unary.right;
        if (op == TOKEN_MINUS && right && right->kind == EXPR_INT) {
            char *literal = malloc(right->token.length + 1U);
            if (!literal) return false;
            memcpy(literal, right->token.start, right->token.length);
            literal[right->token.length] = '\0';
            errno = 0;
            char *end = NULL;
            unsigned long long magnitude = strtoull(literal, &end,
                literal[0] == '0' && (literal[1] == 'x' || literal[1] == 'X') ? 16 : 10);
            bool valid = errno == 0 && end && *end == '\0' &&
                         magnitude <= (unsigned long long)INT64_MAX + 1ULL;
            free(literal);
            if (!valid) return false;
            *value = magnitude == (unsigned long long)INT64_MAX + 1ULL
                ? INT64_MIN : -(int64_t)magnitude;
            return true;
        }
        if (!constant_integer_value(right, &operand)) return false;
        if (op == TOKEN_MINUS) {
            if (operand == INT64_MIN) return false;
            *value = -operand;
            return true;
        }
        if (op == TOKEN_TILDE) {
            *value = ~operand;
            return true;
        }
        return false;
    }
    if (expr->kind == EXPR_BINARY) {
        int64_t left = 0, right = 0, result = 0;
        if (!constant_integer_value(expr->as.binary.left, &left) ||
            !constant_integer_value(expr->as.binary.right, &right)) return false;
        switch (expr->as.binary.op.type) {
            case TOKEN_PLUS:
                if (__builtin_add_overflow(left, right, &result)) return false;
                break;
            case TOKEN_MINUS:
                if (__builtin_sub_overflow(left, right, &result)) return false;
                break;
            case TOKEN_STAR:
                if (__builtin_mul_overflow(left, right, &result)) return false;
                break;
            case TOKEN_SLASH:
                if (right == 0 || (left == INT64_MIN && right == -1)) return false;
                result = left / right;
                break;
            case TOKEN_PERCENT:
                if (right == 0) return false;
                result = left == INT64_MIN && right == -1 ? 0 : left % right;
                break;
            case TOKEN_AMPERSAND: result = left & right; break;
            case TOKEN_PIPE: result = left | right; break;
            case TOKEN_CARET: result = left ^ right; break;
            case TOKEN_SHIFT_LEFT: {
                if (right < 0 || right >= 64) return false;
                uint64_t bits = (uint64_t)left << (unsigned)right;
                memcpy(&result, &bits, sizeof(result));
                break;
            }
            case TOKEN_SHIFT_RIGHT: {
                if (right < 0 || right >= 64) return false;
                if (right == 0) result = left;
                else {
                    uint64_t bits = (uint64_t)left;
                    uint64_t shifted = bits >> (unsigned)right;
                    if (left < 0) shifted |= UINT64_MAX << (64U - (unsigned)right);
                    memcpy(&result, &shifted, sizeof(result));
                }
                break;
            }
            default: return false;
        }
        *value = result;
        return true;
    }
    return false;
}

static bool global_initializer_is_constant(Expr *expr)
{
    if (!expr) return true;
    switch (expr->kind) {
        case EXPR_INT: case EXPR_FLOAT: case EXPR_BOOL: case EXPR_NULL: case EXPR_CHAR: case EXPR_STRING:
        case EXPR_ENUM_VALUE:
            return true;
        case EXPR_ARRAY:
            for (size_t i = 0; i < expr->as.array.count; i++) {
                if (!global_initializer_is_constant(expr->as.array.items[i])) return false;
            }
            return true;
        case EXPR_TUPLE:
            for (size_t i = 0; i < expr->as.tuple.count; i++) {
                if (!global_initializer_is_constant(expr->as.tuple.items[i])) return false;
            }
            return true;
        case EXPR_UNARY:
            return (expr->as.unary.op.type == TOKEN_MINUS ||
                    expr->as.unary.op.type == TOKEN_NOT ||
                    expr->as.unary.op.type == TOKEN_BANG) &&
                   global_initializer_is_constant(expr->as.unary.right);
        case EXPR_BINARY:
            return global_initializer_is_constant(expr->as.binary.left) &&
                   global_initializer_is_constant(expr->as.binary.right);
        default: return false;
    }
}

static bool fit_fixed_integer_literal(Compiler *c, Expr *expr, YType target)
{
    if (!expr || !is_fixed_integer_type(target)) return true;

    Expr *literal = expr;
    bool negative = false;
    if (literal->kind == EXPR_UNARY &&
        literal->as.unary.op.type == TOKEN_MINUS &&
        literal->as.unary.right &&
        literal->as.unary.right->kind == EXPR_INT) {
        negative = true;
        literal = literal->as.unary.right;
    } else if (literal->kind != EXPR_INT) {
        return false;
    }

    char *text = token_copy(c, literal->token);
    errno = 0;
    char *end = NULL;
    int base = text[0] == '0' &&
               (text[1] == 'x' || text[1] == 'X') ? 16 : 10;
    unsigned long long magnitude = strtoull(text, &end, base);
    if (errno == ERANGE || !end || *end != '\0') {
        diagnostic(c, expr->token, "error", "E2010",
                   "Fixed-width integer literal is out of range.",
                   "Use a value within the destination type's signed or unsigned range.");
        expr->type = TYPE_ERROR;
        return false;
    }
    if (is_unsigned_fixed_integer_type(target) && negative) {
        diagnostic(c, expr->token, "error", "E2010",
                   "A negative literal cannot initialize an unsigned fixed-width integer.",
                   "Use a non-negative value or an explicitly signed type.");
        expr->type = TYPE_ERROR;
        return false;
    }

    bool in_range = true;
    switch (target) {
        case TYPE_BYTE:
        case TYPE_U8: in_range = magnitude <= 255ULL; break;
        case TYPE_I8: in_range = negative ? magnitude <= 128ULL : magnitude <= 127ULL; break;
        case TYPE_U16: in_range = magnitude <= 65535ULL; break;
        case TYPE_I16: in_range = negative ? magnitude <= 32768ULL : magnitude <= 32767ULL; break;
        case TYPE_U32: in_range = magnitude <= 4294967295ULL; break;
        case TYPE_I32: in_range = negative ? magnitude <= 2147483648ULL : magnitude <= 2147483647ULL; break;
        case TYPE_U64: in_range = magnitude <= UINT64_MAX; break;
        case TYPE_I64: in_range = negative ? magnitude <= (unsigned long long)INT64_MAX + 1ULL
                                            : magnitude <= (unsigned long long)INT64_MAX; break;
        default: in_range = true; break;
    }
    if (!in_range) {
        diagnostic(c, expr->token, "error", "E2010",
                   "Fixed-width integer literal is out of range.",
                   "Use a value within the destination type's signed or unsigned range.");
        expr->type = TYPE_ERROR;
        return false;
    }
    expr->type = target;
    if (negative && expr->kind == EXPR_UNARY &&
        expr->as.unary.right && expr->as.unary.right->kind == EXPR_INT) {
        expr->as.unary.right->type = target;
    }
    return true;
}

static void check_stmt(Checker *checker, Stmt *stmt)
{
    if (!stmt) return;
    Compiler *c = checker->compiler;
    switch (stmt->kind) {
        case STMT_BLOCK: {
            Scope *outer = checker->scope;
            checker->scope = scope_new(c, outer);
            bool unreachable = false;
            bool *reachable_initialized = NULL;
            bool *reachable_moved = NULL;
            size_t reachable_var_count = 0;
            for (size_t i = 0; i < stmt->as.block.count; i++) {
                check_stmt(checker, stmt->as.block.items[i]);
                if (!unreachable &&
                    stmt_ends_current_block(stmt->as.block.items[i])) {
                    /* Keep checking unreachable source for useful diagnostics,
                       but prevent it from changing the state at the exit. */
                    reachable_var_count = c->all_var_count;
                    reachable_initialized =
                        arena_alloc(&c->arena, reachable_var_count * sizeof(bool));
                    reachable_moved =
                        arena_alloc(&c->arena, reachable_var_count * sizeof(bool));
                    for (size_t j = 0; j < reachable_var_count; j++) {
                        reachable_initialized[j] = c->all_vars[j]->initialized;
                        reachable_moved[j] = c->all_vars[j]->moved;
                    }
                    unreachable = true;
                }
            }
            if (unreachable) {
                for (size_t i = 0; i < reachable_var_count; i++) {
                    c->all_vars[i]->initialized = reachable_initialized[i];
                    c->all_vars[i]->moved = reachable_moved[i];
                }
            }
            scope_release_borrows(checker->scope);
            checker->scope = outer;
            break;
        }
        case STMT_VAR: {
            VarDecl *var = stmt->as.variable;
            if (ylang_type_is_dynamic_array(c, var->type)) c->uses_dynamic_array = true;
            if (var->is_array && ylang_type_is_struct(c, var->type) &&
                ylang_type_contains_owned_storage(c, var->type)) {
                diagnostic(c, var->token, "error", "E2118",
                           "Fixed-size arrays of owning structs are not supported yet.",
                           "Use one owning struct per local binding until array element drop glue is implemented.");
            }
            if (var->is_global &&
                ylang_type_contains_owned_storage(c, var->type)) {
                diagnostic(c, var->token, "error", "E2118",
                           "Global bindings cannot own heap-managed values yet.",
                           "Keep owned strings and owning containers local until module initialization and shutdown cleanup are implemented.");
            }
            if (ylang_type_contains_reference(c, var->type) &&
                !ylang_type_is_reference(c, var->type)) {
                diagnostic(c, var->token, "error", "E2209",
                           "Nested reference storage is not supported.",
                           "Store a direct '&T' or '&mut T' local reference; do not hide references inside containers or aggregates.");
            }
            if (var->is_array &&
                (!var->initializer || var->initializer->kind != EXPR_ARRAY)) {
                diagnostic(c, var->token, "error", "E2038",
                           "Array declarations require an array literal initializer.",
                           "Use syntax such as 'let int values[] = [1, 2, 3];'.");
            } else if (var->is_array && var->has_explicit_array_length &&
                       var->initializer->as.array.count != var->array_length) {
                diagnostic(c, var->token, "error", "E2039",
                           "Fixed-size array length does not match its initializer.",
                           "Provide exactly the number of elements declared in the array type.");
            }
            if (var->is_global &&
                ylang_type_reference_element(c, var->type) != TYPE_ERROR) {
                diagnostic(c, var->token, "error", "E2202",
                           "References cannot be stored in global bindings.",
                           "Keep references local to a function and store an owned value globally.");
            }
            if (var->type == TYPE_VOID) {
                diagnostic(c, var->token, "error", "E2005",
                           "A variable cannot have type void.",
                           "Use a value type such as int, float, bool, char, or string.");
            }
            if (var->initializer) {
                checker->allow_borrow_expression =
                    var->initializer->kind == EXPR_UNARY &&
                    var->initializer->as.unary.op.type == TOKEN_AMPERSAND;
                YType init_type = check_expr(checker, var->initializer);
                checker->allow_borrow_expression = false;
                if (var->initializer->is_borrowed_value &&
                    ylang_type_contains_owned_storage(c, var->type)) {
                    diagnostic(c, var->initializer->token, "error", "E2210",
                               "Cannot initialize an owner from a borrowed reference value.",
                               "Use string.clone/string.own to create a new owned value, or keep using the reference.");
                }
                if (is_fixed_integer_type(var->type) &&
                    var->initializer->kind == EXPR_INT) {
                    if (!fit_fixed_integer_literal(c, var->initializer, var->type)) {
                        init_type = TYPE_ERROR;
                    } else {
                        init_type = var->type;
                    }
                } else if (is_fixed_integer_type(var->type) &&
                           var->initializer->kind == EXPR_UNARY) {
                    if (fit_fixed_integer_literal(c, var->initializer, var->type)) {
                        init_type = var->type;
                    } else {
                        init_type = TYPE_ERROR;
                    }
                } else if (is_fixed_integer_type(var->type) &&
                           var->initializer->kind == EXPR_ARRAY) {
                    for (size_t i = 0; i < var->initializer->as.array.count; i++) {
                        Expr *item = var->initializer->as.array.items[i];
                        YType item_type = check_expr(checker, item);
                        if ((item->kind == EXPR_INT || item->kind == EXPR_UNARY) &&
                            fit_fixed_integer_literal(c, item, var->type)) {
                            item_type = var->type;
                        }
                        if (item_type != TYPE_ERROR && item_type != var->type) {
                            diagnostic(c, item->token, "error", "E2001",
                                       "Fixed-width array element type mismatch.",
                                       "Use elements that match the declared fixed-width element type.");
                        }
                    }
                    init_type = var->type;
                }
                if (init_type == TYPE_NULL && is_raw_pointer_type(c, var->type)) {
                    init_type = var->type;
                    var->initializer->type = var->type;
                } else if (is_pointer_compatible(c, var->type, init_type) &&
                           var->type != init_type) {
                    init_type = var->type;
                    var->initializer->type = var->type;
                } else if (is_reference_compatible(c, var->type, init_type)) {
                    /* A mutable reference can be reborrowed as shared access. */
                    init_type = var->type;
                    var->initializer->type = var->type;
                }
                if (var->is_array && var->type == TYPE_OWNED_STRING &&
                    var->initializer->kind == EXPR_ARRAY) {
                    for (size_t i = 0; i < var->initializer->as.array.count; i++) {
                        Expr *item = var->initializer->as.array.items[i];
                        if (item->is_borrowed_value) {
                            diagnostic(c, item->token, "error", "E2210",
                                       "Cannot initialize an owning array element from a borrowed value.",
                                       "Use string.own(...) to clone text, or move a named owned_string into the array.");
                        } else if (item->type == TYPE_OWNED_STRING &&
                                   item->kind == EXPR_NAME) {
                            diagnostic(c, item->token, "error", "E2115",
                                       "Initializing an owned array element from another variable copies ownership.",
                                       "Use move(name) to transfer the value into the array.");
                        }
                    }
                }
                if (init_type != TYPE_ERROR && init_type != var->type) {
                    char suggestion[256];
                    (void)snprintf(suggestion, sizeof(suggestion),
                        "'%s' has type %s, but its initializer has type %s.",
                        var->name, semantic_type_name(c, var->type), semantic_type_name(c, init_type));
                    diagnostic(c, var->initializer->token, "error", "E2001",
                               "Variable initializer type mismatch.", suggestion);
                }
                if (var->type == TYPE_OWNED_STRING &&
                    var->initializer->kind == EXPR_NAME) {
                    diagnostic(c, var->initializer->token, "error", "E2115",
                               "Initializing an owned_string from another variable copies ownership.",
                               "Use move(name) to transfer ownership, or string.own(value) to clone a string.");
                } else if (ylang_type_is_struct(c, var->type) &&
                           ylang_type_contains_owned_storage(c, var->type) &&
                           var->initializer->kind == EXPR_NAME) {
                    diagnostic(c, var->initializer->token, "error", "E2115",
                               "Initializing an owning struct from another variable copies ownership.",
                               "Use move(name) to transfer the entire struct, or construct a fresh value.");
                }

                if (ylang_type_is_dynamic_array(c, var->type)) {
                    c->uses_dynamic_array = true;
                    if (var->initializer->kind == EXPR_NAME) {
                        diagnostic(c, var->initializer->token, "error", "E2177",
                                   "Initializing Array<int> from another variable copies ownership.",
                                   "Use move(name) to transfer the array into its new owner.");
                    }
                }
                if (var->is_compile_time_const &&
                    !global_initializer_is_constant(var->initializer)) {
                    diagnostic(c, var->token, "error", "E2057",
                               "A const initializer must be a compile-time constant expression.",
                               "Use a literal or another expression supported by compile-time evaluation.");
                }
                var->initialized = true;
                if (ylang_type_is_composite(c, var->type) &&
                    ylang_type_reference_element(c, var->type) != TYPE_ERROR) {
                    Expr *initializer = var->initializer;
                    if (initializer && initializer->kind == EXPR_UNARY &&
                        initializer->as.unary.op.type == TOKEN_AMPERSAND &&
                        initializer->borrow_acquired) {
                        VarDecl *owner = initializer->borrowed_owner;
                        var->borrowed_from = owner;
                        var->is_reference_binding = true;
                        var->is_mutable_reference =
                            initializer->is_mutable_borrow;
                    }
                    else if (initializer && initializer->kind == EXPR_NAME) {
                        VarDecl *source = initializer->as.name.variable;
                        YType source_referent = source ?
                            ylang_type_reference_element(c, source->type) : TYPE_ERROR;
                        YType target_referent =
                            ylang_type_reference_element(c, var->type);
                        bool source_mutable = source &&
                            ylang_type_reference_is_mutable(c, source->type);
                        bool target_mutable =
                            ylang_type_reference_is_mutable(c, var->type);
                        bool valid_reborrow = source &&
                            source_referent != TYPE_ERROR &&
                            source_referent == target_referent &&
                            (!target_mutable || source_mutable);
                        if (valid_reborrow) {
                            /* Track the parent reference, not only its root owner.
                               This lets a child borrow temporarily suspend its parent. */
                            if (target_mutable) {
                                source->mutably_borrowed = true;
                            } else {
                                source->shared_borrows++;
                            }
                            var->borrowed_from = source;
                            var->is_reference_binding = true;
                            var->is_mutable_reference = target_mutable;
                        }
                    }
                }
            }
            (void)scope_add(checker, checker->scope, var);
            break;
        }
        case STMT_PRINT:
            for (size_t i = 0; i < stmt->as.print.count; i++) {
                YType type = check_expr(checker, stmt->as.print.args[i]);
                if (type == TYPE_VOID) {
                    diagnostic(c, stmt->as.print.args[i]->token, "error", "E2050",
                               "print() cannot print a void expression.",
                               "Print a value or change the function to return one.");
                } else if (type >= TYPE_ENUM_BASE && type < TYPE_STRUCT_BASE) {
                    diagnostic(c, stmt->as.print.args[i]->token, "error", "E2091",
                               "print() does not yet format user-defined enum values.",
                               "Compare the enum against its named variants and print a string label.");
                } else if (ylang_type_is_struct(c, type)) {
                    diagnostic(c, stmt->as.print.args[i]->token, "error", "E2079",
                               "print() does not format struct values directly.",
                               "Print individual fields or add an explicit formatting function.");
                } else if (ylang_type_is_composite(c, type) &&
                           !ylang_type_is_raw_pointer(c, type)) {
                    diagnostic(c, stmt->as.print.args[i]->token, "error", "E2079",
                               "print() does not format composite values directly.",
                               "Print individual tuple elements or formatted values instead.");
                }
            }
            break;
        case STMT_IF: {
            YType cond = check_expr(checker, stmt->as.if_stmt.condition);
            if (cond != TYPE_BOOL && cond != TYPE_ERROR) {
                diagnostic(c, stmt->as.if_stmt.condition->token, "error", "E2051",
                           "if condition must have type bool.",
                           "Write a comparison such as 'if (age >= 18)'.");
            }
            size_t n = c->all_var_count;
            bool *before = arena_alloc(&c->arena, n * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, n * sizeof(bool));
            bool *after_then = arena_alloc(&c->arena, n * sizeof(bool));
            bool *after_then_moved = arena_alloc(&c->arena, n * sizeof(bool));
            for (size_t i = 0; i < n; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
            }
            check_stmt(checker, stmt->as.if_stmt.then_branch);
            for (size_t i = 0; i < n; i++) {
                after_then[i] = c->all_vars[i]->initialized;
                after_then_moved[i] = c->all_vars[i]->moved;
            }
            for (size_t i = 0; i < n; i++) {
                c->all_vars[i]->initialized = before[i];
                c->all_vars[i]->moved = before_moved[i];
            }
            bool then_reaches_loop_latch =
                stmt_can_fallthrough(stmt->as.if_stmt.then_branch) ||
                stmt_contains_loop_continue(stmt->as.if_stmt.then_branch);
            if (stmt->as.if_stmt.else_branch) {
                check_stmt(checker, stmt->as.if_stmt.else_branch);
                bool else_reaches_loop_latch =
                    stmt_can_fallthrough(stmt->as.if_stmt.else_branch) ||
                    stmt_contains_loop_continue(stmt->as.if_stmt.else_branch);
                if (then_reaches_loop_latch && else_reaches_loop_latch) {
                    for (size_t i = 0; i < n; i++) {
                        c->all_vars[i]->initialized =
                            after_then[i] && c->all_vars[i]->initialized;
                        c->all_vars[i]->moved =
                            after_then_moved[i] || c->all_vars[i]->moved;
                    }
                } else if (then_reaches_loop_latch) {
                    for (size_t i = 0; i < n; i++) {
                        c->all_vars[i]->initialized = after_then[i];
                        c->all_vars[i]->moved = after_then_moved[i];
                    }
                } else if (!else_reaches_loop_latch) {
                    for (size_t i = 0; i < n; i++) {
                        c->all_vars[i]->initialized = before[i];
                        c->all_vars[i]->moved = before_moved[i];
                    }
                }
                /* If only the else branch falls through, its current state is
                   already the complete state of all reachable paths. */
            } else if (then_reaches_loop_latch) {
                for (size_t i = 0; i < n; i++) {
                    c->all_vars[i]->initialized =
                        before[i] && after_then[i];
                    c->all_vars[i]->moved =
                        before_moved[i] || after_then_moved[i];
                }
            } else {
                /* The only path that reaches the next statement is the
                   implicit false branch; the returning branch is discarded. */
                for (size_t i = 0; i < n; i++) {
                    c->all_vars[i]->initialized = before[i];
                    c->all_vars[i]->moved = before_moved[i];
                }
            }
            break;
        }
        case STMT_LOOP: {
            size_t n = c->all_var_count;
            bool *before = arena_alloc(&c->arena, n * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, n * sizeof(bool));
            for (size_t i = 0; i < n; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
            }
            checker->loop_depth++;
            checker->break_depth++;
            check_stmt(checker, stmt->as.loop_body);
            checker->loop_depth--;
            checker->break_depth--;
            for (size_t i = 0; i < n; i++) {
                c->all_vars[i]->moved = before_moved[i] || c->all_vars[i]->moved;
                c->all_vars[i]->initialized = before[i] && !c->all_vars[i]->moved;
            }
            break;
        }
        case STMT_WHILE: {
            YType cond = check_expr(checker, stmt->as.while_stmt.condition);
            if (cond != TYPE_BOOL && cond != TYPE_ERROR) {
                diagnostic(c, stmt->as.while_stmt.condition->token, "error", "E2051",
                           "while condition must have type bool.",
                           "Write a comparison such as 'while (count < limit)'.");
            }
            size_t n = c->all_var_count;
            bool *before = arena_alloc(&c->arena, n * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, n * sizeof(bool));
            for (size_t i = 0; i < n; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
            }
            checker->loop_depth++;
            checker->break_depth++;
            /* A loop body is its own lexical scope even when it is a single
               statement rather than an explicit block.  In particular, a
               reference declared as the body statement must not leak into
               the condition-false exit path. */
            Scope *while_body_scope = scope_new(c, checker->scope);
            Scope *while_scope = checker->scope;
            checker->scope = while_body_scope;
            check_stmt(checker, stmt->as.while_stmt.body);
            scope_release_borrows(while_body_scope);
            checker->scope = while_scope;
            checker->loop_depth--;
            checker->break_depth--;
            if (stmt_can_fallthrough(stmt->as.while_stmt.body) ||
                stmt_contains_loop_continue(stmt->as.while_stmt.body)) {
                for (size_t i = 0; i < n; i++) {
                    c->all_vars[i]->moved = before_moved[i] || c->all_vars[i]->moved;
                    c->all_vars[i]->initialized = before[i] && !c->all_vars[i]->moved;
                }
            } else {
                /* The body can only exit via return; only the zero-iteration
                   condition path can reach the statement after this while. */
                for (size_t i = 0; i < n; i++) {
                    c->all_vars[i]->initialized = before[i];
                    c->all_vars[i]->moved = before_moved[i];
                }
            }
            break;
        }
        case STMT_FOR: {
            Scope *outer_scope = checker->scope;
            checker->scope = scope_new(c, outer_scope);
            size_t n_before_init = c->all_var_count;
            bool *before = arena_alloc(&c->arena, n_before_init * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, n_before_init * sizeof(bool));
            for (size_t i = 0; i < n_before_init; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
            }
            if (stmt->as.for_stmt.initializer)
                check_stmt(checker, stmt->as.for_stmt.initializer);
            if (stmt->as.for_stmt.condition) {
                YType cond = check_expr(checker, stmt->as.for_stmt.condition);
                if (cond != TYPE_BOOL && cond != TYPE_ERROR) {
                    diagnostic(c, stmt->as.for_stmt.condition->token, "error", "E2051",
                               "for condition must have type bool.",
                               "Use a boolean comparison or omit the condition for an infinite loop.");
                }
            }
            bool *after_init = arena_alloc(&c->arena, n_before_init * sizeof(bool));
            bool *after_init_moved =
                arena_alloc(&c->arena, n_before_init * sizeof(bool));
            for (size_t i = 0; i < n_before_init; i++) {
                after_init[i] = c->all_vars[i]->initialized;
                after_init_moved[i] = c->all_vars[i]->moved;
            }
            checker->loop_depth++;
            checker->break_depth++;
            /* End body-local borrows before the for increment expression.
               This also gives single-statement bodies the same scope rules
               as braced blocks. */
            Scope *for_body_scope = scope_new(c, checker->scope);
            Scope *for_scope = checker->scope;
            checker->scope = for_body_scope;
            check_stmt(checker, stmt->as.for_stmt.body);
            scope_release_borrows(for_body_scope);
            checker->scope = for_scope;
            bool body_falls_through =
                stmt_can_fallthrough(stmt->as.for_stmt.body) ||
                stmt_contains_loop_continue(stmt->as.for_stmt.body);
            if (stmt->as.for_stmt.increment) {
                Expr *previous_assignment = checker->allowed_assignment;
                checker->allowed_assignment =
                    stmt->as.for_stmt.increment->kind == EXPR_ASSIGN ?
                    stmt->as.for_stmt.increment : NULL;
                (void)check_expr(checker, stmt->as.for_stmt.increment);
                checker->allowed_assignment = previous_assignment;
            }
            checker->loop_depth--;
            checker->break_depth--;
            for (size_t i = 0; i < n_before_init; i++) {
                if (body_falls_through) {
                    c->all_vars[i]->moved =
                        after_init_moved[i] || c->all_vars[i]->moved;
                    c->all_vars[i]->initialized =
                        after_init[i] && !c->all_vars[i]->moved;
                } else {
                    /* A return-only body cannot reach the loop exit. The
                       condition-false path retains the post-initializer state. */
                    c->all_vars[i]->initialized = after_init[i];
                    c->all_vars[i]->moved = after_init_moved[i];
                }
            }
            scope_release_borrows(checker->scope);
            checker->scope = outer_scope;
            break;
        }
        case STMT_MATCH: {
            if (expr_contains_call_or_assignment(stmt->as.match_stmt.value)) {
                diagnostic(c, stmt->as.match_stmt.value->token, "error", "E2064",
                           "match values must be free of calls and assignments in this milestone.",
                           "Store the enum value in a variable before matching it.");
            }
            YType value_type = check_expr(checker, stmt->as.match_stmt.value);
            EnumDecl *enumeration = enum_for_type(c, value_type);
            if (!enumeration) {
                diagnostic(c, stmt->as.match_stmt.value->token, "error", "E2057",
                           "match currently requires a user-defined enum value.",
                           "Match a value declared with an enum type.");
            }

            size_t variable_count = c->all_var_count;
            bool *before = arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *initialized_in_all_arms =
                arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *moved_in_any_arm =
                arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool has_fallthrough_arm = false;
            for (size_t i = 0; i < variable_count; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
                initialized_in_all_arms[i] = true;
                moved_in_any_arm[i] = false;
            }

            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
                MatchArm *arm = stmt->as.match_stmt.arms[i];
                if (arm->variant && arm->variant->enumeration->type != value_type) {
                    diagnostic(c, arm->token, "error", "E2058",
                               "This match arm belongs to a different enum type.",
                               "Use variants from the same enum as the matched value.");
                }
                for (size_t j = 0; j < i; j++) {
                    if (arm->variant &&
                        arm->variant == stmt->as.match_stmt.arms[j]->variant) {
                        diagnostic(c, arm->token, "error", "E2059",
                                   "This enum variant appears in more than one match arm.",
                                   "Keep exactly one arm for each enum variant.");
                    }
                }
                for (size_t j = 0; j < variable_count; j++) {
                    c->all_vars[j]->initialized = before[j];
                    c->all_vars[j]->moved = before_moved[j];
                }
                /* Match arms are independent lexical scopes even when their
                   body is a single statement rather than an explicit block. */
                Scope *outer_scope = checker->scope;
                Scope *arm_scope = scope_new(c, outer_scope);
                checker->scope = arm_scope;
                check_stmt(checker, arm->body);
                scope_release_borrows(arm_scope);
                checker->scope = outer_scope;
                if (!stmt_can_fallthrough(arm->body)) continue;
                for (size_t j = 0; j < variable_count; j++) {
                    if (!has_fallthrough_arm) {
                        initialized_in_all_arms[j] = c->all_vars[j]->initialized;
                        moved_in_any_arm[j] = c->all_vars[j]->moved;
                    } else {
                        initialized_in_all_arms[j] =
                            initialized_in_all_arms[j] && c->all_vars[j]->initialized;
                        moved_in_any_arm[j] =
                            moved_in_any_arm[j] || c->all_vars[j]->moved;
                    }
                }
                has_fallthrough_arm = true;
            }

            if (enumeration) {
                for (size_t i = 0; i < enumeration->variant_count; i++) {
                    EnumVariant *variant = enumeration->variants[i];
                    bool found = false;
                    for (size_t j = 0; j < stmt->as.match_stmt.arm_count; j++) {
                        if (stmt->as.match_stmt.arms[j]->variant == variant) {
                            found = true;
                            break;
                        }
                    }
                    if (!found) {
                        diagnostic(c, stmt->token, "error", "E2063",
                                   "This match is not exhaustive.",
                                   "Add an arm for every variant of the enum.");
                        break;
                    }
                }
            }
            for (size_t i = 0; i < variable_count; i++) {
                /* Only arms that can reach the statement after match contribute
                   to the ownership state. Returning arms cannot move a value
                   along a path that continues after this match. */
                c->all_vars[i]->moved =
                    has_fallthrough_arm ? moved_in_any_arm[i] : before_moved[i];
                c->all_vars[i]->initialized =
                    has_fallthrough_arm ? initialized_in_all_arms[i] : before[i];
            }
            break;
        }
        case STMT_SWITCH: {
            YType value_type = check_expr(checker, stmt->as.switch_stmt.value);
            EnumDecl *enumeration = enum_for_type(c, value_type);
            bool integer_selector = switch_integer_type(value_type);
            if (!integer_selector && !enumeration) {
                diagnostic(c, stmt->as.switch_stmt.value->token, "error", "E2180",
                           "switch requires an integer or enum selector.",
                           "Use int, byte, a signed/unsigned integer up to u32, or a declared enum.");
            }

            size_t variable_count = c->all_var_count;
            bool *before = arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *before_moved = arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *initialized_in_all_arms =
                arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool *moved_in_any_arm =
                arena_alloc(&c->arena, variable_count * sizeof(bool));
            bool has_default = false;
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
                if (stmt->as.switch_stmt.arms[i]->is_default) has_default = true;
            }
            bool has_fallthrough_arm = !has_default;
            for (size_t i = 0; i < variable_count; i++) {
                before[i] = c->all_vars[i]->initialized;
                before_moved[i] = c->all_vars[i]->moved;
                /* An omitted default contributes the unchanged state for
                   values that match no case. With a default, the first arm
                   that can reach the following statement seeds the join. */
                initialized_in_all_arms[i] = !has_default ? before[i] : true;
                moved_in_any_arm[i] = !has_default ? before_moved[i] : false;
            }

            checker->break_depth++;
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
                SwitchArm *arm = stmt->as.switch_stmt.arms[i];
                if (arm->is_default) {
                    for (size_t j = 0; j < i; j++) {
                        if (stmt->as.switch_stmt.arms[j]->is_default) {
                            diagnostic(c, arm->token, "error", "E2181",
                                       "A switch statement may contain only one default arm.",
                                       "Remove the duplicate default arm.");
                            break;
                        }
                    }
                } else if (arm->label) {
                    YType label_type = check_expr(checker, arm->label);
                    if (enumeration) {
                        if (arm->label->kind != EXPR_ENUM_VALUE ||
                            !arm->label->as.enum_value.variant ||
                            arm->label->as.enum_value.variant->enumeration != enumeration) {
                            diagnostic(c, arm->token, "error", "E2182",
                                       "Enum switch cases must use variants of the selector's enum.",
                                       "Use EnumName.Variant labels from the same enum as the switch value.");
                        }
                    } else if (label_type != TYPE_INT && label_type != value_type) {
                        diagnostic(c, arm->token, "error", "E2182",
                                   "Switch case type does not match the selector type.",
                                   "Use an integer constant compatible with the selector type.");
                    }

                    int64_t case_value = 0;
                    if (!constant_integer_value(arm->label, &case_value)) {
                        diagnostic(c, arm->token, "error", "E2183",
                                   "Switch case labels must be compile-time integer constants.",
                                   "Use an integer literal, constant integer expression, or enum variant.");
                    } else {
                        arm->constant_value = case_value;
                        arm->is_constant = true;
                        if (integer_selector && !switch_value_fits_type(case_value, value_type)) {
                            diagnostic(c, arm->token, "error", "E2184",
                                       "Switch case value is outside the selector type's range.",
                                       "Choose a case value representable by the selector type.");
                        }
                        for (size_t j = 0; j < i; j++) {
                            SwitchArm *previous = stmt->as.switch_stmt.arms[j];
                            if (!previous->is_default && previous->is_constant &&
                                previous->constant_value == case_value) {
                                diagnostic(c, arm->token, "error", "E2185",
                                           "This switch case value is already used.",
                                           "Each switch case must have a distinct constant value.");
                                break;
                            }
                        }
                    }
                }

                for (size_t j = 0; j < variable_count; j++) {
                    c->all_vars[j]->initialized = before[j];
                    c->all_vars[j]->moved = before_moved[j];
                }
                check_stmt(checker, arm->body);
                /* Returning arms cannot affect ownership or initialization
                   after the switch. A nested switch whose every path returns
                   is non-fallthrough for the same reason. */
                if (!stmt_can_fallthrough(arm->body)) continue;
                for (size_t j = 0; j < variable_count; j++) {
                    if (!has_fallthrough_arm) {
                        initialized_in_all_arms[j] = c->all_vars[j]->initialized;
                        moved_in_any_arm[j] = c->all_vars[j]->moved;
                    } else {
                        initialized_in_all_arms[j] =
                            initialized_in_all_arms[j] && c->all_vars[j]->initialized;
                        moved_in_any_arm[j] =
                            moved_in_any_arm[j] || c->all_vars[j]->moved;
                    }
                }
                has_fallthrough_arm = true;
            }
            checker->break_depth--;
            for (size_t i = 0; i < variable_count; i++) {
                /* If every arm returns, no path reaches the next statement.
                   Restore the incoming state for subsequent unreachable-code
                   diagnostics; otherwise keep only paths that can get here. */
                c->all_vars[i]->initialized =
                    has_fallthrough_arm ? initialized_in_all_arms[i] : before[i];
                c->all_vars[i]->moved =
                    has_fallthrough_arm ? moved_in_any_arm[i] : before_moved[i];
            }
            break;
        }
        case STMT_BREAK:
        case STMT_CONTINUE:
            if ((stmt->kind == STMT_BREAK && checker->break_depth == 0) ||
                (stmt->kind == STMT_CONTINUE && checker->loop_depth == 0)) {
                diagnostic(c, stmt->token, "error", "E2052",
                           stmt->kind == STMT_BREAK ? "break is only valid inside a loop or switch." :
                                                      "continue is only valid inside a loop.",
                           stmt->kind == STMT_BREAK
                               ? "Place break inside a loop or switch."
                               : "Place continue inside loop(), while, or for.");
            }
            break;
        case STMT_RETURN: {
            YType expected = checker->function->return_type;
            if (!stmt->as.return_value) {
                if (expected != TYPE_VOID) {
                    char suggestion[192];
                    (void)snprintf(suggestion, sizeof(suggestion),
                                   "This function returns %s, so return a value.", semantic_type_name(c, expected));
                    diagnostic(c, stmt->token, "error", "E2053",
                               "Missing return value.", suggestion);
                }
            } else {
                YType actual = check_expr(checker, stmt->as.return_value);
                if (stmt->as.return_value->is_borrowed_value &&
                    ylang_type_contains_owned_storage(c, expected)) {
                    diagnostic(c, stmt->token, "error", "E2210",
                               "Cannot return an owning value borrowed through a reference.",
                               "Return a clone, or return an owned value whose lifetime is independent of the borrowed owner.");
                }
                if (is_fixed_integer_type(expected) &&
                    (stmt->as.return_value->kind == EXPR_INT ||
                     stmt->as.return_value->kind == EXPR_UNARY) &&
                    fit_fixed_integer_literal(c, stmt->as.return_value, expected)) {
                    actual = expected;
                }
                if (actual == TYPE_NULL && is_raw_pointer_type(c, expected)) {
                    actual = expected;
                    stmt->as.return_value->type = expected;
                } else if (is_pointer_compatible(c, expected, actual) &&
                           expected != actual) {
                    actual = expected;
                    stmt->as.return_value->type = expected;
                }
                if (expected == TYPE_VOID) {
                    diagnostic(c, stmt->token, "error", "E2054",
                               "A void function cannot return a value.",
                               "Use 'return;' or change the function return type.");
                } else if (expected == TYPE_OWNED_STRING && actual == TYPE_OWNED_STRING &&
                           stmt->as.return_value->kind == EXPR_NAME) {
                    diagnostic(c, stmt->as.return_value->token, "error", "E2116",
                               "Returning an owned_string variable copies ownership.",
                               "Return move(name) to transfer it to the caller.");
                } else if (ylang_type_is_dynamic_array(c, expected) && actual == expected) {
                    c->uses_dynamic_array = true;
                    if (stmt->as.return_value->kind == EXPR_NAME) {
                        diagnostic(c, stmt->as.return_value->token, "error", "E2177",
                                   "Returning an Array<int> variable copies ownership.",
                                   "Return move(name) to transfer the array to the caller.");
                    }
                } else if (ylang_type_is_struct(c, expected) &&
                           ylang_type_contains_owned_storage(c, expected) &&
                           actual == expected &&
                           stmt->as.return_value->kind == EXPR_NAME) {
                    diagnostic(c, stmt->as.return_value->token, "error", "E2116",
                               "Returning an owning struct variable copies ownership.",
                               "Return move(name) to transfer the struct to the caller.");
                } else if (actual != TYPE_ERROR && actual != expected) {
                    char suggestion[192];
                    (void)snprintf(suggestion, sizeof(suggestion),
                                   "Expected a %s return value, but received %s.",
                                   semantic_type_name(c, expected), semantic_type_name(c, actual));
                    diagnostic(c, stmt->token, "error", "E2055",
                               "Return type mismatch.", suggestion);
                }
            }
            break;
        }
        case STMT_UNSAFE: {
            checker->unsafe_depth++;
            check_stmt(checker, stmt->as.unsafe_body);
            checker->unsafe_depth--;
            break;
        }
        case STMT_EXPR: {
            Expr *previous_assignment = checker->allowed_assignment;
            checker->allowed_assignment = stmt->as.expression &&
                stmt->as.expression->kind == EXPR_ASSIGN ? stmt->as.expression : NULL;
            (void)check_expr(checker, stmt->as.expression);
            checker->allowed_assignment = previous_assignment;
            break;
        }
    }
}

bool check_program(Compiler *c)
{
    Checker checker = {
        .compiler = c, .scope = NULL, .function = NULL, .loop_depth = 0,
        .allowed_assignment = NULL, .allow_array_name = false, .module = NULL,
        .unsafe_depth = 0
    };

    for (size_t m = 0; m < c->module_count; m++) {
        Module *module = c->modules[m];
        for (size_t i = 0; i < module->program->global_count; i++) {
            VarDecl *global = module->program->globals[i];
            if (ylang_type_is_dynamic_array(c, global->type)) {
                c->uses_dynamic_array = true;
                diagnostic(c, global->token, "error", "E2178",
                           "Global Array<int> owners are not supported.",
                           "Create owned arrays inside functions so cleanup is tied to a lexical scope.");
            }
        }
        for (size_t i = 0; i < module->program->function_count; i++) {
            Function *function = module->program->functions[i];
            if (ylang_type_is_dynamic_array(c, function->return_type))
                c->uses_dynamic_array = true;
            for (size_t j = 0; j < function->param_count; j++) {
                if (ylang_type_is_dynamic_array(c, function->params[j]->type))
                    c->uses_dynamic_array = true;
            }
        }
    }
    for (size_t i = 0; i < c->struct_count; i++) {
        StructDecl *structure = c->structs[i];
        for (size_t j = 0; j < structure->field_count; j++) {
            if (ylang_type_is_dynamic_array(c, structure->fields[j]->type)) {
                diagnostic(c, structure->fields[j]->token, "error", "E2178",
                           "Array<int> struct fields are not supported yet.",
                           "Keep dynamic arrays in local bindings or owned function parameters until aggregate drop glue is implemented.");
            }
        }
    }

    /* Each source module gets its own global scope. Imported variables are
       added explicitly; private globals remain module-local. */
    for (size_t m = 0; m < c->module_count; m++) {
        Module *module = c->modules[m];
        Scope *globals = scope_new(c, NULL);
        module->global_scope = globals;
        checker.module = module;
        checker.scope = globals;

        for (size_t i = 0; i < module->program->global_count; i++) {
            VarDecl *var = module->program->globals[i];
            if (ylang_type_contains_reference(c, var->type)) {
                diagnostic(c, var->token, "error", "E2202",
                           "References cannot be stored in global bindings.",
                           "Keep references local to a function and store an owned value globally.");
            }
            if (var->type == TYPE_OWNED_STRING) {
                diagnostic(c, var->token, "error", "E2118",
                           "Global owned_string values are not supported yet.",
                           "Create owned strings inside a function so their lifetime is explicit.");
            }
            if (var->type == TYPE_VOID) {
                diagnostic(c, var->token, "error", "E2005",
                           "A variable cannot have type void.",
                           "Use a value type such as int, float, bool, char, or string.");
            }
            (void)scope_add(&checker, globals, var);
        }
        for (size_t i = 0; i < module->program->import_count; i++) {
            ImportDecl *import = module->program->imports[i];
            for (size_t j = 0; j < import->name_count; j++) {
                ImportName *symbol = import->names[j];
                if (!symbol->variable) continue;
                if (scope_lookup(globals, symbol->name)) {
                    diagnostic(c, symbol->token, "error", "E1025",
                               "An imported global conflicts with a global already visible in this module.",
                               "Rename the local declaration or import the name only once.");
                    continue;
                }
                /* Keep the defining C storage name, but create a separate local
                   binding for an imported alias and its flow-analysis state. */
                VarDecl *visible = symbol->variable;
                if (strcmp(visible->name, symbol->name) != 0) {
                    visible = arena_alloc(&c->arena, sizeof(*visible));
                    *visible = *symbol->variable;
                    visible->token = symbol->token;
                    visible->name = symbol->name;
                }
                (void)scope_add(&checker, globals, visible);
            }
        }
    }

    for (size_t m = 0; m < c->module_count; m++) {
        Module *module = c->modules[m];
        checker.module = module;
        checker.scope = module->global_scope;
        checker.function = NULL;
        for (size_t i = 0; i < module->program->global_count; i++) {
            VarDecl *var = module->program->globals[i];
            if (!var->initializer) continue;
            YType actual = check_expr(&checker, var->initializer);
            if (actual != TYPE_ERROR && actual != var->type) {
                char suggestion[256];
                (void)snprintf(suggestion, sizeof(suggestion),
                    "Global '%s' has type %s, but its initializer has type %s.",
                    var->name, semantic_type_name(c, var->type), semantic_type_name(c, actual));
                diagnostic(c, var->initializer->token, "error", "E2001",
                           "Global initializer type mismatch.", suggestion);
            }
            if (!global_initializer_is_constant(var->initializer)) {
                diagnostic(c, var->token, "error", "E2056",
                           "Global initializers must be constant expressions.",
                           "Move computed initialization into function main().");
            }
        }
    }

    for (size_t m = 0; m < c->module_count; m++) {
        Module *module = c->modules[m];
        for (size_t i = 0; i < module->program->function_count; i++) {
            Function *function = module->program->functions[i];
            if (!function->is_extern) continue;
            if (function->return_type == TYPE_STRING ||
                function->return_type == TYPE_OWNED_STRING ||
                function->return_type == TYPE_BORROWED_STRING ||
                !ffi_abi_type(function->return_type)) {
                diagnostic(c, function->token, "error", "E2161",
                           "Unsupported C ABI return type.",
                           "FFI v1 supports int, float, bool, char, byte, and void returns.");
            }
            for (size_t j = 0; j < function->param_count; j++) {
                YType param_type = function->params[j]->type;
                if (!ffi_abi_type(param_type) ||
                    param_type == TYPE_VOID ||
                    param_type == TYPE_OWNED_STRING ||
                    param_type == TYPE_BORROWED_STRING) {
                    diagnostic(c, function->params[j]->token, "error", "E2162",
                               "Unsupported C ABI parameter type.",
                               "FFI v1 supports int, float, bool, char, byte, and borrowed string arguments.");
                }
            }
        }
    }

    /* Functions are private to their source module unless imported explicitly. */
    for (size_t m = 0; m < c->module_count; m++) {
        Module *module = c->modules[m];
        for (size_t i = 0; i < module->program->function_count; i++) {
            for (size_t j = i + 1; j < module->program->function_count; j++) {
                if (strcmp(module->program->functions[i]->name,
                           module->program->functions[j]->name) == 0) {
                    diagnostic(c, module->program->functions[j]->token,
                               "error", "E2043",
                               "This function is already defined in this module.",
                               "YLang does not support function overloading; rename one definition.");
                }
            }
        }
    }

    Function *main_function = NULL;
    if (c->root_module && c->root_module->program) {
        main_function = module_local_function(c->root_module, "main");
    } else {
        main_function = find_function(c, "main");
    }
    if (!main_function) {
        Token token = { .type = TOKEN_EOF, .start = c->source + c->source_length,
                        .length = 0, .line = 1, .column = 1, .message = NULL };
        diagnostic(c, token, "error", "E2060",
                   "Program has no function main().",
                   "Add 'function main() -> int { return 0; }'.");
    } else if (main_function->param_count != 0 ||
               (main_function->return_type != TYPE_INT &&
                main_function->return_type != TYPE_VOID)) {
        diagnostic(c, main_function->token, "error", "E2061",
                   "main() must have no parameters and return int or void.",
                   "Use 'function main() -> int' or 'function main() -> void'.");
    }

    for (size_t i = 0; i < c->program->function_count; i++) {
        Function *function = c->program->functions[i];
        if (function->is_extern) continue;
        checker.module = function->module;
        checker.function = function;
        if (ylang_type_contains_reference(c, function->return_type)) {
            diagnostic(c, function->token, "error", "E2203",
                       "Functions cannot return safe references in this stage.",
                       "Return an owned value, or let the caller create a borrow from its own local value.");
        }
        checker.loop_depth = 0;
        Scope *global_scope = function->module ?
            function->module->global_scope : NULL;
        checker.scope = scope_new(c, global_scope);
        for (size_t j = 0; j < function->param_count; j++) {
            function->params[j]->initialized = true;
            if (function->params[j]->type == TYPE_OWNED_STRING &&
                function->params[j]->is_array) {
                diagnostic(c, function->params[j]->token, "error", "E2118",
                           "Arrays of owned_string parameters are not supported yet.",
                           "Use one owned_string parameter per owned value until array cleanup is implemented.");
            } else if (function->params[j]->is_array &&
                       ylang_type_is_struct(c, function->params[j]->type) &&
                       ylang_type_contains_owned_storage(c, function->params[j]->type)) {
                diagnostic(c, function->params[j]->token, "error", "E2118",
                           "Arrays of owning struct parameters are not supported yet.",
                           "Pass one owning struct at a time by value with move(name).");
            }
            if (function->params[j]->type == TYPE_BORROWED_STRING &&
                function->params[j]->is_array) {
                diagnostic(c, function->params[j]->token, "error", "E2120",
                           "Arrays of borrowed_string parameters are not supported.",
                           "Use one borrowed_string parameter per function argument.");
            }
            if (ylang_type_contains_reference(c, function->params[j]->type) &&
                !ylang_type_is_reference(c, function->params[j]->type)) {
                diagnostic(c, function->params[j]->token, "error", "E2209",
                           "Nested reference parameters are not supported.",
                           "Use a direct '&T' or '&mut T' parameter instead of wrapping references in aggregates.");
            }
            if (function->params[j]->type == TYPE_VOID) {
                diagnostic(c, function->params[j]->token, "error", "E2005",
                           "A function parameter cannot have type void.",
                           "Use a value type such as int, float, bool, char, or string.");
            }
            (void)scope_add(&checker, checker.scope, function->params[j]);
        }
        check_stmt(&checker, function->body);
        if (function->return_type != TYPE_VOID &&
            !stmt_guarantees_return(function->body)) {
            diagnostic(c, function->token, "error", "E2062",
                       "Not every path in this function returns a value.",
                       "Add a return statement, or return in every if/else branch.");
        }
    }
    return !c->had_error;
}

