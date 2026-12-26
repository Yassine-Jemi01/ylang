#define _POSIX_C_SOURCE 200809L
#include "internal.h"
#include <runtime_template.h>

#include <errno.h>
#include <inttypes.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef YLANG_VERSION
#define YLANG_VERSION "dev"
#endif

static void emit_indent(FILE *out, unsigned indent);

/* --------------------------- C code generation -------------------------- */
static const char *c_base_type(Compiler *compiler, YType type)
{
    return ylang_c_base_type(compiler, type);
}

static void append_c_quoted_bytes(StringBuilder *sb,
                                  const unsigned char *text, size_t length)
{
    sb_append(sb, "\"");
    for (size_t i = 0; i < length; i++) {
        unsigned char ch = text[i];
        switch (ch) {
            case '\\': sb_append(sb, "\\\\"); break;
            case '"': sb_append(sb, "\\\""); break;
            /* Avoid C trigraph translation in generated string literals. */
            case '?': sb_append(sb, "\\?"); break;
            case '\n': sb_append(sb, "\\n"); break;
            case '\r': sb_append(sb, "\\r"); break;
            case '\t': sb_append(sb, "\\t"); break;
            default:
                if (ch < 32U || ch >= 127U) {
                    sb_appendf(sb, "\\%03o", (unsigned)ch);
                } else {
                    sb_append_n(sb, (const char *)&text[i], 1U);
                }
                break;
        }
    }
    sb_append(sb, "\"");
}

static void append_c_quoted(StringBuilder *sb, const char *text)
{
    append_c_quoted_bytes(sb, (const unsigned char *)text, strlen(text));
}

static bool is_c_string_type(YType type)
{
    return type == TYPE_STRING || type == TYPE_BORROWED_STRING ||
           type == TYPE_OWNED_STRING;
}

static const char *format_for_type(YType type)
{
    if (type >= TYPE_COMPOSITE_BASE) return "%p";
    switch (type) {
        case TYPE_INT: return "%lld";
        case TYPE_FLOAT: return "%.17g";
        case TYPE_BOOL: return "%s";
        case TYPE_CHAR: return "%c";
        case TYPE_CHR: return "%s";
        case TYPE_BYTE: return "%u";
        case TYPE_I8: return "%d";
        case TYPE_I16: return "%d";
        case TYPE_I32: return "%" PRId32;
        case TYPE_I64: return "%lld";
        case TYPE_U8: return "%u";
        case TYPE_U16: return "%u";
        case TYPE_U32: return "%" PRIu32;
        case TYPE_U64: return "%" PRIu64;
        case TYPE_RAW_PTR_INT:
        case TYPE_MUT_RAW_PTR_INT: return "%p";
        case TYPE_STRING:
        case TYPE_BORROWED_STRING:
        case TYPE_OWNED_STRING: return "%s";
        case TYPE_HTTP_TASK:
        case TYPE_HTTP_STREAM: return "%lld";
        case TYPE_VOID: case TYPE_ERROR: return "%s";
        default: return "%s";
    }
}

static void emit_expr(StringBuilder *sb, Expr *expr);

static bool expr_has_side_effects(Expr *expr)
{
    if (!expr) return false;
    switch (expr->kind) {
        case EXPR_CALL:
        case EXPR_ASSIGN:
            return true;
        case EXPR_UNARY:
            return expr_has_side_effects(expr->as.unary.right);
        case EXPR_BINARY:
            return expr_has_side_effects(expr->as.binary.left) ||
                   expr_has_side_effects(expr->as.binary.right);
        case EXPR_STRUCT_INIT:
            for (size_t i = 0; i < expr->as.struct_init.count; i++)
                if (expr_has_side_effects(expr->as.struct_init.args[i])) return true;
            return false;
        case EXPR_MEMBER:
            return expr_has_side_effects(expr->as.member.target);
        case EXPR_ARRAY:
            for (size_t i = 0; i < expr->as.array.count; i++)
                if (expr_has_side_effects(expr->as.array.items[i])) return true;
            return false;
        case EXPR_INDEX:
            return expr_has_side_effects(expr->as.index.target) ||
                   expr_has_side_effects(expr->as.index.index);
        case EXPR_TUPLE:
            for (size_t i = 0; i < expr->as.tuple.count; i++)
                if (expr_has_side_effects(expr->as.tuple.items[i])) return true;
            return false;
        case EXPR_FSTRING:
            for (size_t i = 0; i < expr->as.fstring.count; i++)
                if (expr_has_side_effects(expr->as.fstring.parts[i].expression)) return true;
            return false;
        case EXPR_ERROR:
        case EXPR_ENUM_VALUE:
        case EXPR_INT:
        case EXPR_FLOAT:
        case EXPR_BOOL:
        case EXPR_NULL:
        case EXPR_CHAR:
        case EXPR_STRING:
        case EXPR_NAME:
            return false;
    }
    return false;
}

static bool binary_needs_sequence(Expr *expr)
{
    if (!expr || expr->kind != EXPR_BINARY) return false;
    TokenType op = expr->as.binary.op.type;
    if (op == TOKEN_AND || op == TOKEN_OR) return false;
    return expr_has_side_effects(expr->as.binary.left) ||
           expr_has_side_effects(expr->as.binary.right);
}

static bool call_argument_is_array(const Expr *call, size_t index)
{
    return call && call->kind == EXPR_CALL && call->as.call.function &&
           index < call->as.call.function->param_count &&
           call->as.call.function->params[index]->is_array;
}

static bool call_needs_sequence(Expr *expr)
{
    if (!expr || expr->kind != EXPR_CALL || expr->as.call.count < 2U) return false;
    for (size_t i = 0; i < expr->as.call.count; i++)
        if (expr_has_side_effects(expr->as.call.args[i])) return true;
    return false;
}

static bool struct_init_needs_sequence(Expr *expr)
{
    return expr && expr->kind == EXPR_STRUCT_INIT &&
           expr->as.struct_init.count > 1U && expr_has_side_effects(expr);
}

static bool array_init_needs_sequence(Expr *expr)
{
    return expr && expr->kind == EXPR_ARRAY &&
           expr->as.array.count > 1U && expr_has_side_effects(expr);
}

static bool tuple_init_needs_sequence(Expr *expr)
{
    return expr && expr->kind == EXPR_TUPLE &&
           expr->as.tuple.count > 1U && expr_has_side_effects(expr);
}

static bool assignment_needs_sequence(Expr *expr)
{
    return expr && expr->kind == EXPR_ASSIGN &&
           (expr->as.assign.target->type == TYPE_OWNED_STRING ||
            expr->assignment_replaces_dynamic_array ||
            expr_has_side_effects(expr->as.assign.target) ||
            expr_has_side_effects(expr->as.assign.right));
}

static void assign_expr_codegen_ids(Expr *expr, size_t *next_id)
{
    if (!expr || expr->codegen_id != 0U) return;
    expr->codegen_id = (*next_id)++;
    switch (expr->kind) {
        case EXPR_UNARY:
            assign_expr_codegen_ids(expr->as.unary.right, next_id);
            break;
        case EXPR_BINARY:
            assign_expr_codegen_ids(expr->as.binary.left, next_id);
            assign_expr_codegen_ids(expr->as.binary.right, next_id);
            break;
        case EXPR_ASSIGN:
            assign_expr_codegen_ids(expr->as.assign.target, next_id);
            assign_expr_codegen_ids(expr->as.assign.right, next_id);
            break;
        case EXPR_CALL:
            for (size_t i = 0; i < expr->as.call.count; i++)
                assign_expr_codegen_ids(expr->as.call.args[i], next_id);
            break;
        case EXPR_STRUCT_INIT:
            for (size_t i = 0; i < expr->as.struct_init.count; i++)
                assign_expr_codegen_ids(expr->as.struct_init.args[i], next_id);
            break;
        case EXPR_MEMBER:
            assign_expr_codegen_ids(expr->as.member.target, next_id);
            break;
        case EXPR_ARRAY:
            for (size_t i = 0; i < expr->as.array.count; i++)
                assign_expr_codegen_ids(expr->as.array.items[i], next_id);
            break;
        case EXPR_INDEX:
            assign_expr_codegen_ids(expr->as.index.target, next_id);
            assign_expr_codegen_ids(expr->as.index.index, next_id);
            break;
        case EXPR_TUPLE:
            for (size_t i = 0; i < expr->as.tuple.count; i++)
                assign_expr_codegen_ids(expr->as.tuple.items[i], next_id);
            break;
        case EXPR_FSTRING:
            for (size_t i = 0; i < expr->as.fstring.count; i++)
                assign_expr_codegen_ids(expr->as.fstring.parts[i].expression, next_id);
            break;
        case EXPR_ERROR:
        case EXPR_ENUM_VALUE:
        case EXPR_INT:
        case EXPR_FLOAT:
        case EXPR_BOOL:
        case EXPR_NULL:
        case EXPR_CHAR:
        case EXPR_STRING:
        case EXPR_NAME:
            break;
    }
}

static void assign_stmt_codegen_ids(Stmt *stmt, size_t *next_id)
{
    if (!stmt) return;
    switch (stmt->kind) {
        case STMT_BLOCK:
            for (size_t i = 0; i < stmt->as.block.count; i++)
                assign_stmt_codegen_ids(stmt->as.block.items[i], next_id);
            break;
        case STMT_VAR:
            assign_expr_codegen_ids(stmt->as.variable->initializer, next_id);
            break;
        case STMT_PRINT:
            for (size_t i = 0; i < stmt->as.print.count; i++)
                assign_expr_codegen_ids(stmt->as.print.args[i], next_id);
            break;
        case STMT_IF:
            assign_expr_codegen_ids(stmt->as.if_stmt.condition, next_id);
            assign_stmt_codegen_ids(stmt->as.if_stmt.then_branch, next_id);
            assign_stmt_codegen_ids(stmt->as.if_stmt.else_branch, next_id);
            break;
        case STMT_LOOP:
            assign_stmt_codegen_ids(stmt->as.loop_body, next_id);
            break;
        case STMT_WHILE:
            assign_expr_codegen_ids(stmt->as.while_stmt.condition, next_id);
            assign_stmt_codegen_ids(stmt->as.while_stmt.body, next_id);
            break;
        case STMT_FOR:
            assign_stmt_codegen_ids(stmt->as.for_stmt.initializer, next_id);
            assign_expr_codegen_ids(stmt->as.for_stmt.condition, next_id);
            assign_expr_codegen_ids(stmt->as.for_stmt.increment, next_id);
            assign_stmt_codegen_ids(stmt->as.for_stmt.body, next_id);
            break;
        case STMT_RETURN:
            assign_expr_codegen_ids(stmt->as.return_value, next_id);
            break;
        case STMT_MATCH:
            assign_expr_codegen_ids(stmt->as.match_stmt.value, next_id);
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++)
                assign_stmt_codegen_ids(stmt->as.match_stmt.arms[i]->body, next_id);
            break;
        case STMT_SWITCH:
            assign_expr_codegen_ids(stmt->as.switch_stmt.value, next_id);
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++)
                assign_stmt_codegen_ids(stmt->as.switch_stmt.arms[i]->body, next_id);
            break;
        case STMT_UNSAFE:
            assign_stmt_codegen_ids(stmt->as.unsafe_body, next_id);
            break;
        case STMT_EXPR:
            assign_expr_codegen_ids(stmt->as.expression, next_id);
            break;
        case STMT_BREAK:
        case STMT_CONTINUE:
            break;
    }
}

static void emit_temp_name(StringBuilder *sb, Expr *owner, const char *suffix)
{
    sb_appendf(sb, "yl_codegen_tmp_%zu_%s", owner->codegen_id, suffix);
}

static void emit_temp_declaration(FILE *out, Compiler *compiler, Expr *owner,
                                  const char *suffix, YType type,
                                  bool pointer, unsigned indent)
{
    if (type == TYPE_ERROR || type == TYPE_VOID) return;
    for (unsigned i = 0; i < indent; i++) fputs("    ", out);
    fprintf(out, "%s%s yl_codegen_tmp_%zu_%s;\n",
            c_base_type(compiler, type), pointer ? " *" : "",
            owner->codegen_id, suffix);
}

static void emit_temp_declarations_expr(Compiler *compiler, FILE *out,
                                        Expr *expr, unsigned indent)
{
    if (!expr) return;
    if (binary_needs_sequence(expr)) {
        emit_temp_declaration(out, compiler, expr, "left",
                              expr->as.binary.left->type, false, indent);
        emit_temp_declaration(out, compiler, expr, "right",
                              expr->as.binary.right->type, false, indent);
    }
    if (call_needs_sequence(expr)) {
        for (size_t i = 0; i < expr->as.call.count; i++) {
            if (call_argument_is_array(expr, i)) continue;
            char suffix[32];
            (void)snprintf(suffix, sizeof(suffix), "arg%zu", i);
            emit_temp_declaration(out, compiler, expr, suffix,
                                  expr->as.call.args[i]->type, false, indent);
        }
    }
    if (struct_init_needs_sequence(expr)) {
        for (size_t i = 0; i < expr->as.struct_init.count; i++) {
            char suffix[32];
            (void)snprintf(suffix, sizeof(suffix), "field%zu", i);
            emit_temp_declaration(out, compiler, expr, suffix,
                                  expr->as.struct_init.args[i]->type, false, indent);
        }
    }
    if (array_init_needs_sequence(expr)) {
        for (size_t i = 0; i < expr->as.array.count; i++) {
            char suffix[32];
            (void)snprintf(suffix, sizeof(suffix), "element%zu", i);
            emit_temp_declaration(out, compiler, expr, suffix,
                                  expr->as.array.items[i]->type, false, indent);
        }
    }
    if (tuple_init_needs_sequence(expr)) {
        for (size_t i = 0; i < expr->as.tuple.count; i++) {
            char suffix[32];
            (void)snprintf(suffix, sizeof(suffix), "element%zu", i);
            emit_temp_declaration(out, compiler, expr, suffix,
                                  expr->as.tuple.items[i]->type, false, indent);
        }
    }
    if (assignment_needs_sequence(expr)) {
        emit_temp_declaration(out, compiler, expr, "target",
                              expr->as.assign.target->type, true, indent);
        emit_temp_declaration(out, compiler, expr, "value",
                              expr->as.assign.right->type, false, indent);
    }

    switch (expr->kind) {
        case EXPR_UNARY:
            emit_temp_declarations_expr(compiler, out, expr->as.unary.right, indent);
            break;
        case EXPR_BINARY:
            emit_temp_declarations_expr(compiler, out, expr->as.binary.left, indent);
            emit_temp_declarations_expr(compiler, out, expr->as.binary.right, indent);
            break;
        case EXPR_ASSIGN:
            emit_temp_declarations_expr(compiler, out, expr->as.assign.target, indent);
            emit_temp_declarations_expr(compiler, out, expr->as.assign.right, indent);
            break;
        case EXPR_CALL:
            for (size_t i = 0; i < expr->as.call.count; i++)
                emit_temp_declarations_expr(compiler, out, expr->as.call.args[i], indent);
            break;
        case EXPR_STRUCT_INIT:
            for (size_t i = 0; i < expr->as.struct_init.count; i++)
                emit_temp_declarations_expr(compiler, out, expr->as.struct_init.args[i], indent);
            break;
        case EXPR_MEMBER:
            emit_temp_declarations_expr(compiler, out, expr->as.member.target, indent);
            break;
        case EXPR_ARRAY:
            for (size_t i = 0; i < expr->as.array.count; i++)
                emit_temp_declarations_expr(compiler, out, expr->as.array.items[i], indent);
            break;
        case EXPR_TUPLE:
            for (size_t i = 0; i < expr->as.tuple.count; i++)
                emit_temp_declarations_expr(compiler, out, expr->as.tuple.items[i], indent);
            break;
        case EXPR_INDEX:
            emit_temp_declarations_expr(compiler, out, expr->as.index.target, indent);
            emit_temp_declarations_expr(compiler, out, expr->as.index.index, indent);
            break;
        case EXPR_FSTRING:
            for (size_t i = 0; i < expr->as.fstring.count; i++)
                emit_temp_declarations_expr(compiler, out,
                    expr->as.fstring.parts[i].expression, indent);
            break;
        case EXPR_ERROR:
        case EXPR_ENUM_VALUE:
        case EXPR_INT:
        case EXPR_FLOAT:
        case EXPR_BOOL:
        case EXPR_NULL:
        case EXPR_CHAR:
        case EXPR_STRING:
        case EXPR_NAME:
            break;
    }
}

