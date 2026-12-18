#ifndef YLANG_COMPILER_H
#define YLANG_COMPILER_H

#include "ylang/lexer.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdint.h>

typedef struct Compiler Compiler;
typedef struct Expr Expr;
typedef struct Stmt Stmt;
typedef struct VarDecl VarDecl;
typedef struct Function Function;
typedef struct Scope Scope;
typedef struct Module Module;
typedef struct ImportName ImportName;
typedef struct ImportDecl ImportDecl;
typedef struct Program Program;
typedef struct EnumDecl EnumDecl;
typedef struct EnumVariant EnumVariant;
typedef struct MatchArm MatchArm;
typedef struct SwitchArm SwitchArm;
typedef struct StructDecl StructDecl;
typedef struct StructField StructField;
typedef struct CompositeType CompositeType;

typedef enum {
    TYPE_ERROR,
    TYPE_INT,
    TYPE_FLOAT,
    TYPE_BOOL,
    TYPE_CHAR,
    TYPE_CHR,
    TYPE_STRING,
    TYPE_BORROWED_STRING,
    TYPE_OWNED_STRING,
    TYPE_VOID,
    TYPE_HTTP_TASK,
    TYPE_HTTP_STREAM,
    TYPE_BYTE,
    TYPE_I8,
    TYPE_I16,
    TYPE_I32,
    TYPE_I64,
    TYPE_U8,
    TYPE_U16,
    TYPE_U32,
    TYPE_U64,
    TYPE_RAW_PTR_INT,
    TYPE_MUT_RAW_PTR_INT,
    TYPE_NULL
} YType;

/* User-defined enum and struct types occupy disjoint identity ranges. */
#define TYPE_ENUM_BASE 1000
#define TYPE_STRUCT_BASE 2000
#define TYPE_COMPOSITE_BASE 10000

typedef enum {
    COMPOSITE_TUPLE,
    COMPOSITE_DYNAMIC_ARRAY,
    COMPOSITE_SLICE,
    COMPOSITE_REFERENCE,
    COMPOSITE_OPTION,
    COMPOSITE_RESULT,
    COMPOSITE_RAW_POINTER
} CompositeKind;

struct CompositeType {
    YType type;
    CompositeKind kind;
    YType *elements;
    size_t element_count;
    YType element;
    YType second;
    bool is_mutable;
    char *display_name;
    char *c_name;
};

typedef enum {
    EXPR_ERROR,
    EXPR_ENUM_VALUE,
    EXPR_STRUCT_INIT,
    EXPR_MEMBER,
    EXPR_INT,
    EXPR_FLOAT,
    EXPR_BOOL,
    EXPR_NULL,
    EXPR_CHAR,
    EXPR_STRING,
    EXPR_FSTRING,
    EXPR_NAME,
    EXPR_UNARY,
    EXPR_BINARY,
    EXPR_ASSIGN,
    EXPR_CALL,
    EXPR_ARRAY,
    EXPR_INDEX,
    EXPR_TUPLE
} ExprKind;

typedef struct FPart {
    char *text;
    Expr *expression;
} FPart;

struct Expr {
    ExprKind kind;
    Token token;
    YType type;
    bool is_min_int;
    bool is_raw_pointer_comparison;
    bool is_mutable_borrow;
    bool is_borrowed_value;
    bool assignment_replaces_dynamic_array;
    bool array_owner_is_reference; /* Read-only Array<int> builtin receives a borrowed handle. */
    bool borrow_acquired;
    VarDecl *borrowed_owner;
    size_t codegen_id;
    union {
        struct { Expr *right; Token op; } unary;
        struct { Expr *left; Expr *right; Token op; } binary;
        struct { Expr *target; Expr *right; VarDecl *variable; bool is_compound; } assign;
        struct { char *name; VarDecl *variable; } name;
        struct { EnumDecl *enumeration; EnumVariant *variant; } enum_value;
        struct { StructDecl *structure; Expr **args; size_t count; } struct_init;
        struct { Expr *target; char *name; StructField *field; size_t tuple_index; bool is_tuple_index; } member;
        struct { char *name; Expr **args; size_t count; Function *function; } call;
        struct { Expr **items; size_t count; } array;
        struct { Expr **items; size_t count; } tuple;
        struct { Expr *target; Expr *index; VarDecl *variable; } index;
        struct { FPart *parts; size_t count; } fstring;
    } as;
};

typedef enum {
    STMT_BLOCK,
    STMT_VAR,
    STMT_PRINT,
    STMT_IF,
    STMT_LOOP,
    STMT_WHILE,
    STMT_FOR,
    STMT_BREAK,
    STMT_CONTINUE,
    STMT_RETURN,
    STMT_MATCH,
    STMT_SWITCH,
    STMT_UNSAFE,
    STMT_EXPR
} StmtKind;

struct VarDecl {
    Token token;
    char *name;
    char *c_name;
    YType type;
    bool is_const; /* Binding cannot be reassigned. */
    bool is_compile_time_const; /* const declaration: initializer must be compile-time evaluable. */
    bool initialized;
    bool moved; /* True after ownership is explicitly transferred with move(name). */
    VarDecl *borrowed_from; /* Owner held alive by this lexical reference binding. */
    unsigned shared_borrows;
    bool mutably_borrowed;
    bool is_reference_binding;
    bool is_mutable_reference;
    bool is_global;
    bool is_array;
    bool has_explicit_array_length;
    size_t array_length;
    Expr *initializer;
    Module *module;
};

struct Stmt {
    StmtKind kind;
    Token token;
    union {
        struct { Stmt **items; size_t count; } block;
        VarDecl *variable;
        struct { Expr **args; size_t count; } print;
        struct { Expr *condition; Stmt *then_branch; Stmt *else_branch; } if_stmt;
        Stmt *loop_body;
        struct { Expr *condition; Stmt *body; } while_stmt;
        struct { Stmt *initializer; Expr *condition; Expr *increment; Stmt *body; } for_stmt;
        struct { Expr *value; MatchArm **arms; size_t arm_count; } match_stmt;
        struct { Expr *value; SwitchArm **arms; size_t arm_count; } switch_stmt;
        Expr *return_value;
        Stmt *unsafe_body;
        Expr *expression;
    } as;
};

struct Function {
    Token token;
    char *name;
    char *c_name;
    bool is_extern;
    VarDecl **params;
    size_t param_count;
    YType return_type;
    Stmt *body;
    Module *module;
};

struct EnumVariant {
    Token token;
    char *name;
    int64_t value;
    EnumDecl *enumeration;
};

struct EnumDecl {
    Token token;
    char *name;
    YType type;
    EnumVariant **variants;
    size_t variant_count;
    Module *module;
};

struct MatchArm {
    Token token;
    EnumVariant *variant;
    Stmt *body;
};

struct SwitchArm {
    Token token;
    Expr *label;
    Stmt *body;
    int64_t constant_value;
    bool is_constant;
    bool is_default;
};

struct StructField {
    Token token;
    char *name;
    char *c_name;
    YType type;
    size_t index;
};

struct StructDecl {
    Token token;
    char *name;
    char *c_name;
    YType type;
    StructField **fields;
    size_t field_count;
    Module *module;
};

struct ImportName {
    Token token;
    char *source_name; /* Name declared by the imported module. */
    char *name;        /* Name visible in the importing module (possibly an alias). */
    Function *function;
    VarDecl *variable;
};

struct ImportDecl {
    Token token;
    char *path;
    ImportName **names;
    size_t name_count;
    Module *target;
    bool is_module_import;
    char *module_alias;
};

struct Program {
    VarDecl **globals;
    size_t global_count;
    Function **functions;
    size_t function_count;
    ImportDecl **imports;
    size_t import_count;
    Module *module;
};

struct Module {
    char *path;
    char *canonical_path;
    char *source;
    size_t source_length;
    Program *program;
    Scope *global_scope;
    size_t id;
    bool is_root;
    bool loading;
    bool loaded;
};

/* Returns 0 on success and nonzero if checking/building failed. */
int ylang_run(const char *command, const char *input_path,
              const char *output_path, const char *cc);

#endif