static void emit_temp_declarations_stmt(Compiler *compiler, FILE *out,
                                        Stmt *stmt, unsigned indent)
{
    if (!stmt) return;
    switch (stmt->kind) {
        case STMT_BLOCK:
            for (size_t i = 0; i < stmt->as.block.count; i++)
                emit_temp_declarations_stmt(compiler, out, stmt->as.block.items[i], indent);
            break;
        case STMT_VAR: {
            VarDecl *var = stmt->as.variable;
            if (var->type == TYPE_OWNED_STRING) {
                emit_indent(out, indent);
                if (var->is_array) {
                    fprintf(out, "%s %s[%zu] = {0};\n",
                            c_base_type(compiler, var->type), var->c_name,
                            var->array_length);
                } else {
                    fprintf(out, "%s %s = NULL;\n",
                            c_base_type(compiler, var->type), var->c_name);
                }
            } else if (ylang_type_is_dynamic_array(compiler, var->type)) {
                emit_indent(out, indent);
                fprintf(out, "int64_t %s = 0;\n", var->c_name);
            } else if (ylang_type_is_struct(compiler, var->type) &&
                       ylang_type_contains_owned_storage(compiler, var->type)) {
                emit_indent(out, indent);
                fprintf(out, "%s %s = {0};\n",
                        c_base_type(compiler, var->type), var->c_name);
            }
            emit_temp_declarations_expr(compiler, out, var->initializer, indent);
            break;
        }
        case STMT_PRINT:
            for (size_t i = 0; i < stmt->as.print.count; i++)
                emit_temp_declarations_expr(compiler, out, stmt->as.print.args[i], indent);
            break;
        case STMT_IF:
            emit_temp_declarations_expr(compiler, out, stmt->as.if_stmt.condition, indent);
            emit_temp_declarations_stmt(compiler, out, stmt->as.if_stmt.then_branch, indent);
            emit_temp_declarations_stmt(compiler, out, stmt->as.if_stmt.else_branch, indent);
            break;
        case STMT_LOOP:
            emit_temp_declarations_stmt(compiler, out, stmt->as.loop_body, indent);
            break;
        case STMT_WHILE:
            emit_temp_declarations_expr(compiler, out, stmt->as.while_stmt.condition, indent);
            emit_temp_declarations_stmt(compiler, out, stmt->as.while_stmt.body, indent);
            break;
        case STMT_FOR:
            emit_temp_declarations_stmt(compiler, out, stmt->as.for_stmt.initializer, indent);
            emit_temp_declarations_expr(compiler, out, stmt->as.for_stmt.condition, indent);
            emit_temp_declarations_expr(compiler, out, stmt->as.for_stmt.increment, indent);
            emit_temp_declarations_stmt(compiler, out, stmt->as.for_stmt.body, indent);
            break;
        case STMT_RETURN:
            emit_temp_declarations_expr(compiler, out, stmt->as.return_value, indent);
            break;
        case STMT_MATCH:
            emit_temp_declarations_expr(compiler, out, stmt->as.match_stmt.value, indent);
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++)
                emit_temp_declarations_stmt(compiler, out, stmt->as.match_stmt.arms[i]->body, indent);
            break;
        case STMT_SWITCH:
            emit_temp_declarations_expr(compiler, out, stmt->as.switch_stmt.value, indent);
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++)
                emit_temp_declarations_stmt(compiler, out, stmt->as.switch_stmt.arms[i]->body, indent);
            break;
        case STMT_UNSAFE:
            emit_temp_declarations_stmt(compiler, out, stmt->as.unsafe_body, indent);
            break;
        case STMT_EXPR:
            emit_temp_declarations_expr(compiler, out, stmt->as.expression, indent);
            break;
        case STMT_BREAK:
        case STMT_CONTINUE:
            break;
    }
}

static void emit_temp_assignment(StringBuilder *sb, Expr *owner,
                                 const char *suffix, Expr *expr)
{
    sb_append(sb, "(");
    emit_temp_name(sb, owner, suffix);
    sb_append(sb, " = ");
    emit_expr(sb, expr);
    sb_append(sb, ")");
}

static bool is_fixed_integer_codegen(YType type)
{
    return type == TYPE_BYTE || type == TYPE_I8 || type == TYPE_I16 ||
           type == TYPE_I32 || type == TYPE_I64 || type == TYPE_U8 ||
           type == TYPE_U16 || type == TYPE_U32 || type == TYPE_U64;
}

static bool is_unsigned_fixed_codegen(YType type)
{
    return type == TYPE_BYTE || type == TYPE_U8 || type == TYPE_U16 ||
           type == TYPE_U32 || type == TYPE_U64;
}

static void append_fixed_bounds(StringBuilder *sb, YType type)
{
    switch (type) {
        case TYPE_BYTE:
        case TYPE_U8: sb_append(sb, ", 255"); break;
        case TYPE_I8: sb_append(sb, ", INT8_MIN, INT8_MAX"); break;
        case TYPE_U16: sb_append(sb, ", 65535"); break;
        case TYPE_I16: sb_append(sb, ", INT16_MIN, INT16_MAX"); break;
        case TYPE_U32: sb_append(sb, ", UINT32_MAX"); break;
        case TYPE_I32: sb_append(sb, ", INT32_MIN, INT32_MAX"); break;
        case TYPE_U64: sb_append(sb, ", UINT64_MAX"); break;
        case TYPE_I64: sb_append(sb, ", INT64_MIN, INT64_MAX"); break;
        default: break;
    }
}

static void emit_binary_operation_with_temps(StringBuilder *sb, Expr *expr)
{
    Expr *left = expr->as.binary.left;
    Expr *right = expr->as.binary.right;
    TokenType op = expr->as.binary.op.type;

    if (is_fixed_integer_codegen(expr->type) && is_unsigned_fixed_codegen(expr->type) &&
        (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
         op == TOKEN_SLASH || op == TOKEN_PERCENT ||
         op == TOKEN_SHIFT_LEFT || op == TOKEN_SHIFT_RIGHT)) {
        const char *helper = op == TOKEN_PLUS ? "yl_fixed_u_add" :
                             op == TOKEN_MINUS ? "yl_fixed_u_sub" :
                             op == TOKEN_STAR ? "yl_fixed_u_mul" :
                             op == TOKEN_SLASH ? "yl_fixed_u_div" :
                             op == TOKEN_PERCENT ? "yl_fixed_u_mod" :
                             op == TOKEN_SHIFT_LEFT ? "yl_fixed_u_shift_left" :
                                                       "yl_fixed_u_shift_right";
        sb_append(sb, helper); sb_append(sb, "(");
        sb_append(sb, "(uint64_t)("); emit_temp_name(sb, expr, "left"); sb_append(sb, "), ");
        sb_append(sb, "(uint64_t)("); emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
        if (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
            op == TOKEN_SHIFT_LEFT)
            append_fixed_bounds(sb, expr->type);
        sb_append(sb, ")");
    } else if (is_fixed_integer_codegen(expr->type) &&
               (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                op == TOKEN_SLASH || op == TOKEN_PERCENT ||
                op == TOKEN_SHIFT_LEFT || op == TOKEN_SHIFT_RIGHT)) {
        const char *helper = op == TOKEN_PLUS ? "yl_fixed_s_add" :
                             op == TOKEN_MINUS ? "yl_fixed_s_sub" :
                             op == TOKEN_STAR ? "yl_fixed_s_mul" :
                             op == TOKEN_SLASH ? "yl_fixed_s_div" :
                             op == TOKEN_PERCENT ? "yl_fixed_s_mod" :
                             op == TOKEN_SHIFT_LEFT ? "yl_fixed_s_shift_left" :
                                                       "yl_fixed_s_shift_right";
        sb_append(sb, helper); sb_append(sb, "(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right");
        if (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
            op == TOKEN_SLASH || op == TOKEN_SHIFT_LEFT)
            append_fixed_bounds(sb, expr->type);
        sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_SHIFT_LEFT) {
        sb_append(sb, "yl_shift_left_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_SHIFT_RIGHT) {
        sb_append(sb, "yl_shift_right_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_PLUS) {
        sb_append(sb, "yl_add_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_MINUS) {
        sb_append(sb, "yl_sub_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_STAR) {
        sb_append(sb, "yl_mul_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_SLASH) {
        sb_append(sb, "yl_div_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (expr->type == TYPE_INT && op == TOKEN_PERCENT) {
        sb_append(sb, "yl_mod_i64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (left->type == TYPE_FLOAT && op == TOKEN_SLASH) {
        sb_append(sb, "yl_div_f64(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ")");
    } else if (is_c_string_type(left->type) && is_c_string_type(right->type) &&
               (op == TOKEN_LESS || op == TOKEN_LESS_EQUAL ||
                op == TOKEN_GREATER || op == TOKEN_GREATER_EQUAL ||
                op == TOKEN_EQUAL_EQUAL || op == TOKEN_BANG_EQUAL)) {
        sb_append(sb, "(strcmp(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, ", ");
        emit_temp_name(sb, expr, "right"); sb_append(sb, ") ");
        switch (op) {
            case TOKEN_LESS: sb_append(sb, "< 0)"); break;
            case TOKEN_LESS_EQUAL: sb_append(sb, "<= 0)"); break;
            case TOKEN_GREATER: sb_append(sb, "> 0)"); break;
            case TOKEN_GREATER_EQUAL: sb_append(sb, ">= 0)"); break;
            case TOKEN_EQUAL_EQUAL: sb_append(sb, "== 0)"); break;
            case TOKEN_BANG_EQUAL: sb_append(sb, "!= 0)"); break;
            default: sb_append(sb, "0)"); break;
        }
    } else {
        sb_append(sb, "(");
        emit_temp_name(sb, expr, "left"); sb_append(sb, " ");
        switch (op) {
            case TOKEN_PLUS: sb_append(sb, "+"); break;
            case TOKEN_MINUS: sb_append(sb, "-"); break;
            case TOKEN_STAR: sb_append(sb, "*"); break;
            case TOKEN_SLASH: sb_append(sb, "/"); break;
            case TOKEN_PERCENT: sb_append(sb, "%"); break;
            case TOKEN_EQUAL_EQUAL: sb_append(sb, "=="); break;
            case TOKEN_BANG_EQUAL: sb_append(sb, "!="); break;
            case TOKEN_LESS: sb_append(sb, "<"); break;
            case TOKEN_LESS_EQUAL: sb_append(sb, "<="); break;
            case TOKEN_GREATER: sb_append(sb, ">"); break;
            case TOKEN_GREATER_EQUAL: sb_append(sb, ">="); break;
            case TOKEN_AND: sb_append(sb, "&&"); break;
            case TOKEN_OR: sb_append(sb, "||"); break;
            case TOKEN_AMPERSAND: sb_append(sb, "&"); break;
            case TOKEN_PIPE: sb_append(sb, "|"); break;
            case TOKEN_CARET: sb_append(sb, "^"); break;
            case TOKEN_SHIFT_LEFT: sb_append(sb, "<<"); break;
            case TOKEN_SHIFT_RIGHT: sb_append(sb, ">>"); break;
            default: sb_append(sb, "?"); break;
        }
        sb_append(sb, " ");
        emit_temp_name(sb, expr, "right");
        sb_append(sb, ")");
    }
}


static void append_fstring_format_text(StringBuilder *format, const char *text)
{
    for (const char *p = text; *p; p++) {
        if (*p == '%') sb_append(format, "%%");
        else sb_append_n(format, p, 1);
    }
}

static void emit_fstring_expr(StringBuilder *sb, Expr *expr)
{
    StringBuilder format, args;
    sb_init(&format);
    sb_init(&args);
    size_t arg_count = 0;
    for (size_t i = 0; i < expr->as.fstring.count; i++) {
        FPart *part = &expr->as.fstring.parts[i];
        if (part->text) {
            append_fstring_format_text(&format, part->text);
        } else if (part->expression) {
            Expr *embedded = part->expression;
            sb_append(&format, format_for_type(embedded->type));
            if (arg_count++) sb_append(&args, ", ");
            switch (embedded->type) {
                case TYPE_INT:
                case TYPE_HTTP_TASK:
                case TYPE_HTTP_STREAM:
                    sb_append(&args, "(long long)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_FLOAT:
                    sb_append(&args, "(double)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_BOOL:
                    sb_append(&args, "yl_boolstr("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_CHR:
                    sb_append(&args, "yl_chr_to_utf8((uint32_t)("); emit_expr(&args, embedded); sb_append(&args, "))");
                    break;
                case TYPE_CHAR:
                    sb_append(&args, "(int)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_BYTE:
                    sb_append(&args, "(unsigned int)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_I8:
                case TYPE_I16:
                    sb_append(&args, "(int)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_I32:
                    sb_append(&args, "(int32_t)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_I64:
                    sb_append(&args, "(long long)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_U8:
                case TYPE_U16:
                    sb_append(&args, "(unsigned int)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_U32:
                    sb_append(&args, "(uint32_t)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_U64:
                    sb_append(&args, "(uint64_t)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_RAW_PTR_INT:
                case TYPE_MUT_RAW_PTR_INT:
                    sb_append(&args, "(const void *)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_STRING:
                case TYPE_BORROWED_STRING:
                case TYPE_OWNED_STRING:
                    sb_append(&args, "(const char *)("); emit_expr(&args, embedded); sb_append(&args, ")");
                    break;
                case TYPE_VOID: case TYPE_ERROR: break;
                default:
                    if (embedded->type >= TYPE_COMPOSITE_BASE) {
                        sb_append(&args, "(const void *)(");
                        emit_expr(&args, embedded);
                        sb_append(&args, ")");
                    }
                    break;
            }
        }
    }
    sb_append(sb, "yl_format(");
    append_c_quoted(sb, format.data ? format.data : "");
    if (arg_count) {
        sb_append(sb, ", ");
        sb_append_n(sb, args.data, args.length);
    }
    sb_append(sb, ")");
    sb_destroy(&format);
    sb_destroy(&args);
}

static const char *math_c_name(const char *name)
{
    if (strcmp(name, "math.abs") == 0) return "fabs";
    if (strcmp(name, "math.min") == 0) return "fmin";
    if (strcmp(name, "math.max") == 0) return "fmax";
    if (strcmp(name, "math.clamp") == 0) return "yl_math_clamp";
    if (strncmp(name, "math.", 5) == 0) return name + 5;
    return NULL;
}

static const char *builtin_c_name(const char *name)
{
    const char *math_name = math_c_name(name);
    if (math_name) return math_name;
    if (strcmp(name, "std.chr") == 0) return "yl_chr";
    if (strcmp(name, "std.ord") == 0) return "yl_ord";
    if (strcmp(name, "random.integer") == 0) return "yl_random_int";
    if (strcmp(name, "random.float") == 0) return "yl_random_float";
    if (strcmp(name, "random.bool") == 0) return "yl_random_bool";
    if (strcmp(name, "random.seed") == 0) return "yl_random_seed";
    if (strcmp(name, "json.parse") == 0) return "yl_json_parse";
    if (strcmp(name, "json.stringify") == 0) return "yl_json_stringify";
    if (strcmp(name, "json.pretty") == 0) return "yl_json_pretty";
    if (strcmp(name, "json.object") == 0) return "yl_json_object";
    if (strcmp(name, "json.array") == 0) return "yl_json_array";
    if (strcmp(name, "json.set") == 0) return "yl_json_set";
    if (strcmp(name, "json.remove") == 0) return "yl_json_remove";
    if (strcmp(name, "json.push") == 0) return "yl_json_push";
    if (strcmp(name, "json.valid") == 0) return "yl_json_valid";
    if (strcmp(name, "json.get") == 0) return "yl_json_get";
    if (strcmp(name, "json.get_string") == 0) return "yl_json_get_string";
    if (strcmp(name, "json.get_int") == 0) return "yl_json_get_int";
    if (strcmp(name, "json.get_float") == 0) return "yl_json_get_float";
    if (strcmp(name, "json.get_bool") == 0) return "yl_json_get_bool";
    if (strcmp(name, "json.has") == 0) return "yl_json_has";
    if (strcmp(name, "json.array_length") == 0) return "yl_json_array_length";
    if (strcmp(name, "json.at") == 0) return "yl_json_at";
    if (strcmp(name, "json.escape") == 0) return "yl_json_escape";
    if (strcmp(name, "json.last_error") == 0) return "yl_json_last_error";
    if (strcmp(name, "string.length") == 0) return "yl_string_length";
    if (strcmp(name, "string.line_count") == 0) return "yl_string_line_count";
    if (strcmp(name, "string.line_at") == 0) return "yl_string_line_at";
    if (strcmp(name, "string.own") == 0) return "yl_string_own";
    if (strcmp(name, "owned_string.concat") == 0) return "yl_string_concat";
    if (strcmp(name, "owned_string.replace") == 0) return "yl_string_replace";
    if (strcmp(name, "owned_string.upper") == 0) return "yl_string_upper";
    if (strcmp(name, "owned_string.lower") == 0) return "yl_string_lower";
    if (strcmp(name, "io.read_line_owned") == 0) return "yl_read_line";
    if (strcmp(name, "io.read_file_owned") == 0) return "yl_read_file";
    if (strcmp(name, "io.try_read_file") == 0) return "yl_try_read_file";
    if (strcmp(name, "io.write_file_atomic") == 0) return "yl_write_file_atomic";
    if (strcmp(name, "io.last_error") == 0) return "yl_io_last_error";
    if (strcmp(name, "string.contains") == 0) return "yl_string_contains";
    if (strcmp(name, "string.starts_with") == 0) return "yl_string_starts_with";
    if (strcmp(name, "string.ends_with") == 0) return "yl_string_ends_with";
    if (strcmp(name, "string.concat") == 0) return "yl_string_concat";
    if (strcmp(name, "string.replace") == 0) return "yl_string_replace";
    if (strcmp(name, "string.upper") == 0) return "yl_string_upper";
    if (strcmp(name, "string.lower") == 0) return "yl_string_lower";
    if (strcmp(name, "string.parse_int") == 0) return "yl_string_parse_int";
    if (strcmp(name, "string.is_int") == 0) return "yl_string_is_int";
    if (strcmp(name, "io.binary_size") == 0) return "yl_binary_size";
    if (strcmp(name, "io.read_u8") == 0) return "yl_binary_read_u8";
    if (strcmp(name, "io.write_u8") == 0) return "yl_binary_write_u8";
    if (strcmp(name, "io.read_binary_hex") == 0) return "yl_binary_read_hex";
    if (strcmp(name, "io.write_binary_hex") == 0) return "yl_binary_write_hex";
    if (strcmp(name, "io.read_u16_le") == 0) return "yl_binary_read_u16_le";
    if (strcmp(name, "io.read_u16_be") == 0) return "yl_binary_read_u16_be";
    if (strcmp(name, "io.read_u32_le") == 0) return "yl_binary_read_u32_le";
    if (strcmp(name, "io.read_u32_be") == 0) return "yl_binary_read_u32_be";
    if (strcmp(name, "io.read_u64_le") == 0) return "yl_binary_read_u64_le";
    if (strcmp(name, "io.read_u64_be") == 0) return "yl_binary_read_u64_be";
    if (strcmp(name, "io.write_u16_le") == 0) return "yl_binary_write_u16_le";
    if (strcmp(name, "io.write_u16_be") == 0) return "yl_binary_write_u16_be";
    if (strcmp(name, "io.write_u32_le") == 0) return "yl_binary_write_u32_le";
    if (strcmp(name, "io.write_u32_be") == 0) return "yl_binary_write_u32_be";
    if (strcmp(name, "io.write_u64_le") == 0) return "yl_binary_write_u64_le";
    if (strcmp(name, "io.write_u64_be") == 0) return "yl_binary_write_u64_be";
    if (strcmp(name, "io.stream_open_read") == 0) return "yl_binary_stream_open_read";
    if (strcmp(name, "io.stream_open_write") == 0) return "yl_binary_stream_open_write";
    if (strcmp(name, "io.stream_close") == 0) return "yl_binary_stream_close";
    if (strcmp(name, "io.buffer_slice") == 0) return "yl_binary_buffer_slice";
    if (strcmp(name, "io.buffer_new") == 0) return "yl_binary_buffer_new";
    if (strcmp(name, "io.buffer_length") == 0) return "yl_binary_buffer_length";
    if (strcmp(name, "io.buffer_capacity") == 0) return "yl_binary_buffer_capacity";
    if (strcmp(name, "io.buffer_get") == 0) return "yl_binary_buffer_get";
    if (strcmp(name, "io.buffer_set") == 0) return "yl_binary_buffer_set";
    if (strcmp(name, "io.buffer_push") == 0) return "yl_binary_buffer_push";
    if (strcmp(name, "io.buffer_resize") == 0) return "yl_binary_buffer_resize";
    if (strcmp(name, "io.buffer_clear") == 0) return "yl_binary_buffer_clear";
    if (strcmp(name, "io.buffer_free") == 0) return "yl_binary_buffer_free";
    if (strcmp(name, "io.buffer_load") == 0) return "yl_binary_buffer_load";
    if (strcmp(name, "io.buffer_save") == 0) return "yl_binary_buffer_save";
    if (strcmp(name, "io.buffer_append_file") == 0) return "yl_binary_buffer_append_file";
    if (strcmp(name, "array.new") == 0) return "yl_array_new_checked";
    if (strcmp(name, "array.push") == 0) return "yl_array_push";
    if (strcmp(name, "array.get") == 0) return "yl_array_get";
    if (strcmp(name, "array.set") == 0) return "yl_array_set";
    if (strcmp(name, "array.resize") == 0) return "yl_array_resize";
    if (strcmp(name, "array.length") == 0) return "yl_array_length";


    if (strcmp(name, "terminal.read_line") == 0) return "yl_terminal_read_line";
    if (strcmp(name, "terminal.read_int") == 0) return "yl_terminal_read_int";
    if (strcmp(name, "terminal.read_float") == 0) return "yl_terminal_read_float";
    if (strcmp(name, "terminal.read_bool") == 0) return "yl_terminal_read_bool";
    if (strcmp(name, "input.int") == 0) return "yl_terminal_read_int";
    if (strcmp(name, "input.float") == 0) return "yl_terminal_read_float";
    if (strcmp(name, "input.string") == 0) return "yl_terminal_read_line";
    if (strcmp(name, "input.bool") == 0) return "yl_terminal_read_bool";
    if (strcmp(name, "terminal.write") == 0) return "yl_terminal_write";
    if (strcmp(name, "terminal.write_line") == 0) return "yl_terminal_write_line";
    if (strcmp(name, "terminal.clear") == 0) return "yl_terminal_clear";
    if (strcmp(name, "terminal.is_interactive") == 0) return "yl_terminal_is_interactive";
    if (strcmp(name, "tui.init") == 0) return "yl_tui_init";
    if (strcmp(name, "tui.shutdown") == 0) return "yl_tui_shutdown";
    if (strcmp(name, "tui.read_key") == 0) return "yl_tui_read_key";
    if (strcmp(name, "tui.poll_key") == 0) return "yl_tui_poll_key";
    if (strcmp(name, "tui.width") == 0) return "yl_tui_width";
    if (strcmp(name, "tui.height") == 0) return "yl_tui_height";
    if (strcmp(name, "tui.clear") == 0) return "yl_tui_clear";
    if (strcmp(name, "tui.write") == 0) return "yl_tui_write";
    if (strcmp(name, "tui.set_cursor") == 0) return "yl_tui_set_cursor";
    if (strcmp(name, "tui.hide_cursor") == 0) return "yl_tui_hide_cursor";
    if (strcmp(name, "tui.show_cursor") == 0) return "yl_tui_show_cursor";
    if (strcmp(name, "tui.sleep_ms") == 0) return "yl_tui_sleep_ms";
    if (strcmp(name, "tui.last_error") == 0) return "yl_tui_last_error";
    if (strcmp(name, "tui.set_fg") == 0) return "yl_tui_set_fg";
    if (strcmp(name, "tui.set_bg") == 0) return "yl_tui_set_bg";
    if (strcmp(name, "tui.reset_style") == 0) return "yl_tui_reset_style";
    if (strcmp(name, "tui.clear_line") == 0) return "yl_tui_clear_line";
    if (strcmp(name, "tui.scroll") == 0) return "yl_tui_scroll";
    if (strcmp(name, "tui.bell") == 0) return "yl_tui_bell";
    if (strcmp(name, "io.read_line") == 0) return "yl_read_line";
    if (strcmp(name, "io.read_file") == 0) return "yl_read_file";
    if (strcmp(name, "io.write_file") == 0) return "yl_write_file";
    if (strcmp(name, "io.file_exists") == 0) return "yl_path_exists";
    if (strcmp(name, "fs.list_dir") == 0) return "yl_fs_list_dir";
    if (strcmp(name, "fs.create_dir") == 0) return "yl_fs_create_dir";
    if (strcmp(name, "fs.move_path") == 0 || strcmp(name, "fs.rename") == 0) return "yl_fs_move_path";
    if (strcmp(name, "fs.remove") == 0) return "yl_fs_remove";
    if (strcmp(name, "fs.is_file") == 0) return "yl_fs_is_file";
    if (strcmp(name, "fs.is_dir") == 0) return "yl_fs_is_dir";
    if (strcmp(name, "process.run") == 0) return "yl_process_run";
    if (strcmp(name, "process.shell") == 0) return "yl_process_shell";
    if (strcmp(name, "process.output") == 0) return "yl_process_output";
    if (strcmp(name, "path.exists") == 0) return "yl_path_exists";
    if (strcmp(name, "path.basename") == 0) return "yl_path_basename";
    if (strcmp(name, "path.extension") == 0) return "yl_path_extension";
    if (strcmp(name, "image.open") == 0) return "yl_image_open";
    if (strcmp(name, "env.get") == 0) return "yl_env_get";
    if (strcmp(name, "http.get") == 0) return "yl_http_get";
    if (strcmp(name, "http.get_with_headers") == 0) return "yl_http_get_with_headers";
    if (strcmp(name, "http.post") == 0) return "yl_http_post";
    if (strcmp(name, "http.post_with_headers") == 0) return "yl_http_post_with_headers";
    if (strcmp(name, "http.request") == 0) return "yl_http_request";
    if (strcmp(name, "http.request_async") == 0) return "yl_http_request_async";
    if (strcmp(name, "http.stream_open") == 0) return "yl_http_stream_open";
    if (strcmp(name, "http.stream_read") == 0) return "yl_http_stream_read";
    if (strcmp(name, "http.stream_read_buffer") == 0) return "yl_http_stream_read_buffer";
    if (strcmp(name, "http.stream_done") == 0) return "yl_http_stream_done";
    if (strcmp(name, "http.stream_status") == 0) return "yl_http_stream_status";
    if (strcmp(name, "http.stream_headers") == 0) return "yl_http_stream_headers";
    if (strcmp(name, "http.stream_error") == 0) return "yl_http_stream_error";
    if (strcmp(name, "http.stream_close") == 0) return "yl_http_stream_close";
    if (strcmp(name, "http.cancel") == 0) return "yl_http_cancel";
    if (strcmp(name, "http.status") == 0) return "yl_http_status";
    if (strcmp(name, "http.response_headers") == 0) return "yl_http_response_headers";
    if (strcmp(name, "http.last_error") == 0) return "yl_http_last_error";
    if (strcmp(name, "voice.init") == 0) return "ylvoice_init";
    if (strcmp(name, "voice.play") == 0) return "ylvoice_play";
    if (strcmp(name, "voice.play_stream") == 0) return "yl_voice_play_stream";
    if (strcmp(name, "voice.pause") == 0) return "ylvoice_pause";
    if (strcmp(name, "voice.resume") == 0) return "ylvoice_resume";
    if (strcmp(name, "voice.stop") == 0) return "ylvoice_stop";
    if (strcmp(name, "voice.is_playing") == 0) return "ylvoice_is_playing";
    if (strcmp(name, "voice.is_paused") == 0) return "ylvoice_is_paused";
    if (strcmp(name, "voice.is_finished") == 0) return "ylvoice_is_finished";
    if (strcmp(name, "voice.set_volume") == 0) return "ylvoice_set_volume";
    if (strcmp(name, "voice.last_error") == 0) return "ylvoice_last_error";
    if (strcmp(name, "voice.shutdown") == 0) return "ylvoice_shutdown";
    if (strcmp(name, "gui.init") == 0) return "ylgui_api_init";
    if (strcmp(name, "gui.create_window") == 0) return "ylgui_api_create_window";
    if (strcmp(name, "gui.poll") == 0) return "ylgui_api_poll";
    if (strcmp(name, "gui.key_down") == 0) return "ylgui_api_key_down";
    if (strcmp(name, "gui.mouse_x") == 0) return "ylgui_api_mouse_x";
    if (strcmp(name, "gui.mouse_y") == 0) return "ylgui_api_mouse_y";
    if (strcmp(name, "gui.mouse_button_down") == 0) return "ylgui_api_mouse_button_down";
    if (strcmp(name, "gui.ticks_ms") == 0) return "ylgui_api_ticks_ms";
    if (strcmp(name, "gui.clear") == 0) return "ylgui_api_clear";
    if (strcmp(name, "gui.draw_rect") == 0) return "ylgui_api_draw_rect";
    if (strcmp(name, "gui.draw_line") == 0) return "ylgui_api_draw_line";
    if (strcmp(name, "gui.draw_outline_rect") == 0) return "ylgui_api_draw_outline_rect";
    if (strcmp(name, "gui.draw_point") == 0) return "ylgui_api_draw_point";
    if (strcmp(name, "gui.draw_circle") == 0) return "ylgui_api_draw_circle";
    if (strcmp(name, "gui.fill_circle") == 0) return "ylgui_api_fill_circle";
    if (strcmp(name, "gui.present") == 0) return "ylgui_api_present";
    if (strcmp(name, "gui.last_error") == 0) return "ylgui_api_last_error";
    if (strcmp(name, "gui.close") == 0) return "ylgui_api_close";
    if (strcmp(name, "gui.shutdown") == 0) return "ylgui_api_shutdown";
    return NULL;
}

static void emit_expr(StringBuilder *sb, Expr *expr)
{
    if (!expr) { sb_append(sb, "0"); return; }
    switch (expr->kind) {
        case EXPR_ERROR: sb_append(sb, "0"); break;
        case EXPR_ENUM_VALUE:
            sb_appendf(sb, "INT64_C(%lld)",
                       (long long)expr->as.enum_value.variant->value);
            break;
        case EXPR_STRUCT_INIT: {
            StructDecl *structure = expr->as.struct_init.structure;
            bool sequence = struct_init_needs_sequence(expr);
            if (sequence) {
                sb_append(sb, "(");
                for (size_t i = 0; i < expr->as.struct_init.count; i++) {
                    if (i) sb_append(sb, ", ");
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "field%zu", i);
                    emit_temp_assignment(sb, expr, suffix, expr->as.struct_init.args[i]);
                }
                sb_append(sb, ", ");
            }
            sb_append(sb, "(");
            sb_append(sb, structure ? structure->c_name : "int");
            sb_append(sb, "){");
            if (structure) {
                size_t count = expr->as.struct_init.count < structure->field_count
                    ? expr->as.struct_init.count : structure->field_count;
                for (size_t i = 0; i < count; i++) {
                    if (i) sb_append(sb, ", ");
                    sb_append(sb, ".");
                    sb_append(sb, structure->fields[i]->c_name);
                    sb_append(sb, " = ");
                    if (sequence) {
                        char suffix[32];
                        (void)snprintf(suffix, sizeof(suffix), "field%zu", i);
                        emit_temp_name(sb, expr, suffix);
                    } else {
                        emit_expr(sb, expr->as.struct_init.args[i]);
                    }
                }
            }
            sb_append(sb, "}");
            if (sequence) sb_append(sb, ")");
            break;
        }
        case EXPR_MEMBER:
            emit_expr(sb, expr->as.member.target);
            sb_append(sb, ".");
            if (expr->as.member.is_tuple_index) {
                sb_appendf(sb, "yl_t_%zu", expr->as.member.tuple_index);
            } else {
                sb_append(sb, expr->as.member.field ? expr->as.member.field->c_name : expr->as.member.name);
            }
            break;
        case EXPR_INT: {
            const char *digits = expr->token.start;
            size_t digits_len = expr->token.length;
            bool is_hex = digits_len > 2 && digits[0] == '0' &&
                          (digits[1] == 'x' || digits[1] == 'X');
            if (!is_hex) {
                while (digits_len > 1 && *digits == '0') { digits++; digits_len--; }
            }
            if (expr->type == TYPE_I8 || expr->type == TYPE_I16 ||
                expr->type == TYPE_I32 || expr->type == TYPE_I64 ||
                expr->type == TYPE_BYTE || expr->type == TYPE_U8 ||
                expr->type == TYPE_U16 || expr->type == TYPE_U32 ||
                expr->type == TYPE_U64) {
                sb_append(sb, "(");
                sb_append(sb, c_base_type(NULL, expr->type));
                sb_append(sb, ")(");
                if (expr->type == TYPE_U64) {
                    sb_append(sb, "UINT64_C(");
                } else if (expr->type == TYPE_I64) {
                    sb_append(sb, "INT64_C(");
                } else {
                    sb_append(sb, "INT64_C(");
                }
                sb_append_n(sb, digits, digits_len);
                sb_append(sb, "))");
                break;
            }
            sb_append(sb, "INT64_C("); sb_append_n(sb, digits, digits_len); sb_append(sb, ")");
            break;
        }
        case EXPR_FLOAT:
            sb_append_n(sb, expr->token.start, expr->token.length);
            break;
        case EXPR_BOOL:
            sb_append(sb, expr->token.type == TOKEN_TRUE ? "true" : "false");
            break;
        case EXPR_NULL:
            sb_append(sb, "NULL");
            break;
        case EXPR_CHAR: {
            unsigned char *bytes = NULL;
            size_t length = 0;
            if (decode_quoted_literal(expr->token, &bytes, &length) &&
                length == 1U) {
                sb_appendf(sb, "((char)0x%02X)", (unsigned)bytes[0]);
            } else {
                sb_append(sb, "((char)0)");
            }
            free(bytes);
            break;
        }
        case EXPR_STRING: {
            unsigned char *bytes = NULL;
            size_t length = 0;
            if (decode_quoted_literal(expr->token, &bytes, &length)) {
                append_c_quoted_bytes(sb, bytes, length);
            } else {
                sb_append(sb, "\"\"");
            }
            free(bytes);
            break;
        }
        case EXPR_FSTRING:
            emit_fstring_expr(sb, expr);
            break;
        case EXPR_ARRAY: {
            bool sequence = array_init_needs_sequence(expr);
            sb_append(sb, "{");
            for (size_t i = 0; i < expr->as.array.count; i++) {
                if (i) sb_append(sb, ", ");
                if (sequence) {
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "element%zu", i);
                    emit_temp_name(sb, expr, suffix);
                } else {
                    emit_expr(sb, expr->as.array.items[i]);
                }
            }
            sb_append(sb, "}");
            break;
        }
        case EXPR_TUPLE: {
            bool sequence = tuple_init_needs_sequence(expr);
            if (sequence) {
                sb_append(sb, "(");
                for (size_t i = 0; i < expr->as.tuple.count; i++) {
                    if (i) sb_append(sb, ", ");
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "element%zu", i);
                    emit_temp_assignment(sb, expr, suffix, expr->as.tuple.items[i]);
                }
                sb_append(sb, ", ");
            }
            sb_append(sb, "(");
            if (expr->type >= TYPE_COMPOSITE_BASE) sb_appendf(sb, "yl_type_%u", (unsigned)expr->type);
            else sb_append(sb, c_base_type(NULL, expr->type));
            sb_append(sb, "){");
            for (size_t i = 0; i < expr->as.tuple.count; i++) {
                if (i) sb_append(sb, ", ");
                sb_appendf(sb, ".yl_t_%zu = ", i);
                if (sequence) {
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "element%zu", i);
                    emit_temp_name(sb, expr, suffix);
                } else {
                    emit_expr(sb, expr->as.tuple.items[i]);
                }
            }
            sb_append(sb, "}");
            if (sequence) sb_append(sb, ")");
            break;
        }
        case EXPR_INDEX:
            emit_expr(sb, expr->as.index.target);
            sb_append(sb, "[yl_bounds(");
            emit_expr(sb, expr->as.index.index);
            if (expr->as.index.variable && expr->as.index.variable->is_array &&
                expr->as.index.variable->array_length == 0) {
                sb_appendf(sb, ", %s_len)]", expr->as.index.variable->c_name);
            } else {
                sb_appendf(sb, ", %zu)]",
                    expr->as.index.variable ? expr->as.index.variable->array_length : 0U);
            }
            break;
        case EXPR_NAME:
            sb_append(sb, expr->as.name.variable ? expr->as.name.variable->c_name : "yl_missing_variable");
            break;
        case EXPR_ASSIGN: {
            if (assignment_needs_sequence(expr)) {
                sb_append(sb, "(");
                emit_temp_name(sb, expr, "target");
                sb_append(sb, " = &(");
                emit_expr(sb, expr->as.assign.target);
                sb_append(sb, "), ");
                emit_temp_name(sb, expr, "value");
                sb_append(sb, " = ");
                emit_expr(sb, expr->as.assign.right);
                sb_append(sb, ", ");
                if (expr->as.assign.target &&
                    expr->as.assign.target->type == TYPE_OWNED_STRING) {
                    sb_append(sb, "yl_release(*");
                    emit_temp_name(sb, expr, "target");
                    sb_append(sb, "), ");
                } else if (expr->assignment_replaces_dynamic_array) {
                    sb_append(sb, "(void)yl_array_release(");
                    emit_temp_name(sb, expr, "target");
                    sb_append(sb, "), ");
                }

                if (expr->as.assign.is_compound &&
                    expr->as.assign.variable &&
                    expr->as.assign.target->type == TYPE_INT) {
                    sb_append(sb, "yl_add_assign_i64(");
                    emit_temp_name(sb, expr, "target"); sb_append(sb, ", ");
                    emit_temp_name(sb, expr, "value"); sb_append(sb, ")");
                } else if (expr->as.assign.is_compound &&
                           expr->as.assign.variable &&
                           expr->as.assign.target->type == TYPE_FLOAT) {
                    sb_append(sb, "yl_add_assign_f64(");
                    emit_temp_name(sb, expr, "target"); sb_append(sb, ", ");
                    emit_temp_name(sb, expr, "value"); sb_append(sb, ")");
                } else {
                    sb_append(sb, "(*");
                    emit_temp_name(sb, expr, "target"); sb_append(sb, " = ");
                    emit_temp_name(sb, expr, "value"); sb_append(sb, ")");
                }
                sb_append(sb, ")");
            } else if (expr->as.assign.is_compound &&
                       expr->as.assign.variable &&
                       expr->as.assign.target && expr->as.assign.target->type == TYPE_INT) {
                sb_append(sb, "yl_add_assign_i64(&(");
                emit_expr(sb, expr->as.assign.target);
                sb_append(sb, "), ");
                emit_expr(sb, expr->as.assign.right);
                sb_append(sb, ")");
            } else if (expr->as.assign.is_compound &&
                       expr->as.assign.variable &&
                       expr->as.assign.target && expr->as.assign.target->type == TYPE_FLOAT) {
                sb_append(sb, "yl_add_assign_f64(&(");
                emit_expr(sb, expr->as.assign.target);
                sb_append(sb, "), ");
                emit_expr(sb, expr->as.assign.right);
                sb_append(sb, ")");
            } else {
                sb_append(sb, "(");
                emit_expr(sb, expr->as.assign.target);
                sb_append(sb, " = ");
                emit_expr(sb, expr->as.assign.right);
                sb_append(sb, ")");
            }
            break;
        }
        case EXPR_CALL: {
            /* move(name) is a compile-time ownership transfer; its runtime
               representation is still the same string pointer. */
            if (!expr->as.call.function &&
                strcmp(expr->as.call.name, "move") == 0 &&
                expr->as.call.count == 1U) {
                Expr *argument = expr->as.call.args[0];
                VarDecl *source = argument && argument->kind == EXPR_NAME ?
                    argument->as.name.variable : NULL;
                if (source && source->type == TYPE_OWNED_STRING) {
                    sb_appendf(sb, "yl_move(&%s)", source->c_name);
                } else if (source && source->type >= TYPE_STRUCT_BASE &&
                           source->type < TYPE_COMPOSITE_BASE) {
                    sb_appendf(sb, "yl_move_struct_%u(&%s)",
                               (unsigned)source->type, source->c_name);
                } else if (source && source->type >= TYPE_COMPOSITE_BASE) {
                    sb_appendf(sb, "yl_array_move(&%s)", source->c_name);
                } else {
                    emit_expr(sb, argument);
                }
                break;
            }
            if (!expr->as.call.function &&
                strcmp(expr->as.call.name, "array.free") == 0 &&
                expr->as.call.count == 1U) {
                Expr *argument = expr->as.call.args[0];
                VarDecl *source = argument && argument->kind == EXPR_NAME ?
                    argument->as.name.variable : NULL;
                if (source) sb_appendf(sb, "yl_array_release(&%s)", source->c_name);
                else sb_append(sb, "false");
                break;
            }
            if (strcmp(expr->as.call.name, "length") == 0 && expr->as.call.count == 1) {
                Expr *arg = expr->as.call.args[0];
                VarDecl *var = arg->kind == EXPR_NAME ? arg->as.name.variable : NULL;
                if (var && var->is_array) {
                    if (var->array_length == 0) sb_appendf(sb, "((int64_t)%s_len)", var->c_name);
                    else sb_appendf(sb, "INT64_C(%zu)", var->array_length);
                } else sb_append(sb, "INT64_C(0)");
                break;
            }
            if (strcmp(expr->as.call.name, "to_string") == 0 && expr->as.call.count == 1) {
                Expr *arg = expr->as.call.args[0];
                switch (arg->type) {
                    case TYPE_STRING: emit_expr(sb, arg); break;
                    case TYPE_BORROWED_STRING:
                        sb_append(sb, "yl_string_own("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_OWNED_STRING:
                        sb_append(sb, "yl_string_own("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_INT: sb_append(sb, "yl_to_string_int("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_FLOAT: sb_append(sb, "yl_to_string_float("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_BOOL: sb_append(sb, "yl_boolstr("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_CHAR: sb_append(sb, "yl_to_string_char("); emit_expr(sb, arg); sb_append(sb, ")"); break;
                    case TYPE_CHR: sb_append(sb, "yl_chr_to_utf8((uint32_t)("); emit_expr(sb, arg); sb_append(sb, "))"); break;
                    case TYPE_BYTE: sb_append(sb, "yl_to_string_int((int64_t)("); emit_expr(sb, arg); sb_append(sb, "))"); break;
                    case TYPE_I8:
                    case TYPE_I16:
                    case TYPE_I32:
                    case TYPE_I64:
                        sb_append(sb, "yl_to_string_int((int64_t)("); emit_expr(sb, arg); sb_append(sb, "))"); break;
                    case TYPE_U8:
                    case TYPE_U16:
                    case TYPE_U32:
                    case TYPE_U64:
                        sb_append(sb, "yl_to_string_uint((uint64_t)("); emit_expr(sb, arg); sb_append(sb, "))"); break;
                    default: sb_append(sb, "\"\""); break;
                }
                break;
            }
            if (strcmp(expr->as.call.name, "byte") == 0 && expr->as.call.count == 1U) {
                Expr *argument = expr->as.call.args[0];
                sb_append(sb, is_unsigned_fixed_codegen(argument->type) ?
                          "yl_to_byte_unsigned((uint64_t)(" :
                          "yl_to_byte((int64_t)(");
                emit_expr(sb, argument);
                sb_append(sb, "))");
                break;
            }
            if (expr->as.call.count == 1U &&
                (strcmp(expr->as.call.name, "i8") == 0 ||
                 strcmp(expr->as.call.name, "i16") == 0 ||
                 strcmp(expr->as.call.name, "i32") == 0 ||
                 strcmp(expr->as.call.name, "i64") == 0 ||
                 strcmp(expr->as.call.name, "u8") == 0 ||
                 strcmp(expr->as.call.name, "u16") == 0 ||
                 strcmp(expr->as.call.name, "u32") == 0 ||
                 strcmp(expr->as.call.name, "u64") == 0)) {
                Expr *argument = expr->as.call.args[0];
                bool input_unsigned = is_unsigned_fixed_codegen(argument->type);
                bool target_unsigned = expr->as.call.name[0] == 'u';
                if (input_unsigned) {
                    sb_append(sb, target_unsigned ?
                              "yl_fixed_u_from_unsigned((uint64_t)(" :
                              "yl_fixed_s_from_unsigned((uint64_t)(");
                } else {
                    sb_append(sb, target_unsigned ?
                              "yl_fixed_u_from_int((int64_t)(" :
                              "yl_fixed_s_from_int((int64_t)(");
                }
                emit_expr(sb, argument);
                sb_append(sb, ")");
                if (strcmp(expr->as.call.name, "i8") == 0)
                    sb_append(sb, input_unsigned ? ", INT8_MAX" : ", INT8_MIN, INT8_MAX");
                else if (strcmp(expr->as.call.name, "i16") == 0)
                    sb_append(sb, input_unsigned ? ", INT16_MAX" : ", INT16_MIN, INT16_MAX");
                else if (strcmp(expr->as.call.name, "i32") == 0)
                    sb_append(sb, input_unsigned ? ", INT32_MAX" : ", INT32_MIN, INT32_MAX");
                else if (strcmp(expr->as.call.name, "i64") == 0)
                    sb_append(sb, input_unsigned ? ", INT64_MAX" : ", INT64_MIN, INT64_MAX");
                else if (strcmp(expr->as.call.name, "u8") == 0) sb_append(sb, ", UINT8_MAX");
                else if (strcmp(expr->as.call.name, "u16") == 0) sb_append(sb, ", UINT16_MAX");
                else if (strcmp(expr->as.call.name, "u32") == 0) sb_append(sb, ", UINT32_MAX");
                else sb_append(sb, ", UINT64_MAX");
                sb_append(sb, ")");
                break;
            }
            if (strcmp(expr->as.call.name, "io.read_bytes") == 0 ||
                strcmp(expr->as.call.name, "io.write_bytes") == 0 ||
                strcmp(expr->as.call.name, "io.stream_read") == 0 ||
                strcmp(expr->as.call.name, "io.stream_write") == 0) {
                bool stream = strncmp(expr->as.call.name, "io.stream_", 10U) == 0;
                bool read = strcmp(expr->as.call.name, "io.read_bytes") == 0 ||
                            strcmp(expr->as.call.name, "io.stream_read") == 0;
                Expr *buffer_arg = expr->as.call.args[stream ? 1U : 2U];
                VarDecl *buffer = buffer_arg->kind == EXPR_NAME ? buffer_arg->as.name.variable : NULL;
                sb_append(sb, read ? (stream ? "yl_binary_stream_read(" : "yl_binary_read_bytes(") :
                                      (stream ? "yl_binary_stream_write(" : "yl_binary_write_bytes("));
                for (size_t i = 0; i < (stream ? 1U : 2U); i++) {
                    if (i) sb_append(sb, ", ");
                    emit_expr(sb, expr->as.call.args[i]);
                }
                sb_append(sb, ", ");
                emit_expr(sb, buffer_arg);
                sb_append(sb, ", ");
                if (buffer && buffer->array_length > 0U)
                    sb_appendf(sb, "((size_t)%zu)", buffer->array_length);
                else if (buffer)
                    sb_appendf(sb, "((size_t)%s_len)", buffer->c_name);
                else
                    sb_append(sb, "((size_t)0)");
                sb_append(sb, ")");
                break;
            }
            if (strcmp(expr->as.call.name, "to_float") == 0 && expr->as.call.count == 1) {
                sb_append(sb, "((double)("); emit_expr(sb, expr->as.call.args[0]); sb_append(sb, "))");
                break;
            }
            if (strcmp(expr->as.call.name, "to_int") == 0 && expr->as.call.count == 1) {
                sb_append(sb, "yl_to_int("); emit_expr(sb, expr->as.call.args[0]); sb_append(sb, ")");
                break;
            }
            if (strcmp(expr->as.call.name, "ptr.address_of") == 0 ||
                strcmp(expr->as.call.name, "ptr.address_of_mut") == 0) {
                Expr *arg = expr->as.call.args[0];
                sb_append(sb, "&(");
                emit_expr(sb, arg);
                sb_append(sb, ")");
                break;
            }
            if (strcmp(expr->as.call.name, "ptr.deref") == 0) {
                Expr *pointer = expr->as.call.args[0];
                if (pointer->type >= TYPE_COMPOSITE_BASE) {
                    sb_appendf(sb, "(*yl_raw_ptr_check_%u(", (unsigned)pointer->type);
                    emit_expr(sb, pointer);
                    sb_append(sb, ", \"null pointer dereference\"))");
                } else {
                    sb_append(sb, "(*(");
                    sb_append(sb, pointer->type == TYPE_MUT_RAW_PTR_INT ?
                        "yl_mut_ptr_require_nonnull(" : "yl_ptr_require_nonnull(");
                    emit_expr(sb, pointer);
                    sb_append(sb, ")))");
                }
                break;
            }
            if (strcmp(expr->as.call.name, "ptr.write") == 0) {
                bool sequence = call_needs_sequence(expr);
                Expr *pointer = expr->as.call.args[0];
                Expr *value = expr->as.call.args[1];
                if (sequence) {
                    sb_append(sb, "(");
                    emit_temp_assignment(sb, expr, "arg0", pointer);
                    sb_append(sb, ", ");
                    emit_temp_assignment(sb, expr, "arg1", value);
                    sb_append(sb, ", ");
                }
                if (pointer->type >= TYPE_COMPOSITE_BASE) {
                    sb_appendf(sb, "(*(yl_raw_ptr_check_%u(", (unsigned)pointer->type);
                    if (sequence) emit_temp_name(sb, expr, "arg0");
                    else emit_expr(sb, pointer);
                    sb_append(sb, ", \"null pointer write\")) = ");
                } else {
                    sb_append(sb, "(*(yl_mut_ptr_require_nonnull(");
                    if (sequence) emit_temp_name(sb, expr, "arg0");
                    else emit_expr(sb, pointer);
                    sb_append(sb, ")) = ");
                }
                if (sequence) emit_temp_name(sb, expr, "arg1");
                else emit_expr(sb, value);
                sb_append(sb, ")");
                if (sequence) sb_append(sb, ")");
                break;
            }
            if (strcmp(expr->as.call.name, "ptr.offset") == 0) {
                bool sequence = call_needs_sequence(expr);
                Expr *pointer = expr->as.call.args[0];
                Expr *offset = expr->as.call.args[1];
                if (sequence) {
                    sb_append(sb, "(");
                    emit_temp_assignment(sb, expr, "arg0", pointer);
                    sb_append(sb, ", ");
                    emit_temp_assignment(sb, expr, "arg1", offset);
                    sb_append(sb, ", ");
                }
                sb_append(sb, "(");
                if (pointer->type >= TYPE_COMPOSITE_BASE) {
                    sb_appendf(sb, "yl_raw_ptr_check_%u(", (unsigned)pointer->type);
                    if (sequence) emit_temp_name(sb, expr, "arg0");
                    else emit_expr(sb, pointer);
                    sb_append(sb, ", \"null pointer arithmetic\")");
                } else {
                    sb_append(sb, pointer->type == TYPE_MUT_RAW_PTR_INT ?
                        "yl_mut_ptr_require_nonnull_for_offset(" :
                        "yl_ptr_require_nonnull_for_offset(");
                    if (sequence) emit_temp_name(sb, expr, "arg0");
                    else emit_expr(sb, pointer);
                    sb_append(sb, ")");
                }
                sb_append(sb, " + ");
                if (sequence) emit_temp_name(sb, expr, "arg1");
                else emit_expr(sb, offset);
                sb_append(sb, ")");
                if (sequence) sb_append(sb, ")");
                break;
            }
            bool sequence = call_needs_sequence(expr);
            if (sequence) {
                sb_append(sb, "(");
                bool wrote_assignment = false;
                for (size_t i = 0; i < expr->as.call.count; i++) {
                    if (call_argument_is_array(expr, i)) continue;
                    if (wrote_assignment) sb_append(sb, ", ");
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "arg%zu", i);
                    emit_temp_assignment(sb, expr, suffix, expr->as.call.args[i]);
                    wrote_assignment = true;
                }
                sb_append(sb, ", ");
            }

            const char *builtin_name = builtin_c_name(expr->as.call.name);
            sb_append(sb, expr->as.call.function ? expr->as.call.function->c_name :
                         (builtin_name ? builtin_name : "yl_missing_function"));
            sb_append(sb, "(");
            if (expr->as.call.count == 0U &&
                (strcmp(expr->as.call.name, "terminal.read_line") == 0 ||
                 strcmp(expr->as.call.name, "terminal.read_int") == 0 ||
                 strcmp(expr->as.call.name, "terminal.read_float") == 0 ||
                 strcmp(expr->as.call.name, "terminal.read_bool") == 0 ||
                 strcmp(expr->as.call.name, "input.int") == 0 ||
                 strcmp(expr->as.call.name, "input.float") == 0 ||
                 strcmp(expr->as.call.name, "input.string") == 0 ||
                 strcmp(expr->as.call.name, "input.bool") == 0)) {
                sb_append(sb, "NULL");
            }
            for (size_t i = 0; i < expr->as.call.count; i++) {
                if (i) sb_append(sb, ", ");
                Expr *arg = expr->as.call.args[i];
                bool array_param = call_argument_is_array(expr, i);
                bool borrowed_array_handle = i == 0U && expr->array_owner_is_reference;
                if (sequence && !array_param) {
                    char suffix[32];
                    (void)snprintf(suffix, sizeof(suffix), "arg%zu", i);
                    if (borrowed_array_handle) {
                        sb_append(sb, "(*(");
                        emit_temp_name(sb, expr, suffix);
                        sb_append(sb, "))");
                    } else {
                        emit_temp_name(sb, expr, suffix);
                    }
                } else if (borrowed_array_handle) {
                    sb_append(sb, "(*(");
                    emit_expr(sb, arg);
                    sb_append(sb, "))");
                } else {
                    emit_expr(sb, arg);
                }
                if (array_param) {
                    VarDecl *var = arg->kind == EXPR_NAME ? arg->as.name.variable : NULL;
                    sb_append(sb, ", ");
                    if (var && var->is_array && var->array_length == 0)
                        sb_appendf(sb, "%s_len", var->c_name);
                    else if (var && var->is_array)
                        sb_appendf(sb, "((size_t)%zu)", var->array_length);
                    else
                        sb_append(sb, "((size_t)0)");
                }
            }
            sb_append(sb, ")");
            if (sequence) sb_append(sb, ")");
            break;
        }
        case EXPR_UNARY: {
            TokenType op = expr->as.unary.op.type;
            if (op == TOKEN_AMPERSAND) {
                sb_append(sb, "(&(");
                emit_expr(sb, expr->as.unary.right);
                sb_append(sb, "))");
            } else if (op == TOKEN_STAR) {
                sb_append(sb, "(*(");
                emit_expr(sb, expr->as.unary.right);
                sb_append(sb, "))");
            } else if (op == TOKEN_AWAIT) {
                sb_append(sb, "yl_http_await((int64_t)(");
                emit_expr(sb, expr->as.unary.right);
                sb_append(sb, "))");
            } else if (expr->is_min_int) {
                sb_append(sb, "INT64_MIN");
            } else if (op == TOKEN_MINUS && is_fixed_integer_codegen(expr->type) &&
                       !is_unsigned_fixed_codegen(expr->type)) {
                if (expr->as.unary.right && expr->as.unary.right->kind == EXPR_INT) {
                    sb_append(sb, "((");
                    sb_append(sb, c_base_type(NULL, expr->type));
                    sb_append(sb, ")(-INT64_C(");
                    sb_append_n(sb, expr->as.unary.right->token.start,
                                 expr->as.unary.right->token.length);
                    sb_append(sb, ")))");
                } else {
                    sb_append(sb, "yl_fixed_s_neg(");
                    emit_expr(sb, expr->as.unary.right);
                    sb_append(sb, ", ");
                    switch (expr->type) {
                        case TYPE_I8: sb_append(sb, "INT8_MIN, INT8_MAX"); break;
                        case TYPE_I16: sb_append(sb, "INT16_MIN, INT16_MAX"); break;
                        case TYPE_I32: sb_append(sb, "INT32_MIN, INT32_MAX"); break;
                        case TYPE_I64: sb_append(sb, "INT64_MIN, INT64_MAX"); break;
                        default: sb_append(sb, "INT64_MIN, INT64_MAX"); break;
                    }
                    sb_append(sb, ")");
                }
            } else if (op == TOKEN_TILDE) {
                if (is_fixed_integer_codegen(expr->type)) {
                    sb_append(sb, "((");
                    sb_append(sb, c_base_type(NULL, expr->type));
                    sb_append(sb, ")~(");
                    emit_expr(sb, expr->as.unary.right);
                    sb_append(sb, "))");
                } else {
                    sb_append(sb, "(~");
                    emit_expr(sb, expr->as.unary.right);
                    sb_append(sb, ")");
                }
            } else if (op == TOKEN_MINUS && expr->type == TYPE_INT) {
                sb_append(sb, "yl_neg_i64("); emit_expr(sb, expr->as.unary.right); sb_append(sb, ")");
            } else {
                sb_append(sb, "(");
                if (op == TOKEN_MINUS) sb_append(sb, "-"); else sb_append(sb, "!");
                emit_expr(sb, expr->as.unary.right); sb_append(sb, ")");
            }
            break;
        }
        case EXPR_BINARY: {
            Expr *left = expr->as.binary.left;
            Expr *right = expr->as.binary.right;
            TokenType op = expr->as.binary.op.type;
            if (binary_needs_sequence(expr)) {
                sb_append(sb, "(");
                emit_temp_assignment(sb, expr, "left", left);
                sb_append(sb, ", ");
                emit_temp_assignment(sb, expr, "right", right);
                sb_append(sb, ", ");
                emit_binary_operation_with_temps(sb, expr);
                sb_append(sb, ")");
            } else if (is_fixed_integer_codegen(expr->type) &&
                       is_unsigned_fixed_codegen(expr->type) &&
                       (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                        op == TOKEN_SLASH || op == TOKEN_PERCENT ||
                        op == TOKEN_SHIFT_LEFT || op == TOKEN_SHIFT_RIGHT)) {
                const char *helper = op == TOKEN_PLUS ? "yl_fixed_u_add" :
                                     op == TOKEN_MINUS ? "yl_fixed_u_sub" :
                                     op == TOKEN_STAR ? "yl_fixed_u_mul" :
                                     op == TOKEN_SLASH ? "yl_fixed_u_div" :
                                     op == TOKEN_PERCENT ? "yl_fixed_u_mod" :
                                     op == TOKEN_SHIFT_LEFT ? "yl_fixed_u_shift_left" :
                                                               "yl_fixed_u_shift_right";
                sb_append(sb, helper); sb_append(sb, "(");
                sb_append(sb, "(uint64_t)("); emit_expr(sb, left); sb_append(sb, "), ");
                sb_append(sb, "(uint64_t)("); emit_expr(sb, right); sb_append(sb, ")");
                if (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                    op == TOKEN_SHIFT_LEFT)
                    append_fixed_bounds(sb, expr->type);
                sb_append(sb, ")");
            } else if (is_fixed_integer_codegen(expr->type) &&
                       (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                        op == TOKEN_SLASH || op == TOKEN_PERCENT ||
                        op == TOKEN_SHIFT_LEFT || op == TOKEN_SHIFT_RIGHT)) {
                const char *helper = op == TOKEN_PLUS ? "yl_fixed_s_add" :
                                     op == TOKEN_MINUS ? "yl_fixed_s_sub" :
                                     op == TOKEN_STAR ? "yl_fixed_s_mul" :
                                     op == TOKEN_SLASH ? "yl_fixed_s_div" :
                                     op == TOKEN_PERCENT ? "yl_fixed_s_mod" :
                                     op == TOKEN_SHIFT_LEFT ? "yl_fixed_s_shift_left" :
                                                               "yl_fixed_s_shift_right";
                sb_append(sb, helper); sb_append(sb, "(");
                emit_expr(sb, left); sb_append(sb, ", ");
                emit_expr(sb, right);
                if (op == TOKEN_PLUS || op == TOKEN_MINUS || op == TOKEN_STAR ||
                    op == TOKEN_SLASH || op == TOKEN_SHIFT_LEFT)
                    append_fixed_bounds(sb, expr->type);
                sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_SHIFT_LEFT) {
                sb_append(sb, "yl_shift_left_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_SHIFT_RIGHT) {
                sb_append(sb, "yl_shift_right_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_PLUS) {
                sb_append(sb, "yl_add_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_MINUS) {
                sb_append(sb, "yl_sub_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_STAR) {
                sb_append(sb, "yl_mul_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_SLASH) {
                sb_append(sb, "yl_div_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (expr->type == TYPE_INT && op == TOKEN_PERCENT) {
                sb_append(sb, "yl_mod_i64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (left->type == TYPE_FLOAT && op == TOKEN_SLASH) {
                sb_append(sb, "yl_div_f64("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right); sb_append(sb, ")");
            } else if (is_c_string_type(left->type) && is_c_string_type(right->type) &&
                       (op == TOKEN_LESS || op == TOKEN_LESS_EQUAL ||
                        op == TOKEN_GREATER || op == TOKEN_GREATER_EQUAL)) {
                sb_append(sb, "(strcmp("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right);
                sb_append(sb, ") ");
                switch (op) {
                    case TOKEN_LESS: sb_append(sb, "< 0)"); break;
                    case TOKEN_LESS_EQUAL: sb_append(sb, "<= 0)"); break;
                    case TOKEN_GREATER: sb_append(sb, "> 0)"); break;
                    case TOKEN_GREATER_EQUAL: sb_append(sb, ">= 0)"); break;
                    default: sb_append(sb, "0)"); break;
                }
            } else if ((op == TOKEN_EQUAL_EQUAL || op == TOKEN_BANG_EQUAL) &&
                       is_c_string_type(left->type) && is_c_string_type(right->type)) {
                sb_append(sb, "(strcmp("); emit_expr(sb, left); sb_append(sb, ", "); emit_expr(sb, right);
                sb_append(sb, ") "); sb_append(sb, op == TOKEN_EQUAL_EQUAL ? "== 0)" : "!= 0)");
            } else if ((op == TOKEN_EQUAL_EQUAL || op == TOKEN_BANG_EQUAL) &&
                       left->type >= TYPE_COMPOSITE_BASE &&
                       !expr->is_raw_pointer_comparison) {
                /* Tuple equality is emitted by the constructor-free generated helper.
                   Wrap the call: control-flow emission relies on binary expressions
                   carrying their own parentheses. */
                sb_append(sb, "(");
                sb_appendf(sb, "%syl_tuple_eq_%u(",
                           op == TOKEN_BANG_EQUAL ? "!" : "",
                           (unsigned)left->type);
                emit_expr(sb, left); sb_append(sb, ", ");
                emit_expr(sb, right); sb_append(sb, ")");
                sb_append(sb, ")");
            } else {
                sb_append(sb, "("); emit_expr(sb, left); sb_append(sb, " ");
                switch (op) {
                    case TOKEN_PLUS: sb_append(sb, "+"); break;
                    case TOKEN_MINUS: sb_append(sb, "-"); break;
                    case TOKEN_STAR: sb_append(sb, "*"); break;
                    case TOKEN_SLASH: sb_append(sb, "/"); break;
                    case TOKEN_PERCENT: sb_append(sb, "%"); break;
                    case TOKEN_EQUAL_EQUAL: sb_append(sb, "=="); break;
                    case TOKEN_BANG_EQUAL: sb_append(sb, "!="); break;
                    case TOKEN_LESS: sb_append(sb, "<"); break;
                    case TOKEN_LESS_EQUAL: sb_append(sb, "<="); break;
                    case TOKEN_GREATER: sb_append(sb, ">"); break;
                    case TOKEN_GREATER_EQUAL: sb_append(sb, ">="); break;
                    case TOKEN_AND: sb_append(sb, "&&"); break;
                    case TOKEN_OR: sb_append(sb, "||"); break;
                    case TOKEN_AMPERSAND: sb_append(sb, "&"); break;
                    case TOKEN_PIPE: sb_append(sb, "|"); break;
                    case TOKEN_CARET: sb_append(sb, "^"); break;
                    case TOKEN_SHIFT_LEFT: sb_append(sb, "<<"); break;
                    case TOKEN_SHIFT_RIGHT: sb_append(sb, ">>"); break;
                    default: sb_append(sb, "?"); break;
                }
                sb_append(sb, " "); emit_expr(sb, right); sb_append(sb, ")");
            }
            break;
        }
    }
}

static void emit_var_type(Compiler *compiler, FILE *out, VarDecl *var, bool global)
{
    if (global) fputs("static ", out);
    if (var->is_const && !is_c_string_type(var->type) &&
        var->type != TYPE_RAW_PTR_INT && var->type != TYPE_MUT_RAW_PTR_INT)
        fputs("const ", out);
    fputs(c_base_type(compiler, var->type), out);
    if (var->is_const && is_c_string_type(var->type)) fputs(" const", out);
}

static void emit_expr_to_file(FILE *out, Expr *expr)
{
    StringBuilder sb;
    sb_init(&sb);
    emit_expr(&sb, expr);
    fputs(sb.data ? sb.data : "0", out);
    sb_destroy(&sb);
}

/* Binary expressions already carry their own grouping parentheses. Avoid
   wrapping them twice in control-flow conditions, which Clang diagnoses. */
static void emit_condition_to_file(FILE *out, Expr *condition)
{
    if (condition && condition->kind == EXPR_BINARY) {
        emit_expr_to_file(out, condition);
        return;
    }
    fputc('(', out);
    emit_expr_to_file(out, condition);
    fputc(')', out);
}

/* Global initializers must stay within C's constant-expression rules.
   Runtime checked arithmetic helpers such as yl_neg_i64() are not valid here. */
static void emit_constant_initializer(StringBuilder *sb, Expr *expr)
{
    if (!expr) {
        sb_append(sb, "0");
        return;
    }
    if (expr->kind == EXPR_UNARY && expr->as.unary.op.type == TOKEN_MINUS) {
        if (expr->is_min_int) {
            sb_append(sb, "INT64_MIN");
        } else {
            sb_append(sb, "(-");
            emit_constant_initializer(sb, expr->as.unary.right);
            sb_append(sb, ")");
        }
        return;
    }
    if (expr->kind == EXPR_BINARY) {
        TokenType op = expr->as.binary.op.type;
        const char *operator_text = NULL;
        switch (op) {
            case TOKEN_PLUS: operator_text = " + "; break;
            case TOKEN_MINUS: operator_text = " - "; break;
            case TOKEN_STAR: operator_text = " * "; break;
            case TOKEN_SLASH: operator_text = " / "; break;
            case TOKEN_PERCENT: operator_text = " % "; break;
            case TOKEN_AMPERSAND: operator_text = " & "; break;
            case TOKEN_PIPE: operator_text = " | "; break;
            case TOKEN_CARET: operator_text = " ^ "; break;
            case TOKEN_SHIFT_LEFT:
                sb_append(sb, "((int64_t)((uint64_t)(");
                emit_constant_initializer(sb, expr->as.binary.left);
                sb_append(sb, ") << (unsigned)(");
                emit_constant_initializer(sb, expr->as.binary.right);
                sb_append(sb, ")))");
                return;
            case TOKEN_SHIFT_RIGHT:
                sb_append(sb, "((int64_t)(((uint64_t)(");
                emit_constant_initializer(sb, expr->as.binary.left);
                sb_append(sb, ") >> (unsigned)(");
                emit_constant_initializer(sb, expr->as.binary.right);
                sb_append(sb, ")) | ((");
                emit_constant_initializer(sb, expr->as.binary.left);
                sb_append(sb, ") < 0 ? ~(UINT64_MAX >> (unsigned)(");
                emit_constant_initializer(sb, expr->as.binary.right);
                sb_append(sb, ")) : UINT64_C(0))))");
                return;
            case TOKEN_EQUAL_EQUAL: operator_text = " == "; break;
            case TOKEN_BANG_EQUAL: operator_text = " != "; break;
            case TOKEN_LESS: operator_text = " < "; break;
            case TOKEN_LESS_EQUAL: operator_text = " <= "; break;
            case TOKEN_GREATER: operator_text = " > "; break;
            case TOKEN_GREATER_EQUAL: operator_text = " >= "; break;
            case TOKEN_AND: operator_text = " && "; break;
            case TOKEN_OR: operator_text = " || "; break;
            default: break;
        }
        if (operator_text) {
            sb_append(sb, "(");
            emit_constant_initializer(sb, expr->as.binary.left);
            sb_append(sb, operator_text);
            emit_constant_initializer(sb, expr->as.binary.right);
            sb_append(sb, ")");
            return;
        }
    }
    if (expr->kind == EXPR_ARRAY) {
        sb_append(sb, "{");
        for (size_t i = 0; i < expr->as.array.count; i++) {
            if (i) sb_append(sb, ", ");
            emit_constant_initializer(sb, expr->as.array.items[i]);
        }
        sb_append(sb, "}");
        return;
    }
    if (expr->kind == EXPR_TUPLE) {
        sb_append(sb, "(");
        if (expr->type >= TYPE_COMPOSITE_BASE) sb_appendf(sb, "yl_type_%u", (unsigned)expr->type);
        else sb_append(sb, c_base_type(NULL, expr->type));
        sb_append(sb, "){");
        for (size_t i = 0; i < expr->as.tuple.count; i++) {
            if (i) sb_append(sb, ", ");
            sb_appendf(sb, ".yl_t_%zu = ", i);
            emit_constant_initializer(sb, expr->as.tuple.items[i]);
        }
        sb_append(sb, "}");
        return;
    }
    emit_expr(sb, expr);
}

static void emit_global_initializer_to_file(FILE *out, Expr *expr)
{
    StringBuilder sb;
    sb_init(&sb);
    emit_constant_initializer(&sb, expr);
    fputs(sb.data ? sb.data : "0", out);
    sb_destroy(&sb);
}

static void emit_indent(FILE *out, unsigned indent)
{
    for (unsigned i = 0; i < indent; i++) fputs("    ", out);
}

static void emit_print_value(FILE *out, Compiler *compiler, Expr *expr,
                             unsigned indent)
{
    emit_indent(out, indent);
    if (ylang_type_is_raw_pointer(compiler, expr->type)) {
        fputs("printf(\"%p\", (const void *)(", out);
        emit_expr_to_file(out, expr);
        fputs("));\\n", out);
        return;
    }
    switch (expr->type) {
        case TYPE_STRING:
        case TYPE_BORROWED_STRING:
        case TYPE_OWNED_STRING:
            fputs("fputs((const char *)(", out); emit_expr_to_file(out, expr);
            fputs("), stdout);\n", out); break;
        case TYPE_BOOL:
            fputs("fputs(yl_boolstr(", out); emit_expr_to_file(out, expr);
            fputs("), stdout);\n", out); break;
        case TYPE_CHAR:
            fputs("printf(\"%c\", (int)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_CHR:
            fputs("yl_chr_write((uint32_t)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_BYTE:
            fputs("printf(\"%u\", (unsigned)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_I8:
        case TYPE_I16:
            fputs("printf(\"%d\", (int)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_I32:
            fputs("printf(\"%" PRId32 "\", (int32_t)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_I64:
            fputs("printf(\"%lld\", (long long)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_U8:
        case TYPE_U16:
            fputs("printf(\"%u\", (unsigned)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_U32:
            fputs("printf(\"%" PRIu32 "\", (uint32_t)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_U64:
            fputs("printf(\"%" PRIu64 "\", (uint64_t)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_RAW_PTR_INT:
        case TYPE_MUT_RAW_PTR_INT:
            fputs("printf(\"%p\", (const void *)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_FLOAT:
            fputs("printf(\"%.17g\", (double)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_INT:
        case TYPE_HTTP_TASK:
        case TYPE_HTTP_STREAM:
            fputs("printf(\"%lld\", (long long)(", out); emit_expr_to_file(out, expr);
            fputs("));\n", out); break;
        case TYPE_VOID: case TYPE_ERROR:
            fputs("(void)0;\n", out); break;
        default:
            fputs("(void)0;\n", out); break;
    }
}

static void emit_fstring_print(FILE *out, Compiler *compiler, Expr *expr,
                               unsigned indent)
{
    for (size_t i = 0; i < expr->as.fstring.count; i++) {
        FPart *part = &expr->as.fstring.parts[i];
        if (part->text && part->text[0]) {
            StringBuilder quoted;
            sb_init(&quoted);
            append_c_quoted(&quoted, part->text);
            emit_indent(out, indent);
            fprintf(out, "fputs(%s, stdout);\n", quoted.data ? quoted.data : "\"\"");
            sb_destroy(&quoted);
        } else if (part->expression) {
            if (part->expression->type == TYPE_CHAR) {
                /* Route char interpolation through yl_format so a NUL character
                   fails instead of being written as a silent terminator. */
                StringBuilder formatted;
                sb_init(&formatted);
                sb_append(&formatted, "fputs(yl_format(\"%c\", (int)(");
                emit_expr(&formatted, part->expression);
                sb_append(&formatted, ")), stdout);\n");
                emit_indent(out, indent);
                if (formatted.data) fputs(formatted.data, out);
                sb_destroy(&formatted);
            } else {
                emit_print_value(out, compiler, part->expression, indent);
            }
        }
    }
}

typedef struct {
    VarDecl **vars;
    size_t count;
} OwnedScopeFrame;

typedef struct {
    Compiler *compiler;
    Function *function;
    FILE *out;
    OwnedScopeFrame *scopes;
    size_t scope_count;
    size_t scope_capacity;
    size_t *loop_marks;
    size_t loop_count;
    size_t loop_capacity;
    size_t *break_marks;
    size_t break_count;
    size_t break_capacity;
    unsigned statement_depth;
} CodegenContext;

static void emit_stmt(CodegenContext *ctx, Stmt *stmt, unsigned indent);
static void emit_control_body(CodegenContext *ctx, Stmt *body, unsigned indent);

static void codegen_fatal_out_of_memory(void)
{
    fputs("ylang: out of memory while preparing owned-string cleanup\n", stderr);
    exit(70);
}

static bool codegen_is_managed_resource(Compiler *compiler, VarDecl *var)
{
    return var && (var->type == TYPE_OWNED_STRING ||
                   ylang_type_is_dynamic_array(compiler, var->type) ||
                   (ylang_type_is_struct(compiler, var->type) &&
                    ylang_type_contains_owned_storage(compiler, var->type)));
}

static OwnedScopeFrame make_owned_scope_frame(Compiler *compiler, Stmt *scope_stmt)
{
    OwnedScopeFrame frame = { .vars = NULL, .count = 0U };
    if (!scope_stmt) return frame;
    if (scope_stmt->kind == STMT_VAR) {
        if (codegen_is_managed_resource(compiler, scope_stmt->as.variable))
            frame.count = 1U;
    } else if (scope_stmt->kind == STMT_BLOCK) {
        for (size_t i = 0; i < scope_stmt->as.block.count; i++) {
            Stmt *item = scope_stmt->as.block.items[i];
            if (item && item->kind == STMT_VAR &&
                codegen_is_managed_resource(compiler, item->as.variable)) {
                frame.count++;
            }
        }
    }
    if (frame.count == 0U) return frame;
    if (frame.count > SIZE_MAX / sizeof(*frame.vars)) codegen_fatal_out_of_memory();
    frame.vars = malloc(frame.count * sizeof(*frame.vars));
    if (!frame.vars) codegen_fatal_out_of_memory();
    size_t index = 0U;
    if (scope_stmt->kind == STMT_VAR) {
        frame.vars[index++] = scope_stmt->as.variable;
    } else {
        for (size_t i = 0; i < scope_stmt->as.block.count; i++) {
            Stmt *item = scope_stmt->as.block.items[i];
            if (item && item->kind == STMT_VAR &&
                codegen_is_managed_resource(compiler, item->as.variable)) {
                frame.vars[index++] = item->as.variable;
            }
        }
    }
    return frame;
}

static void push_owned_scope(CodegenContext *ctx, Stmt *scope_stmt)
{
    if (ctx->scope_count == ctx->scope_capacity) {
        size_t capacity = ctx->scope_capacity ? ctx->scope_capacity * 2U : 8U;
        if (capacity < ctx->scope_capacity ||
            capacity > SIZE_MAX / sizeof(*ctx->scopes)) codegen_fatal_out_of_memory();
        OwnedScopeFrame *grown = realloc(ctx->scopes, capacity * sizeof(*grown));
        if (!grown) codegen_fatal_out_of_memory();
        ctx->scopes = grown;
        ctx->scope_capacity = capacity;
    }
    ctx->scopes[ctx->scope_count++] = make_owned_scope_frame(ctx->compiler, scope_stmt);
}

static void emit_cleanup_scope_frame(CodegenContext *ctx,
                                     const OwnedScopeFrame *frame,
                                     unsigned indent)
{
    for (size_t i = frame->count; i > 0U; i--) {
        VarDecl *var = frame->vars[i - 1U];
        emit_indent(ctx->out, indent);
        if (var->type == TYPE_OWNED_STRING && var->is_array) {
            for (size_t element = var->array_length; element > 0U; element--) {
                emit_indent(ctx->out, indent);
                fprintf(ctx->out, "yl_release(%s[%zu]);\n",
                        var->c_name, element - 1U);
                emit_indent(ctx->out, indent);
                fprintf(ctx->out, "%s[%zu] = NULL;\n",
                        var->c_name, element - 1U);
            }
        } else if (ylang_type_is_dynamic_array(ctx->compiler, var->type)) {
            fprintf(ctx->out, "(void)yl_array_release(&%s);\n", var->c_name);
        } else if (ylang_type_is_struct(ctx->compiler, var->type) &&
                   ylang_type_contains_owned_storage(ctx->compiler, var->type)) {
            fprintf(ctx->out, "yl_drop_struct_%u(&%s);\n",
                    (unsigned)var->type, var->c_name);
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "%s = (%s){0};\n",
                    var->c_name, c_base_type(ctx->compiler, var->type));
        } else {
            fprintf(ctx->out, "yl_release(%s);\n", var->c_name);
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "%s = NULL;\n", var->c_name);
        }
    }
}

static void pop_owned_scope(CodegenContext *ctx, unsigned indent, bool emit_cleanup)
{
    if (ctx->scope_count == 0U) return;
    OwnedScopeFrame *frame = &ctx->scopes[ctx->scope_count - 1U];
    if (emit_cleanup) emit_cleanup_scope_frame(ctx, frame, indent);
    free(frame->vars);
    frame->vars = NULL;
    frame->count = 0U;
    ctx->scope_count--;
}

static void push_loop_mark(CodegenContext *ctx)
{
    if (ctx->loop_count == ctx->loop_capacity) {
        size_t capacity = ctx->loop_capacity ? ctx->loop_capacity * 2U : 8U;
        if (capacity < ctx->loop_capacity ||
            capacity > SIZE_MAX / sizeof(*ctx->loop_marks)) codegen_fatal_out_of_memory();
        size_t *grown = realloc(ctx->loop_marks, capacity * sizeof(*grown));
        if (!grown) codegen_fatal_out_of_memory();
        ctx->loop_marks = grown;
        ctx->loop_capacity = capacity;
    }
    ctx->loop_marks[ctx->loop_count++] = ctx->scope_count;
}

static void pop_loop_mark(CodegenContext *ctx)
{
    if (ctx->loop_count > 0U) ctx->loop_count--;
}

static void push_break_mark(CodegenContext *ctx)
{
    if (ctx->break_count == ctx->break_capacity) {
        size_t capacity = ctx->break_capacity ? ctx->break_capacity * 2U : 8U;
        if (capacity < ctx->break_capacity ||
            capacity > SIZE_MAX / sizeof(*ctx->break_marks)) codegen_fatal_out_of_memory();
        size_t *grown = realloc(ctx->break_marks, capacity * sizeof(*grown));
        if (!grown) codegen_fatal_out_of_memory();
        ctx->break_marks = grown;
        ctx->break_capacity = capacity;
    }
    ctx->break_marks[ctx->break_count++] = ctx->scope_count;
}

static void pop_break_mark(CodegenContext *ctx)
{
    if (ctx->break_count > 0U) ctx->break_count--;
}

static void emit_cleanup_to_break_mark(CodegenContext *ctx, unsigned indent)
{
    if (ctx->break_count == 0U) return;
    size_t mark = ctx->break_marks[ctx->break_count - 1U];
    for (size_t i = ctx->scope_count; i > mark; i--) {
        emit_cleanup_scope_frame(ctx, &ctx->scopes[i - 1U], indent);
    }
}

static void emit_cleanup_to_loop_mark(CodegenContext *ctx, unsigned indent)
{
    if (ctx->loop_count == 0U) return;
    size_t mark = ctx->loop_marks[ctx->loop_count - 1U];
    for (size_t i = ctx->scope_count; i > mark; i--) {
        emit_cleanup_scope_frame(ctx, &ctx->scopes[i - 1U], indent);
    }
}

static void emit_cleanup_function_owned(CodegenContext *ctx, unsigned indent)
{
    /* Owned parameters belong to the callee and are released after locals. */
    for (size_t i = ctx->function->param_count; i > 0U; i--) {
        VarDecl *param = ctx->function->params[i - 1U];
        if (param->type == TYPE_OWNED_STRING) {
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "yl_release(%s);\n", param->c_name);
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "%s = NULL;\n", param->c_name);
        } else if (ylang_type_is_dynamic_array(ctx->compiler, param->type)) {
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "(void)yl_array_release(&%s);\n", param->c_name);
        } else if (ylang_type_is_struct(ctx->compiler, param->type) &&
                   ylang_type_contains_owned_storage(ctx->compiler, param->type)) {
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "yl_drop_struct_%u(&%s);\n",
                    (unsigned)param->type, param->c_name);
            emit_indent(ctx->out, indent);
            fprintf(ctx->out, "%s = (%s){0};\n",
                    param->c_name, c_base_type(ctx->compiler, param->type));
        }
    }
}

static void emit_cleanup_active_owned(CodegenContext *ctx, unsigned indent)
{
    /* Clean only scopes that are active at this exact control-flow point. */
    for (size_t i = ctx->scope_count; i > 0U; i--) {
        emit_cleanup_scope_frame(ctx, &ctx->scopes[i - 1U], indent);
    }
    emit_cleanup_function_owned(ctx, indent);
}

static const char *source_path_for_token(Compiler *compiler, Token token)
{
    uintptr_t address = (uintptr_t)(const void *)token.start;
    for (size_t i = 0; i < compiler->module_count; i++) {
        Module *module = compiler->modules[i];
        uintptr_t base = (uintptr_t)(const void *)module->source;
        if (address >= base && address - base <= module->source_length) {
            return module->path;
        }
    }
    return compiler->filename ? compiler->filename : "<unknown>";
}

/*
 * Preserve YLang source locations in GCC/Clang debug information. The path is
 * escaped as a C-preprocessor line-marker filename, including unusual quotes
 * and backslashes in paths. These directives are harmless in normal builds
 * and also improve attribution of native compiler diagnostics.
 */
static void emit_source_line_directive(Compiler *compiler, FILE *out, Token token)
{
    if (!token.start || token.line == 0U) return;
    const char *path = source_path_for_token(compiler, token);
    if (!path || !*path) path = "<unknown>";
    fprintf(out, "#line %zu \"", token.line);
    for (const unsigned char *p = (const unsigned char *)path; *p; p++) {
        switch (*p) {
            case '\\': fputs("\\\\", out); break;
            case '"': fputs("\\\"", out); break;
            case '\n': fputs("\\n", out); break;
            case '\r': fputs("\\r", out); break;
            case '\t': fputs("\\t", out); break;
            default: fputc((int)*p, out); break;
        }
    }
    fputs("\"\n", out);
}

static void emit_stmt(CodegenContext *ctx, Stmt *stmt, unsigned indent)
{
    if (!stmt) return;
    Compiler *c = ctx->compiler;
    if (ctx->statement_depth >= 512U) {
        diagnostic(c, stmt->token, "error", "E1019",
                   "Maximum code-generation statement depth exceeded.",
                   "Reduce deeply nested control-flow statements.");
        return;
    }
    ctx->statement_depth++;
    FILE *out = ctx->out;
    emit_source_line_directive(c, out, stmt->token);
    switch (stmt->kind) {
        case STMT_BLOCK:
            push_owned_scope(ctx, stmt);
            emit_indent(out, indent); fputs("{\n", out);
            for (size_t i = 0; i < stmt->as.block.count; i++)
                emit_stmt(ctx, stmt->as.block.items[i], indent + 1U);
            pop_owned_scope(ctx, indent + 1U, true);
            emit_indent(out, indent); fputs("}\n", out);
            break;
        case STMT_VAR: {
            VarDecl *var = stmt->as.variable;
            if (var->type == TYPE_OWNED_STRING && var->is_array) {
                if (var->initializer && var->initializer->kind == EXPR_ARRAY) {
                    Expr *array = var->initializer;
                    bool sequence = array_init_needs_sequence(array);
                    if (sequence) {
                        for (size_t i = 0; i < array->as.array.count; i++) {
                            emit_indent(out, indent);
                            fprintf(out, "yl_codegen_tmp_%zu_element%zu = ",
                                    array->codegen_id, i);
                            emit_expr_to_file(out, array->as.array.items[i]);
                            fputs(";\n", out);
                        }
                    }
                    for (size_t i = 0; i < array->as.array.count; i++) {
                        emit_indent(out, indent);
                        fprintf(out, "%s[%zu] = ", var->c_name, i);
                        if (sequence) {
                            fprintf(out, "yl_codegen_tmp_%zu_element%zu",
                                    array->codegen_id, i);
                        } else {
                            emit_expr_to_file(out, array->as.array.items[i]);
                        }
                        fputs(";\n", out);
                    }
                }
                break;
            }
            if (var->type == TYPE_OWNED_STRING ||
                ylang_type_is_dynamic_array(c, var->type) ||
                (ylang_type_is_struct(c, var->type) &&
                 ylang_type_contains_owned_storage(c, var->type))) {
                if (var->initializer) {
                    emit_indent(out, indent);
                    fprintf(out, "%s = ", var->c_name);
                    emit_expr_to_file(out, var->initializer);
                    fputs(";\n", out);
                }
                break;
            }
            if (var->is_array && array_init_needs_sequence(var->initializer)) {
                Expr *array = var->initializer;
                for (size_t i = 0; i < array->as.array.count; i++) {
                    emit_indent(out, indent);
                    fprintf(out, "yl_codegen_tmp_%zu_element%zu = ",
                            array->codegen_id, i);
                    emit_expr_to_file(out, array->as.array.items[i]);
                    fputs(";\n", out);
                }
            }
            emit_indent(out, indent); emit_var_type(c, out, var, false);
            fprintf(out, " %s", var->c_name);
            if (var->is_array) fprintf(out, "[%zu]", var->array_length);
            if (var->initializer) {
                fputs(" = ", out); emit_expr_to_file(out, var->initializer);
            }
            fputs(";\n", out);
            break;
        }
        case STMT_PRINT:
            for (size_t i = 0; i < stmt->as.print.count; i++) {
                Expr *expr = stmt->as.print.args[i];
                if (i) {
                    emit_indent(out, indent);
                    fputs("fputs(\" \", stdout);\n", out);
                }
                if (expr->type == TYPE_OWNED_STRING && expr->kind != EXPR_NAME &&
                    !expr->is_borrowed_value) {
                    char temporary[96];
                    (void)snprintf(temporary, sizeof(temporary), "yl_print_owned_%zu_%zu_%zu",
                                   stmt->token.line, stmt->token.column, i);
                    emit_indent(out, indent);
                    fprintf(out, "const char *%s = ", temporary);
                    emit_expr_to_file(out, expr);
                    fputs(";\n", out);
                    emit_indent(out, indent);
                    fprintf(out, "fputs((const char *)(%s), stdout);\n", temporary);
                    emit_indent(out, indent);
                    fprintf(out, "yl_release(%s);\n", temporary);
                } else if (expr->kind == EXPR_FSTRING) {
                    emit_fstring_print(out, c, expr, indent);
                } else {
                    emit_print_value(out, c, expr, indent);
                }
            }
            emit_indent(out, indent); fputs("putchar('\\n');\n", out);
            break;
        case STMT_IF:
            emit_indent(out, indent); fputs("if ", out);
            emit_condition_to_file(out, stmt->as.if_stmt.condition);
            fputc('\n', out);
            emit_control_body(ctx, stmt->as.if_stmt.then_branch, indent);
            if (stmt->as.if_stmt.else_branch) {
                emit_indent(out, indent); fputs("else\n", out);
                emit_control_body(ctx, stmt->as.if_stmt.else_branch, indent);
            }
            break;
        case STMT_LOOP:
            emit_indent(out, indent); fputs("for (;;)\n", out);
            push_loop_mark(ctx);
            push_break_mark(ctx);
            emit_control_body(ctx, stmt->as.loop_body, indent);
            pop_break_mark(ctx);
            pop_loop_mark(ctx);
            break;
        case STMT_WHILE:
            emit_indent(out, indent); fputs("while ", out);
            emit_condition_to_file(out, stmt->as.while_stmt.condition);
            fputc('\n', out);
            push_loop_mark(ctx);
            push_break_mark(ctx);
            emit_control_body(ctx, stmt->as.while_stmt.body, indent);
            pop_break_mark(ctx);
            pop_loop_mark(ctx);
            break;
        case STMT_FOR:
            emit_indent(out, indent); fputs("{\n", out);
            push_owned_scope(ctx, stmt->as.for_stmt.initializer);
            if (stmt->as.for_stmt.initializer)
                emit_stmt(ctx, stmt->as.for_stmt.initializer, indent + 1U);
            emit_indent(out, indent + 1U); fputs("for (; ", out);
            if (stmt->as.for_stmt.condition)
                emit_expr_to_file(out, stmt->as.for_stmt.condition);
            fputs("; ", out);
            if (stmt->as.for_stmt.increment)
                emit_expr_to_file(out, stmt->as.for_stmt.increment);
            fputs(")\n", out);
            push_loop_mark(ctx);
            push_break_mark(ctx);
            emit_control_body(ctx, stmt->as.for_stmt.body, indent + 1U);
            pop_break_mark(ctx);
            pop_loop_mark(ctx);
            pop_owned_scope(ctx, indent + 1U, true);
            emit_indent(out, indent); fputs("}\n", out);
            break;
        case STMT_BREAK:
            emit_cleanup_to_break_mark(ctx, indent);
            emit_indent(out, indent); fputs("break;\n", out);
            break;
        case STMT_CONTINUE:
            emit_cleanup_to_loop_mark(ctx, indent);
            emit_indent(out, indent); fputs("continue;\n", out);
            break;
        case STMT_RETURN:
            if (stmt->as.return_value && ctx->function->return_type != TYPE_VOID) {
                char temporary[96];
                (void)snprintf(temporary, sizeof(temporary), "yl_return_%zu_%zu",
                               stmt->token.line, stmt->token.column);
                emit_indent(out, indent);
                fprintf(out, "%s %s = ", c_base_type(c, ctx->function->return_type),
                        temporary);
                emit_expr_to_file(out, stmt->as.return_value);
                fputs(";\n", out);
                emit_cleanup_active_owned(ctx, indent);
                emit_indent(out, indent);
                fprintf(out, "return %s;\n", temporary);
            } else {
                /* A void return exits every active lexical scope. Release locals
                   before the owned parameters, just like a value-returning path. */
                emit_cleanup_active_owned(ctx, indent);
                emit_indent(out, indent);
                fputs("return;\n", out);
            }
            break;
        case STMT_MATCH: {
            char match_name[96];
            (void)snprintf(match_name, sizeof(match_name), "yl_match_%zu_%zu",
                           stmt->token.line, stmt->token.column);
            emit_indent(out, indent); fputs("{\n", out);
            emit_indent(out, indent + 1U);
            fprintf(out, "int64_t %s = ", match_name);
            emit_expr_to_file(out, stmt->as.match_stmt.value);
            fputs(";\n", out);
            for (size_t i = 0; i < stmt->as.match_stmt.arm_count; i++) {
                MatchArm *arm = stmt->as.match_stmt.arms[i];
                emit_indent(out, indent + 1U);
                fputs(i == 0 ? "if (" : "else if (", out);
                fprintf(out, "%s == INT64_C(%lld))\n", match_name,
                        (long long)(arm->variant ? arm->variant->value : 0));
                emit_control_body(ctx, arm->body, indent + 1U);
            }
            emit_indent(out, indent); fputs("}\n", out);
            break;
        }
        case STMT_SWITCH: {
            char switch_name[96];
            (void)snprintf(switch_name, sizeof(switch_name), "yl_switch_%zu_%zu",
                           stmt->token.line, stmt->token.column);
            emit_indent(out, indent); fputs("{\n", out);
            emit_indent(out, indent + 1U);
            fprintf(out, "int64_t %s = (int64_t)(", switch_name);
            emit_expr_to_file(out, stmt->as.switch_stmt.value);
            fputs(");\n", out);
            emit_indent(out, indent + 1U);
            fprintf(out, "switch (%s) {\n", switch_name);
            push_break_mark(ctx);
            for (size_t i = 0; i < stmt->as.switch_stmt.arm_count; i++) {
                SwitchArm *arm = stmt->as.switch_stmt.arms[i];
                emit_indent(out, indent + 2U);
                if (arm->is_default) {
                    fputs("default:\n", out);
                } else if (arm->constant_value == INT64_MIN) {
                    fputs("case INT64_MIN:\n", out);
                } else {
                    fprintf(out, "case INT64_C(%lld):\n",
                            (long long)arm->constant_value);
                }
                emit_control_body(ctx, arm->body, indent + 2U);
                emit_indent(out, indent + 2U);
                fputs("break;\n", out);
            }
            pop_break_mark(ctx);
            emit_indent(out, indent + 1U); fputs("}\n", out);
            emit_indent(out, indent); fputs("}\n", out);
            break;
        }
        case STMT_UNSAFE:
            emit_control_body(ctx, stmt->as.unsafe_body, indent);
            break;
        case STMT_EXPR:
            if (stmt->as.expression &&
                stmt->as.expression->type == TYPE_OWNED_STRING &&
                stmt->as.expression->kind != EXPR_ASSIGN &&
                !stmt->as.expression->is_borrowed_value) {
                char temporary[96];
                (void)snprintf(temporary, sizeof(temporary), "yl_discard_owned_%zu_%zu",
                               stmt->token.line, stmt->token.column);
                emit_indent(out, indent);
                fprintf(out, "const char *%s = ", temporary);
                emit_expr_to_file(out, stmt->as.expression);
                fputs(";\n", out);
                emit_indent(out, indent);
                fprintf(out, "yl_release(%s);\n", temporary);
            } else {
                emit_indent(out, indent);
                emit_expr_to_file(out, stmt->as.expression);
                fputs(";\n", out);
            }
            break;
    }
    ctx->statement_depth--;
}

static void emit_control_body(CodegenContext *ctx, Stmt *body, unsigned indent)
{
    if (!body) {
        emit_indent(ctx->out, indent); fputs("{}\n", ctx->out);
        return;
    }
    if (body->kind == STMT_BLOCK) {
        emit_stmt(ctx, body, indent);
        return;
    }
    emit_indent(ctx->out, indent); fputs("{\n", ctx->out);
    push_owned_scope(ctx, body);
    emit_stmt(ctx, body, indent + 1U);
    pop_owned_scope(ctx, indent + 1U, true);
    emit_indent(ctx->out, indent); fputs("}\n", ctx->out);
}

static bool emit_runtime(FILE *out)
{
    if (fprintf(out, "/* Generated by YLang v%s. This file is compiler output. */\n",
                 YLANG_VERSION) < 0) {
        return false;
    }
    return fwrite(ylang_runtime_template, 1, sizeof(ylang_runtime_template), out) ==
           sizeof(ylang_runtime_template);
}

static bool codegen_equality_supported(Compiler *c, YType type, unsigned depth)
{
    if (depth > 64U) return false;
    if (type == TYPE_ERROR || type == TYPE_VOID) return false;
    if (ylang_type_is_struct(c, type)) return false;
    if (ylang_type_is_raw_pointer(c, type)) return true;
    CompositeType *composite = ylang_type_composite(c, type);
    if (!composite) return true;
    if (composite->kind != COMPOSITE_TUPLE) return false;
    for (size_t i = 0; i < composite->element_count; i++) {
        if (!codegen_equality_supported(c, composite->elements[i], depth + 1U))
            return false;
    }
    return true;
}

static void emit_owned_struct_helpers(Compiler *c, FILE *out,
                                         StructDecl *structure)
{
    if (!structure || !ylang_type_contains_owned_storage(c, structure->type)) return;
    unsigned type_id = (unsigned)structure->type;

    fprintf(out, "static inline void yl_drop_struct_%u(%s *value) {\n",
            type_id, structure->c_name);
    fputs("    if (!value) return;\n", out);
    for (size_t i = structure->field_count; i > 0U; i--) {
        StructField *field = structure->fields[i - 1U];
        if (field->type == TYPE_OWNED_STRING) {
            fprintf(out, "    yl_release(value->%s);\n", field->c_name);
            fprintf(out, "    value->%s = NULL;\n", field->c_name);
        } else if (ylang_type_is_struct(c, field->type) &&
                   ylang_type_contains_owned_storage(c, field->type)) {
            fprintf(out, "    yl_drop_struct_%u(&value->%s);\n",
                    (unsigned)field->type, field->c_name);
        }
    }
    fputs("}\n\n", out);
    fprintf(out, "static inline %s yl_move_struct_%u(%s *source) {\n",
            structure->c_name, type_id, structure->c_name);
    fprintf(out, "    %s moved = *source;\n", structure->c_name);
    fprintf(out, "    *source = (%s){0};\n", structure->c_name);
    fputs("    return moved;\n}\n\n", out);
}

static void emit_type_definition_dfs(Compiler *c, FILE *out, YType type,
                                     bool *struct_state, bool *composite_state)
{
    if (type < TYPE_STRUCT_BASE) return;
    CompositeType *composite = ylang_type_composite(c, type);
    if (composite) {
        size_t index = (size_t)(composite->type - TYPE_COMPOSITE_BASE);
        if (index >= c->composite_count) return;
        if (composite_state[index]) return;
        composite_state[index] = true;
        switch (composite->kind) {
            case COMPOSITE_TUPLE:
                for (size_t i = 0; i < composite->element_count; i++)
                    emit_type_definition_dfs(c, out, composite->elements[i],
                                             struct_state, composite_state);
                fprintf(out, "struct %s {\n", composite->c_name);
                for (size_t i = 0; i < composite->element_count; i++) {
                    fprintf(out, "    %s yl_t_%zu;\n",
                            c_base_type(c, composite->elements[i]), i);
                }
                fputs("};\n\n", out);
                break;
            case COMPOSITE_REFERENCE: {
                emit_type_definition_dfs(c, out, composite->element,
                                         struct_state, composite_state);
                if (composite->element == TYPE_STRING ||
                    composite->element == TYPE_BORROWED_STRING ||
                    composite->element == TYPE_OWNED_STRING) {
                    if (composite->is_mutable)
                        fprintf(out, "typedef const char **%s;\n\n",
                                composite->c_name);
                    else
                        fprintf(out, "typedef const char * const *%s;\n\n",
                                composite->c_name);
                } else if (composite->is_mutable) {
                    fprintf(out, "typedef %s *%s;\n\n",
                            c_base_type(c, composite->element), composite->c_name);
                } else {
                    fprintf(out, "typedef const %s *%s;\n\n",
                            c_base_type(c, composite->element), composite->c_name);
                }
                break;
            }
            case COMPOSITE_RAW_POINTER: {
                emit_type_definition_dfs(c, out, composite->element,
                                         struct_state, composite_state);
                if (composite->element == TYPE_STRING ||
                    composite->element == TYPE_BORROWED_STRING) {
                    if (composite->is_mutable)
                        fprintf(out, "typedef const char **%s;\n\n",
                                composite->c_name);
                    else
                        fprintf(out, "typedef const char * const *%s;\n\n",
                                composite->c_name);
                } else if (composite->is_mutable) {
                    fprintf(out, "typedef %s *%s;\n\n",
                            c_base_type(c, composite->element), composite->c_name);
                } else {
                    fprintf(out, "typedef const %s *%s;\n\n",
                            c_base_type(c, composite->element), composite->c_name);
                }
                break;
            }
            case COMPOSITE_DYNAMIC_ARRAY:
                /* Array<int> is represented by an owning int64_t handle. */
                break;
            case COMPOSITE_SLICE:
            case COMPOSITE_OPTION:
            case COMPOSITE_RESULT:
                /* These kinds are rejected by generate_c() before emission. */
                break;
        }
        return;
    }
    for (size_t i = 0; i < c->struct_count; i++) {
        if (c->structs[i]->type != type) continue;
        if (struct_state[i]) return;
        struct_state[i] = true;
        StructDecl *structure = c->structs[i];
        for (size_t j = 0; j < structure->field_count; j++) {
            emit_type_definition_dfs(c, out, structure->fields[j]->type,
                                     struct_state, composite_state);
        }
        fprintf(out, "struct %s {\n", structure->c_name);
        for (size_t j = 0; j < structure->field_count; j++) {
            StructField *field = structure->fields[j];
            fprintf(out, "    %s %s;\n", c_base_type(c, field->type), field->c_name);
        }
        fputs("};\n\n", out);
        emit_owned_struct_helpers(c, out, structure);
        return;
    }
}

static void append_tuple_equality_expr(StringBuilder *sb, Compiler *c,
                                       YType type, const char *left,
                                       const char *right)
{
    CompositeType *composite = ylang_type_composite(c, type);
    if (!composite || composite->kind != COMPOSITE_TUPLE) {
        sb_append(sb, "false");
        return;
    }
    for (size_t i = 0; i < composite->element_count; i++) {
        if (i) sb_append(sb, " && ");
        YType element = composite->elements[i];
        if (is_c_string_type(element)) {
            sb_appendf(sb, "(strcmp(%s.yl_t_%zu, %s.yl_t_%zu) == 0)",
                       left, i, right, i);
        } else if (ylang_type_is_tuple(c, element)) {
            sb_appendf(sb, "yl_tuple_eq_%u(%s.yl_t_%zu, %s.yl_t_%zu)",
                       (unsigned)element, left, i, right, i);
        } else {
            sb_appendf(sb, "(%s.yl_t_%zu == %s.yl_t_%zu)", left, i, right, i);
        }
    }
}

static void emit_raw_pointer_helpers(Compiler *c, FILE *out)
{
    for (size_t i = 0; i < c->composite_count; i++) {
        CompositeType *composite = c->composites[i];
        if (composite->kind != COMPOSITE_RAW_POINTER) continue;
        fprintf(out,
                "static inline %s yl_raw_ptr_check_%u(%s pointer, "
                "const char *operation) {\n"
                "    if (!pointer) yl_runtime_error(operation);\n"
                "    return pointer;\n"
                "}\n",
                composite->c_name, (unsigned)composite->type,
                composite->c_name);
    }
    if (c->composite_count) fputc('\n', out);
}

bool generate_c(Compiler *c, const char *path)
{
    /* Do not emit fake C layouts for composite kinds that lack a complete
       parser, semantic, runtime, ownership, and code-generation path. */
    for (size_t i = 0; i < c->composite_count; i++) {
        CompositeType *composite = c->composites[i];
        if (composite->kind == COMPOSITE_TUPLE ||
            composite->kind == COMPOSITE_RAW_POINTER ||
            composite->kind == COMPOSITE_REFERENCE) continue;
        if (composite->kind == COMPOSITE_DYNAMIC_ARRAY &&
            composite->element == TYPE_INT) continue;
        fprintf(stderr,
                "ylang: C backend cannot generate composite type '%s'; "
                "its representation is not implemented yet\\n",
                ylang_type_name(c, composite->type));
        return false;
    }

    size_t next_codegen_id = 1U;
    for (size_t i = 0; i < c->program->global_count; i++)
        assign_expr_codegen_ids(c->program->globals[i]->initializer, &next_codegen_id);
    for (size_t i = 0; i < c->program->function_count; i++)
        if (!c->program->functions[i]->is_extern)
            assign_stmt_codegen_ids(c->program->functions[i]->body, &next_codegen_id);

    FILE *out = fopen(path, "wb");
    if (!out) {
        fprintf(stderr, "ylang: cannot write generated C file '%s': %s\n", path, strerror(errno));
        return false;
    }
    if (!emit_runtime(out)) {
        fprintf(stderr, "ylang: failed to emit the generated-C runtime\\n");
        (void)fclose(out);
        (void)remove(path);
        return false;
    }

    for (size_t i = 0; i < c->struct_count; i++) {
        fprintf(out, "typedef struct %s %s;\n",
                c->structs[i]->c_name, c->structs[i]->c_name);
    }
    for (size_t i = 0; i < c->composite_count; i++) {
        CompositeType *composite = c->composites[i];
        if (composite->kind == COMPOSITE_RAW_POINTER ||
            composite->kind == COMPOSITE_REFERENCE) continue;
        fprintf(out, "typedef struct %s %s;\n",
                composite->c_name, composite->c_name);
    }
    if (c->struct_count || c->composite_count) fputc('\n', out);
    bool *struct_state = c->struct_count ?
        calloc(c->struct_count, sizeof(*struct_state)) : NULL;
    bool *composite_state = c->composite_count ?
        calloc(c->composite_count, sizeof(*composite_state)) : NULL;
    for (size_t i = 0; i < c->struct_count; i++) {
        emit_type_definition_dfs(c, out, c->structs[i]->type,
                                 struct_state, composite_state);
    }
    for (size_t i = 0; i < c->composite_count; i++) {
        emit_type_definition_dfs(c, out, c->composites[i]->type,
                                 struct_state, composite_state);
    }
    free(struct_state);
    free(composite_state);
    emit_raw_pointer_helpers(c, out);
    for (size_t i = 0; i < c->composite_count; i++) {
        CompositeType *composite = c->composites[i];
        if (composite->kind != COMPOSITE_TUPLE ||
            !codegen_equality_supported(c, composite->type, 0U)) continue;
        fprintf(out, "static inline bool yl_tuple_eq_%u(%s left, %s right);\n",
                (unsigned)composite->type, composite->c_name,
                composite->c_name);
    }
    for (size_t i = 0; i < c->composite_count; i++) {
        CompositeType *composite = c->composites[i];
        if (composite->kind != COMPOSITE_TUPLE ||
            !codegen_equality_supported(c, composite->type, 0U)) continue;
        StringBuilder expression;
        sb_init(&expression);
        append_tuple_equality_expr(&expression, c, composite->type,
                                   "left", "right");
        fprintf(out, "static inline bool yl_tuple_eq_%u(%s left, %s right) {\n"
                     "    return %s;\n}\n",
                (unsigned)composite->type, composite->c_name,
                composite->c_name,
                expression.data ? expression.data : "false");
        sb_destroy(&expression);
    }
    if (c->composite_count) fputc('\n', out);

    for (size_t i = 0; i < c->program->global_count; i++) {
        VarDecl *var = c->program->globals[i];
        emit_var_type(c, out, var, true);
        fprintf(out, " %s", var->c_name);
        if (var->is_array) fprintf(out, "[%zu]", var->array_length);
        if (var->initializer) {
            fputs(" = ", out); emit_global_initializer_to_file(out, var->initializer);
        } else if (var->type == TYPE_STRING) {
            fputs(" = \"\"", out);
        } else if (var->type == TYPE_FLOAT) {
            fputs(" = 0.0", out);
        } else if (var->type == TYPE_BOOL) {
            fputs(" = false", out);
        } else if (var->type == TYPE_CHAR) {
            fputs(" = '\\0'", out);
        } else if (var->type == TYPE_CHR) {
            fputs(" = UINT32_C(0)", out);
        } else if (var->type == TYPE_INT) {
            fputs(" = INT64_C(0)", out);
        }
        fputs(";\n", out);
    }
    if (c->program->global_count) fputc('\n', out);

    for (size_t i = 0; i < c->program->function_count; i++) {
        Function *fn = c->program->functions[i];
        fprintf(out, "%s %s(", c_base_type(c, fn->return_type), fn->c_name);
        if (fn->param_count == 0) fputs("void", out);
        bool first_param = true;
        for (size_t j = 0; j < fn->param_count; j++) {
            VarDecl *param = fn->params[j];
            if (!first_param) fputs(", ", out);
            if (param->is_array) {
                fprintf(out, "%s *%s, size_t %s_len",
                        c_base_type(c, param->type), param->c_name, param->c_name);
            } else {
                fprintf(out, "%s %s", c_base_type(c, param->type), param->c_name);
            }
            first_param = false;
        }
        fputs(");\n", out);
    }
    fputc('\n', out);

    for (size_t i = 0; i < c->program->function_count; i++) {
        Function *fn = c->program->functions[i];
        if (fn->is_extern) continue;
        fprintf(out, "%s %s(", c_base_type(c, fn->return_type), fn->c_name);
        if (fn->param_count == 0) fputs("void", out);
        bool first_param = true;
        for (size_t j = 0; j < fn->param_count; j++) {
            VarDecl *param = fn->params[j];
            if (!first_param) fputs(", ", out);
            if (param->is_array) {
                fprintf(out, "%s *%s, size_t %s_len",
                        c_base_type(c, param->type), param->c_name, param->c_name);
            } else {
                fprintf(out, "%s %s", c_base_type(c, param->type), param->c_name);
            }
            first_param = false;
        }
        fputs(") {\n", out);
        /* Generated C is compiled with -Wextra; explicitly consume parameters
           so valid YLang code does not leak C-only unused-parameter warnings. */
        for (size_t j = 0; j < fn->param_count; j++) {
            emit_indent(out, 1U);
            fprintf(out, "(void)%s;\n", fn->params[j]->c_name);
        }
        emit_temp_declarations_stmt(c, out, fn->body, 1U);
        CodegenContext context = {
            .compiler = c,
            .function = fn,
            .out = out,
            .scopes = NULL,
            .scope_count = 0U,
            .scope_capacity = 0U,
            .loop_marks = NULL,
            .loop_count = 0U,
            .loop_capacity = 0U,
            .break_marks = NULL,
            .break_count = 0U,
            .break_capacity = 0U
        };
        /* Keep the source function body's block scope, including parameter shadowing rules. */
        emit_stmt(&context, fn->body, 1U);
        emit_cleanup_function_owned(&context, 1U);
        free(context.scopes);
        free(context.loop_marks);
        free(context.break_marks);
        fputs("}\n\n", out);
    }

    Function *main_fn = find_function(c, "main");
    if (main_fn && main_fn->return_type == TYPE_VOID) {
        fprintf(out, "int main(void) { %s(); yl_cleanup(); return 0; }\n", main_fn->c_name);
    } else if (main_fn) {
        fprintf(out, "int main(void) { int64_t result = %s(); yl_cleanup(); return (int)result; }\n", main_fn->c_name);
    }

    bool okay = !c->had_error && !ferror(out);
    if (fclose(out) != 0) okay = false;
    if (!okay) {
        if (c->had_error) {
            fprintf(stderr, "ylang: code generation failed for '%s'; no C source was kept.\n", path);
        } else {
            fprintf(stderr, "ylang: failed while writing '%s'\n", path);
        }
        (void)remove(path);
    }
    return okay;
}

