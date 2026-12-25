#define _POSIX_C_SOURCE 200809L
#include "internal.h"

#include <ctype.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

static void append_ptr(Compiler *c, void ***items, size_t *count, void *item)
{
    *items = arena_vector_append(&c->arena, *items, *count, sizeof(**items), &item);
    (*count)++;
}

static void append_fpart(Compiler *c, FPart **items, size_t *count, FPart item)
{
    *items = arena_vector_append(&c->arena, *items, *count, sizeof(**items), &item);
    (*count)++;
}

#define PARSER_MAX_EXPRESSION_DEPTH 256U
#define PARSER_MAX_STATEMENT_DEPTH 256U

typedef struct {
    Compiler *compiler;
    Lexer lexer;
    Token current;
    Token previous;
    int base_line;
    int base_column;
    unsigned expression_depth;
    unsigned statement_depth;
    unsigned type_depth;
    bool statement_depth_reported;
} Parser;

static bool token_is(const Token *token, const char *text)
{
    size_t length = strlen(text);
    return token->length == length && memcmp(token->start, text, length) == 0;
}

char *token_copy(Compiler *c, Token token)
{
    return arena_strndup(&c->arena, token.start, token.length);
}

static Token adjusted_token(Parser *p, Token token)
{
    if (p->base_line > 1) token.line += (size_t)p->base_line - 1;
    if (token.line == (size_t)p->base_line) {
        token.column += (size_t)(p->base_column > 0 ? p->base_column - 1 : 0);
    }
    return token;
}

static Token next_non_newline(Parser *p)
{
    Token token;
    do {
        token = lexer_next(&p->lexer);
        token = adjusted_token(p, token);
        if (token.type == TOKEN_ERROR) {
            diagnostic(p->compiler, token, "error", "E1001",
                       token.message ? token.message : "Invalid token.",
                       "Check this character and the surrounding syntax.");
        }
    } while (token.type == TOKEN_NEWLINE);
    return token;
}

static void parser_init(Parser *p, Compiler *c, const char *source,
                        int base_line, int base_column)
{
    memset(p, 0, sizeof(*p));
    p->compiler = c;
    p->lexer = lexer_init(source);
    p->base_line = base_line;
    p->base_column = base_column;
    p->current = next_non_newline(p);
}

static void advance_parser(Parser *p)
{
    p->previous = p->current;
    if (p->current.type != TOKEN_EOF) p->current = next_non_newline(p);
}

static bool match(Parser *p, TokenType type)
{
    if (p->current.type != type) return false;
    advance_parser(p);
    return true;
}

static Token synthetic_token(TokenType type, Token near)
{
    near.type = type;
    near.length = 0;
    return near;
}

static Token consume(Parser *p, TokenType type, const char *expectation,
                    const char *suggestion)
{
    if (p->current.type == type) {
        Token result = p->current;
        advance_parser(p);
        return result;
    }
    diagnostic(p->compiler, p->current, "error", "E1006", expectation, suggestion);
    return synthetic_token(type, p->current);
}

static void synchronize(Parser *p)
{
    while (p->current.type != TOKEN_EOF) {
        if (p->previous.type == TOKEN_SEMICOLON ||
            p->current.type == TOKEN_FUNCTION || p->current.type == TOKEN_FN ||
            p->current.type == TOKEN_LET || p->current.type == TOKEN_MUT || p->current.type == TOKEN_CONST ||
            p->current.type == TOKEN_IF || p->current.type == TOKEN_RETURN) {
            return;
        }
        advance_parser(p);
    }
}

static Expr *new_expr(Compiler *c, ExprKind kind, Token token)
{
    Expr *expr = arena_alloc(&c->arena, sizeof(*expr));
    expr->kind = kind;
    expr->token = token;
    expr->type = TYPE_ERROR;
    return expr;
}

static Stmt *new_stmt(Compiler *c, StmtKind kind, Token token)
{
    Stmt *stmt = arena_alloc(&c->arena, sizeof(*stmt));
    stmt->kind = kind;
    stmt->token = token;
    return stmt;
}

static VarDecl *new_var(Compiler *c, Token token, char *name, YType type,
                        bool is_const, bool is_global, Expr *initializer)
{
    VarDecl *var = arena_alloc(&c->arena, sizeof(*var));
    var->token = token;
    var->name = name;
    var->type = type;
    var->is_const = is_const;
    var->is_global = is_global;
    var->initializer = initializer;
    var->initialized = initializer != NULL || (is_global && !is_const);
    size_t variable_id = ++c->next_var_id;
    size_t name_length = strlen(name);
    int prefix_length = snprintf(NULL, 0, "yl_v_%zu_", variable_id);
    if (prefix_length < 0 ||
        (size_t)prefix_length > SIZE_MAX - name_length - 1) {
        fputs("ylang: fatal: generated variable name is too large\n", stderr);
        exit(70);
    }
    size_t c_name_size = (size_t)prefix_length + name_length + 1;
    var->c_name = arena_alloc(&c->arena, c_name_size);
    (void)snprintf(var->c_name, c_name_size, "yl_v_%zu_%s", variable_id, name);
    append_ptr(c, (void ***)&c->all_vars, &c->all_var_count, var);
    return var;
}

static EnumDecl *find_enum(Compiler *compiler, const char *name)
{
    for (size_t i = 0; i < compiler->enum_count; i++) {
        EnumDecl *enumeration = compiler->enums[i];
        if ((!compiler->current_module || enumeration->module == compiler->current_module) &&
            strcmp(enumeration->name, name) == 0) return enumeration;
    }
    return NULL;
}

static EnumVariant *find_enum_variant(EnumDecl *enumeration, const char *name)
{
    if (!enumeration) return NULL;
    for (size_t i = 0; i < enumeration->variant_count; i++) {
        if (strcmp(enumeration->variants[i]->name, name) == 0)
            return enumeration->variants[i];
    }
    return NULL;
}

static StructDecl *find_struct(Compiler *compiler, const char *name)
{
    for (size_t i = 0; i < compiler->struct_count; i++) {
        StructDecl *structure = compiler->structs[i];
        if ((!compiler->current_module || structure->module == compiler->current_module) &&
            strcmp(structure->name, name) == 0) return structure;
    }
    return NULL;
}

static StructField *find_struct_field(StructDecl *structure, const char *name)
{
    if (!structure) return NULL;
    for (size_t i = 0; i < structure->field_count; i++) {
        if (strcmp(structure->fields[i]->name, name) == 0) return structure->fields[i];
    }
    return NULL;
}

static bool parser_type_contains_struct(Compiler *compiler, YType type,
                                       YType wanted, unsigned depth)
{
    if (type == wanted) return true;
    if (depth > 64U) return true;
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (!composite) return false;
    if (composite->kind == COMPOSITE_TUPLE) {
        for (size_t i = 0; i < composite->element_count; i++) {
            if (parser_type_contains_struct(compiler, composite->elements[i],
                                            wanted, depth + 1U)) return true;
        }
        return false;
    }
    if (composite->kind == COMPOSITE_OPTION) {
        return parser_type_contains_struct(compiler, composite->element, wanted, depth + 1U);
    }
    if (composite->kind == COMPOSITE_RESULT) {
        return parser_type_contains_struct(compiler, composite->element, wanted, depth + 1U) ||
               parser_type_contains_struct(compiler, composite->second, wanted, depth + 1U);
    }
    return false;
}

static YType parse_type(Parser *p);

static void skip_excessive_type(Parser *p)
{
    if (p->current.type == TOKEN_LEFT_PAREN) {
        unsigned nesting = 0U;
        do {
            if (p->current.type == TOKEN_LEFT_PAREN) nesting++;
            else if (p->current.type == TOKEN_RIGHT_PAREN && nesting > 0U)
                nesting--;
            advance_parser(p);
        } while (p->current.type != TOKEN_EOF && nesting > 0U);
        return;
    }

    /* The other recursive form currently supported is a chain of raw pointer
       modifiers ending in one named base type. Consume it iteratively. */
    while (match(p, TOKEN_STAR)) (void)match(p, TOKEN_MUT);
    if (p->current.type == TOKEN_IDENTIFIER) {
        advance_parser(p);
    } else if (p->current.type != TOKEN_COMMA &&
               p->current.type != TOKEN_RIGHT_PAREN &&
               p->current.type != TOKEN_SEMICOLON &&
               p->current.type != TOKEN_EOF) {
        advance_parser(p);
    }
}

static YType parse_type_impl(Parser *p)
{
    if (match(p, TOKEN_LEFT_PAREN)) {
        Token opening = p->previous;
        YType *elements = NULL;
        size_t count = 0U;
        bool valid = true;
        if (p->current.type == TOKEN_RIGHT_PAREN) {
            diagnostic(p->compiler, p->current, "error", "E2171",
                       "A tuple type must contain at least two element types.",
                       "Use a tuple type such as (int, string).");
            advance_parser(p);
            return TYPE_ERROR;
        }
        do {
            Token element_token = p->current;
            YType element = parse_type(p);
            if (element == TYPE_VOID || element == TYPE_BORROWED_STRING ||
                element == TYPE_OWNED_STRING ||
                ylang_type_contains_reference(p->compiler, element)) {
                diagnostic(p->compiler, element_token, "error", "E2171",
                           "This type cannot currently be stored in a tuple.",
                           "Tuple elements must be scalar, struct, enum, pointer, or nested tuple values.");
                valid = false;
            }
            /* Keep malformed or adversarial tuple type lists from growing
               the compiler's type vector without bound. The parser still
               consumes every element so it can recover at the closing ')'. */
            if (count < 64U) {
                elements = arena_vector_append(&p->compiler->arena, elements, count,
                                               sizeof(*elements), &element);
            }
            count++;
            if (!match(p, TOKEN_COMMA)) break;
        } while (p->current.type != TOKEN_RIGHT_PAREN);
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after tuple element types.",
                "Close the tuple type, for example (int, string).");
        if (count < 2U) {
            diagnostic(p->compiler, opening, "error", "E2171",
                       "A tuple type must contain at least two element types.",
                       "Use a tuple type such as (int, string).");
            return TYPE_ERROR;
        }
        if (count > 64U) {
            diagnostic(p->compiler, opening, "error", "E2171",
                       "A tuple type cannot contain more than 64 element types.",
                       "Keep tuple types at 64 elements or fewer, or declare a struct for larger records.");
            return TYPE_ERROR;
        }
        if (!valid || p->compiler->had_error) {
            /* Keep going only if all elements resolved; had_error may be from
               an earlier unrelated diagnostic, so validate explicitly. */
            for (size_t i = 0; i < count; i++) {
                if (elements[i] == TYPE_ERROR) return TYPE_ERROR;
            }
            if (!valid) return TYPE_ERROR;
        }
        return ylang_type_make_tuple(p->compiler, elements, count);
    }
    if (match(p, TOKEN_AMPERSAND)) {
        Token reference_token = p->previous;
        bool mutable_reference = match(p, TOKEN_MUT);
        YType referent = parse_type(p);
        if (referent == TYPE_ERROR) return TYPE_ERROR;
        if (referent == TYPE_VOID || referent == TYPE_NULL) {
            diagnostic(p->compiler, reference_token, "error", "E2190",
                       "A reference must point to a concrete value type.",
                       "Use a reference such as &int, &mut Point, or a reference to another storable type.");
            return TYPE_ERROR;
        }
        return ylang_type_make_reference(p->compiler, referent,
                                         mutable_reference);
    }
    if (match(p, TOKEN_STAR)) {
        Token pointer_token = p->previous;
        bool mutable_pointer = match(p, TOKEN_MUT);
        YType pointee = parse_type(p);
        if (pointee == TYPE_ERROR) return TYPE_ERROR;
        if (!ylang_type_is_valid_raw_pointer_target(p->compiler, pointee)) {
            diagnostic(p->compiler, pointer_token, "error", "E2163",
                       "A raw pointer cannot target void, null, owned values, or types containing owned storage.",
                       "Point to a storable scalar, enum, struct, tuple, or another raw pointer.");
            return TYPE_ERROR;
        }
        return ylang_type_make_raw_pointer(p->compiler, pointee, mutable_pointer);
    }
    Token token = consume(p, TOKEN_IDENTIFIER,
        "Expected a type name such as 'int', 'fixed-width integer', 'float', 'bool', 'char', 'chr', 'byte', 'string', or 'void'.",
        "Write the type before the variable or parameter name.");
    if (token_is(&token, "Array")) {
        consume(p, TOKEN_LESS,
                "Expected '<' after Array.",
                "Write the element type, for example Array<int>.");
        YType element = parse_type(p);
        consume(p, TOKEN_GREATER,
                "Expected '>' after Array element type.",
                "Close the Array type, for example Array<int>.");
        if (element != TYPE_INT) {
            diagnostic(p->compiler, token, "error", "E2175",
                       "Array<T> currently supports int elements only.",
                       "Use Array<int>; additional element types will be enabled after their storage and ownership rules are implemented.");
            return TYPE_ERROR;
        }
        return ylang_type_make_dynamic_array(p->compiler, element);
    }
    if (token_is(&token, "int")) return TYPE_INT;
    if (token_is(&token, "float")) return TYPE_FLOAT;
    if (token_is(&token, "bool")) return TYPE_BOOL;
    if (token_is(&token, "char")) return TYPE_CHAR;
    if (token_is(&token, "chr")) return TYPE_CHR;
    if (token_is(&token, "byte")) return TYPE_BYTE;
    if (token_is(&token, "i8")) return TYPE_I8;
    if (token_is(&token, "i16")) return TYPE_I16;
    if (token_is(&token, "i32")) return TYPE_I32;
    if (token_is(&token, "i64")) return TYPE_I64;
    if (token_is(&token, "u8")) return TYPE_U8;
    if (token_is(&token, "u16")) return TYPE_U16;
    if (token_is(&token, "u32")) return TYPE_U32;
    if (token_is(&token, "u64")) return TYPE_U64;
    if (token_is(&token, "string")) return TYPE_STRING;
    if (token_is(&token, "borrowed_string")) return TYPE_BORROWED_STRING;
    if (token_is(&token, "owned_string")) return TYPE_OWNED_STRING;
    if (token_is(&token, "http_task")) return TYPE_HTTP_TASK;
    if (token_is(&token, "http_stream")) return TYPE_HTTP_STREAM;
    if (token_is(&token, "void")) return TYPE_VOID;
    EnumDecl *enumeration = find_enum(p->compiler, token_copy(p->compiler, token));
    if (enumeration) return enumeration->type;
    StructDecl *structure = find_struct(p->compiler, token_copy(p->compiler, token));
    if (structure) return structure->type;
    diagnostic(p->compiler, token, "error", "E2002", "Unknown type name.",
               "Available built-in types are int, i8, i16, i32, i64, u8, u16, u32, u64, byte, float, bool, char, chr, string, and void; user-defined enums and structs must be declared before use.");
    return TYPE_ERROR;
}

static YType parse_type(Parser *p)
{
    enum { YLANG_MAX_TYPE_NESTING = 64 };
    if (p->type_depth >= YLANG_MAX_TYPE_NESTING) {
        diagnostic(p->compiler, p->current, "error", "E2174",
                   "Type nesting exceeds the maximum supported depth of 64.",
                   "Simplify the nested type or declare an intermediate struct.");
        skip_excessive_type(p);
        return TYPE_ERROR;
    }
    p->type_depth++;
    YType type = parse_type_impl(p);
    p->type_depth--;
    return type;
}

const char *type_name(YType type)
{
    if (type >= TYPE_STRUCT_BASE) return "<struct>";
    if (type >= TYPE_ENUM_BASE) return "<enum>";
    switch (type) {
        case TYPE_INT: return "int";
        case TYPE_FLOAT: return "float";
        case TYPE_BOOL: return "bool";
        case TYPE_CHAR: return "char";
        case TYPE_CHR: return "chr";
        case TYPE_BYTE: return "byte";
        case TYPE_I8: return "i8";
        case TYPE_I16: return "i16";
        case TYPE_I32: return "i32";
        case TYPE_I64: return "i64";
        case TYPE_U8: return "u8";
        case TYPE_U16: return "u16";
        case TYPE_U32: return "u32";
        case TYPE_U64: return "u64";
        case TYPE_RAW_PTR_INT: return "*int";
        case TYPE_MUT_RAW_PTR_INT: return "*mut int";
        case TYPE_NULL: return "null";
        case TYPE_STRING: return "string";
        case TYPE_BORROWED_STRING: return "borrowed_string";
        case TYPE_OWNED_STRING: return "owned_string";
        case TYPE_VOID: return "void";
        case TYPE_HTTP_TASK: return "http_task";
        case TYPE_HTTP_STREAM: return "http_stream";
        case TYPE_ERROR: return "<error>";
    }
    return "<unknown>";
}

static Expr *parse_expression(Parser *p);
static Stmt *parse_statement(Parser *p);
static Stmt *parse_block_after_open(Parser *p, Token opening);
static Expr *parse_precedence(Parser *p, int min_precedence);

static Expr *parse_fstring(Parser *p, Token token)
{
    Expr *expr = new_expr(p->compiler, EXPR_FSTRING, token);
    /* token is f"...". Parse interpolations as independent expression sources,
       while keeping every copied fragment in the compiler arena. */
    if (token.length < 3) {
        diagnostic(p->compiler, token, "error", "E1010", "Invalid f-string.",
                   "Use f\"text {expression}\".");
        return expr;
    }
    const char *inside = token.start + 2;
    size_t length = token.length - 3;
    size_t pos = 0;
    StringBuilder text;
    sb_init(&text);
    while (pos < length) {
        char ch = inside[pos];
        if (ch == '\\' && pos + 1 < length) {
            if (inside[pos + 1U] == 'u' || inside[pos + 1U] == 'U') {
                unsigned char encoded[4];
                size_t encoded_length = 0U;
                size_t consumed = 0U;
                if (!decode_unicode_escape_sequence(inside + pos + 1U,
                                                    length - pos - 1U,
                                                    encoded, &encoded_length,
                                                    &consumed)) {
                    diagnostic(p->compiler, token, "error", "E2016",
                               "Invalid Unicode escape sequence in f-string.",
                               "Use \\u followed by four hex digits or \\U followed by eight valid Unicode scalar hex digits.");
                    pos += 2U;
                } else {
                    if (encoded_length == 1U && encoded[0] == 0U) {
                        diagnostic(p->compiler, token, "error", "E2015",
                                   "F-string text cannot contain NUL bytes.",
                                   "Use a byte buffer for binary data; keep string values NUL-free.");
                    }
                    sb_append_n(&text, (const char *)encoded, encoded_length);
                    pos += consumed + 1U;
                }
                continue;
            }

            unsigned char decoded = 0;
            size_t consumed = 0;
            if (decode_escape_sequence(inside + pos + 1, length - pos - 1,
                                       &decoded, &consumed)) {
                if (decoded == 0U) {
                    diagnostic(p->compiler, token, "error", "E2015",
                               "F-string text cannot contain NUL bytes.",
                               "Use a byte buffer for binary data; keep string values NUL-free.");
                }
                char output = (char)decoded;
                sb_append_n(&text, &output, 1);
                pos += consumed + 1U;
            } else {
                char output = inside[pos + 1U];
                sb_append_n(&text, &output, 1);
                pos += 2U;
            }
            continue;
        }
        if (ch == '{' && pos + 1 < length && inside[pos + 1] == '{') {
            sb_append_n(&text, "{", 1); pos += 2; continue;
        }
        if (ch == '}' && pos + 1 < length && inside[pos + 1] == '}') {
            sb_append_n(&text, "}", 1); pos += 2; continue;
        }
        if (ch == '}') {
            diagnostic(p->compiler, token, "error", "E1011",
                       "Unmatched '}' in f-string.",
                       "Use '}}' or \\} to include a literal closing brace.");
            pos++;
            continue;
        }
        if (ch != '{') {
            sb_append_n(&text, &ch, 1);
            pos++;
            continue;
        }
        if (text.length > 0) {
            FPart part = { .text = arena_strndup(&p->compiler->arena, text.data, text.length), .expression = NULL };
            append_fpart(p->compiler, &expr->as.fstring.parts,
                         &expr->as.fstring.count, part);
            text.length = 0;
            if (text.data) text.data[0] = '\0';
        }
        size_t expr_start = ++pos;
        int depth = 1;
        char quote = '\0';
        bool escaped = false;
        while (pos < length && depth > 0) {
            char inner = inside[pos];
            if (quote) {
                if (escaped) escaped = false;
                else if (inner == '\\') escaped = true;
                else if (inner == quote) quote = '\0';
            } else if (inner == '\"' || inner == '\'') {
                quote = inner;
            } else if (inner == '{') {
                depth++;
            } else if (inner == '}') {
                depth--;
                if (depth == 0) break;
            }
            pos++;
        }
        if (depth != 0) {
            diagnostic(p->compiler, token, "error", "E1012",
                       "Unclosed interpolation in f-string.",
                       "Close the expression with '}', for example f\"value: {count}\".");
            break;
        }
        size_t expr_length = pos - expr_start;
        if (expr_length == 0) {
            diagnostic(p->compiler, token, "error", "E1013",
                       "Empty f-string interpolation.",
                       "Place a variable or expression between the braces.");
        } else {
            char *copy = arena_strndup(&p->compiler->arena, inside + expr_start, expr_length);
            Parser sub;
            int base_col = (int)token.column + 2 + (int)expr_start;
            parser_init(&sub, p->compiler, copy, (int)token.line, base_col);
            Expr *embedded = parse_expression(&sub);
            if (sub.current.type != TOKEN_EOF) {
                diagnostic(p->compiler, sub.current, "error", "E1014",
                           "Unexpected token in f-string expression.",
                           "Keep each interpolation to one valid YLang expression.");
            }
            FPart part = { .text = NULL, .expression = embedded };
            append_fpart(p->compiler, &expr->as.fstring.parts,
                         &expr->as.fstring.count, part);
        }
        pos++; /* closing brace */
    }
    if (text.length > 0 || expr->as.fstring.count == 0) {
        FPart part = { .text = arena_strndup(&p->compiler->arena,
                       text.data ? text.data : "", text.length), .expression = NULL };
        append_fpart(p->compiler, &expr->as.fstring.parts,
                     &expr->as.fstring.count, part);
    }
    sb_destroy(&text);
    return expr;
}

static Expr *parser_make_tuple_member(Compiler *c, Expr *target,
                                       Token index_token)
{
    char *text = token_copy(c, index_token);
    const char *start = text;
    Expr *result = target;
    for (const char *p = text; ; p++) {
        if (*p != '.' && *p != '\0') continue;
        size_t length = (size_t)(p - start);
        if (length == 0U) {
            diagnostic(c, index_token, "error", "E2172",
                       "Tuple element access requires a non-negative decimal index.",
                       "Use an index such as value.0 or value.1.");
            return new_expr(c, EXPR_ERROR, index_token);
        }
        char part[32];
        if (length >= sizeof(part)) {
            diagnostic(c, index_token, "error", "E2172",
                       "Tuple element index is too large.",
                       "Use a smaller non-negative decimal index.");
            return new_expr(c, EXPR_ERROR, index_token);
        }
        memcpy(part, start, length);
        part[length] = '\0';
        for (size_t i = 0; i < length; i++) {
            if (part[i] < '0' || part[i] > '9') {
                diagnostic(c, index_token, "error", "E2172",
                           "Tuple element access requires a non-negative decimal index.",
                           "Use an index such as value.0 or value.1.");
                return new_expr(c, EXPR_ERROR, index_token);
            }
        }
        char *end = NULL;
        errno = 0;
        unsigned long long parsed = strtoull(part, &end, 10);
        if (errno != 0 || end == part || *end != '\0' ||
            parsed > (unsigned long long)SIZE_MAX) {
            diagnostic(c, index_token, "error", "E2172",
                       "Tuple element index is out of range.",
                       "Use a smaller non-negative decimal index.");
            return new_expr(c, EXPR_ERROR, index_token);
        }
        Expr *member_expr = new_expr(c, EXPR_MEMBER, index_token);
        member_expr->as.member.target = result;
        member_expr->as.member.is_tuple_index = true;
        member_expr->as.member.tuple_index = (size_t)parsed;
        member_expr->as.member.name = arena_strndup(&c->arena, part, length);
        result = member_expr;
        if (*p == '\0') break;
        start = p + 1;
    }
    return result;
}

static Expr *parse_primary(Parser *p)
{
    Token token = p->current;
    if (p->current.type == TOKEN_ERROR) {
        if (p->current.type != TOKEN_EOF) advance_parser(p);
        return new_expr(p->compiler, EXPR_ERROR, token);
    }
    if (match(p, TOKEN_NUMBER)) {
        bool hexadecimal = token.length >= 2 && token.start[0] == '0' &&
            (token.start[1] == 'x' || token.start[1] == 'X');
        Expr *expr = new_expr(p->compiler,
            (!hexadecimal &&
             (memchr(token.start, '.', token.length) ||
              memchr(token.start, 'e', token.length) ||
              memchr(token.start, 'E', token.length))) ? EXPR_FLOAT : EXPR_INT, token);
        return expr;
    }
    if (match(p, TOKEN_STRING)) return new_expr(p->compiler, EXPR_STRING, token);
    if (match(p, TOKEN_CHAR)) return new_expr(p->compiler, EXPR_CHAR, token);
    if (match(p, TOKEN_FSTRING)) return parse_fstring(p, token);
    if (match(p, TOKEN_TRUE) || match(p, TOKEN_FALSE)) return new_expr(p->compiler, EXPR_BOOL, token);
    if (match(p, TOKEN_NULL)) return new_expr(p->compiler, EXPR_NULL, token);
    if (match(p, TOKEN_LEFT_BRACKET)) {
        Expr *array = new_expr(p->compiler, EXPR_ARRAY, token);
        if (p->current.type != TOKEN_RIGHT_BRACKET) {
            do {
                Expr *item = parse_expression(p);
                append_ptr(p->compiler, (void ***)&array->as.array.items,
                           &array->as.array.count, item);
            } while (match(p, TOKEN_COMMA) && p->current.type != TOKEN_RIGHT_BRACKET);
        }
        consume(p, TOKEN_RIGHT_BRACKET, "Expected ']' after array literal.",
                "Close the array literal, for example [1, 2, 3].");
        return array;
    }
    if (match(p, TOKEN_IDENTIFIER) || match(p, TOKEN_MOVE)) {
        Expr *expr = new_expr(p->compiler, EXPR_NAME, token);
        char *name = token_copy(p->compiler, token);
        expr->as.name.name = name;
        /* The std namespace uses Rust-style :: qualification in 2.4. */
        if (match(p, TOKEN_DOUBLE_COLON)) {
            Token member = consume(p, TOKEN_IDENTIFIER,
                "Expected a standard-library function after '::'.",
                "Use std::chr(code) or std::ord(character).");
            StringBuilder qualified;
            sb_init(&qualified);
            sb_append(&qualified, "std.");
            sb_append_n(&qualified, member.start, member.length);
            name = arena_strndup(&p->compiler->arena, qualified.data, qualified.length);
            sb_destroy(&qualified);
            expr->as.name.name = name;
            if (match(p, TOKEN_LEFT_PAREN)) {
                Expr *call = new_expr(p->compiler, EXPR_CALL, token);
                call->as.call.name = name;
                while (p->current.type != TOKEN_RIGHT_PAREN && p->current.type != TOKEN_EOF) {
                    Expr *arg = parse_expression(p);
                    append_ptr(p->compiler, (void ***)&call->as.call.args,
                               &call->as.call.count, arg);
                    if (!match(p, TOKEN_COMMA)) break;
                }
                consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after arguments.",
                        "Add ')' after the last argument.");
                return call;
            }
            diagnostic(p->compiler, member, "error", "E2003",
                       "A standard-library namespace member must be called.",
                       "Use std::chr(code) or std::ord(character).");
            return new_expr(p->compiler, EXPR_ERROR, member);
        }
        /* Namespaced standard-library calls use the familiar module.function form. */
        if (match(p, TOKEN_DOT)) {
            if (p->current.type == TOKEN_NUMBER) {
                Token index_token = p->current;
                advance_parser(p);
                return parser_make_tuple_member(p->compiler, expr, index_token);
            }
            Token member = consume(p, TOKEN_IDENTIFIER,
                "Expected a member name after '.'.",
                "For example: math.sqrt(value), string.length(value), io.read_line(), or fs.list_dir(path).");
            if (token_is(&token, "math") || token_is(&token, "string") ||
                token_is(&token, "owned_string") || token_is(&token, "io") ||
                token_is(&token, "path") || token_is(&token, "fs") || token_is(&token, "process") || token_is(&token, "image") ||
                token_is(&token, "gui") || token_is(&token, "http") ||
                token_is(&token, "env") || token_is(&token, "json") ||
                token_is(&token, "tui") || token_is(&token, "terminal") || token_is(&token, "input") ||
                token_is(&token, "voice") || token_is(&token, "ptr") ||
                token_is(&token, "array") || token_is(&token, "random")) {
                StringBuilder qualified;
                sb_init(&qualified);
                sb_append_n(&qualified, token.start, token.length);
                sb_append(&qualified, ".");
                sb_append_n(&qualified, member.start, member.length);
                name = arena_strndup(&p->compiler->arena, qualified.data, qualified.length);
                sb_destroy(&qualified);
            } else {
                EnumDecl *enumeration = find_enum(p->compiler, token_copy(p->compiler, token));
                if (enumeration) {
                    EnumVariant *variant = find_enum_variant(
                        enumeration, token_copy(p->compiler, member));
                    if (!variant) {
                        diagnostic(p->compiler, member, "error", "E2080",
                                   "Unknown variant for this enum type.",
                                   "Use a variant declared inside the enum definition.");
                        return new_expr(p->compiler, EXPR_ERROR, member);
                    }
                    Expr *value = new_expr(p->compiler, EXPR_ENUM_VALUE, token);
                    value->as.enum_value.enumeration = enumeration;
                    value->as.enum_value.variant = variant;
                    value->type = enumeration->type;
                    return value;
                }
                expr->as.name.name = name;
                Expr *member_expr = new_expr(p->compiler, EXPR_MEMBER, token);
                member_expr->as.member.target = expr;
                member_expr->as.member.name = token_copy(p->compiler, member);
                if (match(p, TOKEN_LEFT_PAREN)) {
                    StringBuilder qualified;
                    sb_init(&qualified);
                    sb_append(&qualified, name);
                    sb_append(&qualified, ".");
                    sb_append_n(&qualified, member.start, member.length);
                    Expr *call = new_expr(p->compiler, EXPR_CALL, token);
                    call->as.call.name = arena_strndup(&p->compiler->arena,
                        qualified.data ? qualified.data : "", qualified.length);
                    sb_destroy(&qualified);
                    while (p->current.type != TOKEN_RIGHT_PAREN &&
                           p->current.type != TOKEN_EOF) {
                        Expr *arg = parse_expression(p);
                        append_ptr(p->compiler, (void ***)&call->as.call.args,
                                   &call->as.call.count, arg);
                        if (!match(p, TOKEN_COMMA)) break;
                    }
                    consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after arguments.",
                            "Add ')' after the last argument.");
                    return call;
                }
                return member_expr;
            }
        }
        expr->as.name.name = name;
        if (match(p, TOKEN_LEFT_PAREN)) {
            StructDecl *structure = find_struct(p->compiler, name);
            Expr *call = new_expr(p->compiler,
                                  structure ? EXPR_STRUCT_INIT : EXPR_CALL, token);
            if (structure) call->as.struct_init.structure = structure;
            else call->as.call.name = expr->as.name.name;
            while (p->current.type != TOKEN_RIGHT_PAREN && p->current.type != TOKEN_EOF) {
                Expr *arg = parse_expression(p);
                if (structure) {
                    append_ptr(p->compiler, (void ***)&call->as.struct_init.args,
                               &call->as.struct_init.count, arg);
                } else {
                    append_ptr(p->compiler, (void ***)&call->as.call.args,
                               &call->as.call.count, arg);
                }
                if (!match(p, TOKEN_COMMA)) break;
            }
            consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after arguments.",
                    "Add ')' after the last argument.");
            return call;
        }
        return expr;
    }
    if (match(p, TOKEN_LEFT_PAREN)) {
        Token opening = p->previous;
        if (p->current.type == TOKEN_RIGHT_PAREN) {
            diagnostic(p->compiler, p->current, "error", "E1003",
                       "Expected an expression inside parentheses.",
                       "Use a value, a parenthesized expression, or a tuple literal such as (1, 2).");
            advance_parser(p);
            return new_expr(p->compiler, EXPR_ERROR, opening);
        }
        Expr *first = parse_expression(p);
        if (match(p, TOKEN_COMMA)) {
            Expr *tuple = new_expr(p->compiler, EXPR_TUPLE, opening);
            append_ptr(p->compiler, (void ***)&tuple->as.tuple.items,
                       &tuple->as.tuple.count, first);
            while (p->current.type != TOKEN_RIGHT_PAREN &&
                   p->current.type != TOKEN_EOF) {
                Expr *item = parse_expression(p);
                append_ptr(p->compiler, (void ***)&tuple->as.tuple.items,
                           &tuple->as.tuple.count, item);
                if (!match(p, TOKEN_COMMA)) break;
            }
            consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after tuple literal.",
                    "Close the tuple literal, for example (1, \"two\").");
            if (tuple->as.tuple.count < 2U) {
                diagnostic(p->compiler, opening, "error", "E2172",
                           "A tuple literal must contain at least two values.",
                           "Use a tuple literal such as (1, 2), or remove the trailing comma for a grouped expression.");
                return new_expr(p->compiler, EXPR_ERROR, opening);
            }
            return tuple;
        }
        Expr *expr = first;
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after expression.",
                "Close the expression with ')'.");
        return expr;
    }
    diagnostic(p->compiler, token, "error", "E1003", "Expected an expression.",
               "A value can be a literal, variable, function call, or parenthesized expression.");
    if (p->current.type != TOKEN_EOF) advance_parser(p);
    return new_expr(p->compiler, EXPR_ERROR, token);
}

static int precedence(TokenType type)
{
    switch (type) {
        case TOKEN_EQUAL: case TOKEN_PLUS_EQUAL: return 1;
        case TOKEN_OR: return 2;
        case TOKEN_AND: return 3;
        case TOKEN_PIPE: return 4;
        case TOKEN_CARET: return 5;
        case TOKEN_AMPERSAND: return 6;
        case TOKEN_EQUAL_EQUAL: case TOKEN_BANG_EQUAL: return 7;
        case TOKEN_LESS: case TOKEN_LESS_EQUAL: case TOKEN_GREATER: case TOKEN_GREATER_EQUAL: return 8;
        case TOKEN_SHIFT_LEFT: case TOKEN_SHIFT_RIGHT: return 9;
        case TOKEN_PLUS: case TOKEN_MINUS: return 10;
        case TOKEN_STAR: case TOKEN_SLASH: case TOKEN_PERCENT: return 11;
        default: return 0;
    }
}

static void skip_excessive_expression(Parser *p)
{
    unsigned paren_depth = 0;
    unsigned bracket_depth = 0;

    while (p->current.type != TOKEN_EOF) {
        TokenType type = p->current.type;
        if (paren_depth == 0 && bracket_depth == 0 &&
            (type == TOKEN_SEMICOLON || type == TOKEN_COMMA ||
             type == TOKEN_RIGHT_PAREN || type == TOKEN_RIGHT_BRACKET ||
             type == TOKEN_RIGHT_BRACE)) {
            return;
        }

        if (type == TOKEN_LEFT_PAREN) {
            paren_depth++;
        } else if (type == TOKEN_RIGHT_PAREN) {
            if (paren_depth > 0) paren_depth--;
            else if (bracket_depth == 0) return;
        } else if (type == TOKEN_LEFT_BRACKET) {
            bracket_depth++;
        } else if (type == TOKEN_RIGHT_BRACKET) {
            if (bracket_depth > 0) bracket_depth--;
            else if (paren_depth == 0) return;
        }
        advance_parser(p);
    }
}

static Expr *parse_precedence(Parser *p, int min_precedence)
{
    if (p->expression_depth >= PARSER_MAX_EXPRESSION_DEPTH) {
        diagnostic(p->compiler, p->current, "error", "E1017",
                   "Expression nesting exceeds the maximum supported depth.",
                   "Simplify nested parentheses, unary operators, or nested call/index expressions.");
        skip_excessive_expression(p);
        return new_expr(p->compiler, EXPR_ERROR, p->current);
    }
    p->expression_depth++;

    Expr *left;
    Token op = p->current;
    if (match(p, TOKEN_MINUS) || match(p, TOKEN_NOT) ||
        match(p, TOKEN_BANG) || match(p, TOKEN_TILDE) ||
        match(p, TOKEN_AWAIT) || match(p, TOKEN_AMPERSAND) ||
        match(p, TOKEN_STAR)) {
        op = p->previous;
        bool mutable_borrow = op.type == TOKEN_AMPERSAND && match(p, TOKEN_MUT);
        Expr *right = parse_precedence(p, 12);
        left = new_expr(p->compiler, EXPR_UNARY, op);
        left->as.unary.op = op;
        left->as.unary.right = right;
        left->is_mutable_borrow = mutable_borrow;
    } else {
        left = parse_primary(p);
    }

    for (;;) {
        if (p->current.type == TOKEN_LEFT_BRACKET && min_precedence <= 13) {
            Token bracket = p->current;
            advance_parser(p);
            Expr *index = parse_expression(p);
            consume(p, TOKEN_RIGHT_BRACKET, "Expected ']' after array index.",
                    "Close the index expression with ']'.");
            Expr *indexed = new_expr(p->compiler, EXPR_INDEX, bracket);
            indexed->as.index.target = left;
            indexed->as.index.index = index;
            left = indexed;
            continue;
        }
        if (p->current.type == TOKEN_DOT && min_precedence <= 12) {
            Token dot = p->current;
            advance_parser(p);
            if (p->current.type == TOKEN_NUMBER) {
                Token index_token = p->current;
                advance_parser(p);
                left = parser_make_tuple_member(p->compiler, left, index_token);
                continue;
            }
            Token member = consume(p, TOKEN_IDENTIFIER,
                "Expected a member name or tuple index after '.'.",
                "Write a field access such as 'point.x' or a tuple access such as 'pair.0'.");
            Expr *member_expr = new_expr(p->compiler, EXPR_MEMBER, dot);
            member_expr->as.member.target = left;
            member_expr->as.member.name = token_copy(p->compiler, member);
            left = member_expr;
            continue;
        }
        if (p->current.type == TOKEN_PLUS_PLUS) {
            op = p->current;
            if (min_precedence > 1) break;
            advance_parser(p);
            if (left->kind != EXPR_NAME && left->kind != EXPR_MEMBER) {
                diagnostic(p->compiler, op, "error", "E2093",
                           "The '++' operator requires a mutable variable or struct field.",
                           "Use 'count++' or increment a numeric field of a mutable struct variable.");
                left = new_expr(p->compiler, EXPR_ERROR, op);
                continue;
            }
            Token one_token = op;
            one_token.start = "1";
            one_token.length = 1;
            Expr *one = new_expr(p->compiler, EXPR_INT, one_token);
            one->is_min_int = false;
            Token plus_token = op;
            plus_token.type = TOKEN_PLUS;
            plus_token.start = "+";
            plus_token.length = 1;
            Expr *sum = new_expr(p->compiler, EXPR_BINARY, plus_token);
            sum->as.binary.left = left;
            sum->as.binary.right = one;
            sum->as.binary.op = plus_token;
            Expr *assign = new_expr(p->compiler, EXPR_ASSIGN, op);
            assign->as.assign.target = left;
            assign->as.assign.right = sum;
            assign->as.assign.variable = NULL;
            left = assign;
            continue;
        }
        int prec = precedence(p->current.type);
        if (prec == 0 || prec < min_precedence) break;
        op = p->current;
        advance_parser(p);
        int next_min = prec + ((op.type == TOKEN_EQUAL || op.type == TOKEN_PLUS_EQUAL) ? 0 : 1);
        Expr *right = parse_precedence(p, next_min);
        if (op.type == TOKEN_EQUAL || op.type == TOKEN_PLUS_EQUAL) {
            bool reference_dereference = left->kind == EXPR_UNARY &&
                left->as.unary.op.type == TOKEN_STAR;
            if (left->kind != EXPR_NAME && left->kind != EXPR_INDEX &&
                left->kind != EXPR_MEMBER && !reference_dereference) {
                diagnostic(p->compiler, op, "error", "E1004",
                           "The left side of an assignment must be a variable, field, array element, or dereferenced mutable reference.",
                           "Write an assignment such as 'count = count + 1;', 'values[0] = 1;', 'point.x = 10;', or '*reference = 10;'.");
                left = new_expr(p->compiler, EXPR_ERROR, op);
            } else {
                Expr *assign = new_expr(p->compiler, EXPR_ASSIGN, op);
                assign->as.assign.target = left;
                assign->as.assign.is_compound = op.type == TOKEN_PLUS_EQUAL;
                assign->as.assign.right = right;
                assign->as.assign.variable = NULL;
                left = assign;
            }
        } else {
            Expr *binary = new_expr(p->compiler, EXPR_BINARY, op);
            binary->as.binary.left = left;
            binary->as.binary.right = right;
            binary->as.binary.op = op;
            left = binary;
        }
    }
    p->expression_depth--;
    return left;
}

static Expr *parse_expression(Parser *p)
{
    return parse_precedence(p, 1);
}

static Stmt *parse_block_after_open(Parser *p, Token opening)
{
    Stmt *block = new_stmt(p->compiler, STMT_BLOCK, opening);
    while (p->current.type != TOKEN_RIGHT_BRACE && p->current.type != TOKEN_EOF) {
        Token before = p->current;
        Stmt *stmt = parse_statement(p);
        if (stmt) append_ptr(p->compiler, (void ***)&block->as.block.items,
                             &block->as.block.count, stmt);
        if (p->current.start == before.start && p->current.type == before.type) {
            if (p->current.type != TOKEN_EOF) advance_parser(p);
            else break;
        }
    }
    consume(p, TOKEN_RIGHT_BRACE, "Expected '}' to close this block.",
            "Add a closing brace matching the opening '{'.");
    return block;
}

static Stmt *parse_variable(Parser *p, bool global)
{
    Token start = p->previous;
    bool is_const = start.type != TOKEN_MUT;
    bool is_compile_time_const = start.type == TOKEN_CONST;
    if (start.type == TOKEN_LET && match(p, TOKEN_CONST)) {
        /* Accept the 2.3 spelling during the 2.4 migration window. */
        is_const = true;
        is_compile_time_const = true;
    } else if (start.type == TOKEN_LET && match(p, TOKEN_MUT)) {
        /* Also accept the familiar Rust-style spelling: let mut name: Type. */
        is_const = false;
    }
    Parser lookahead = *p;
    if (lookahead.current.type == TOKEN_IDENTIFIER) advance_parser(&lookahead);
    bool name_first = lookahead.previous.type == TOKEN_IDENTIFIER &&
                      lookahead.current.type == TOKEN_COLON;
    Token name_token = synthetic_token(TOKEN_IDENTIFIER, p->current);
    YType type;
    if (name_first) {
        name_token = consume(p, TOKEN_IDENTIFIER,
            "Expected a variable name after the declaration keyword.",
            "For example: let count: int = 0;");
        consume(p, TOKEN_COLON,
                "Expected ':' between the variable name and its type.",
                "Use the form 'let count: int = 0;'.");
        type = parse_type(p);
    } else {
        type = parse_type(p);
    }
    if (type == TYPE_BORROWED_STRING) {
        diagnostic(p->compiler, p->previous, "error", "E2120",
                   "borrowed_string can only be used as a function parameter type.",
                   "Use borrowed_string in a parameter list, or use string / owned_string for stored values.");
    }
    bool is_array = false;
    bool has_explicit_array_length = false;
    size_t explicit_array_length = 0U;
    if (match(p, TOKEN_LEFT_BRACKET)) {
        is_array = true;
        has_explicit_array_length = true;
        Token length_token = consume(p, TOKEN_NUMBER,
            "Expected a positive integer array length inside brackets.",
            "Use a fixed-size type such as int[4].");
        if (length_token.length > 0U) {
            char *length_text = token_copy(p->compiler, length_token);
            char *end = NULL;
            errno = 0;
            unsigned long long parsed = strtoull(length_text, &end, 0);
            if (errno != 0 || end == length_text || *end != '\0' ||
                parsed == 0ULL || parsed > (unsigned long long)SIZE_MAX) {
                diagnostic(p->compiler, length_token, "error", "E2016",
                           "Array length must be a positive compile-time integer literal.",
                           "Use a positive decimal or hexadecimal integer literal, for example int[4].");
            } else {
                explicit_array_length = (size_t)parsed;
            }
        }
        consume(p, TOKEN_RIGHT_BRACKET, "Expected ']' after the fixed array length.",
                "Close the array type, for example int[4].");
    }
    if (!name_first) {
        name_token = consume(p, TOKEN_IDENTIFIER,
            "Expected a variable name after its type.",
            "Use 'let count: int = 0;' or the legacy 'let int count = 0;'.");
    }
    if (match(p, TOKEN_LEFT_BRACKET)) {
        if (is_array) {
            diagnostic(p->compiler, name_token, "error", "E2016",
                       "An array declaration cannot specify its length twice.",
                       "Put the fixed length in the type, for example let values: int[4] = [1, 2, 3, 4].");
        } else {
            is_array = true;
            consume(p, TOKEN_RIGHT_BRACKET, "Array declarations use empty brackets after the name.",
                    "Use a declaration such as 'let int values[] = [1, 2, 3];'.");
        }
    }
    if (is_array && is_compile_time_const) {
        diagnostic(p->compiler, name_token, "error", "E2017",
                   "Immutable arrays are not supported yet.",
                   "Use a mutable array declaration for now.");
    }
    Expr *initializer = NULL;
    if (match(p, TOKEN_EQUAL)) initializer = parse_expression(p);
    if (is_array && !initializer) {
        diagnostic(p->compiler, name_token, "error", "E2018",
                   "An array declaration requires an initializer in this release.",
                   "Initialize it with an array literal, for example [1, 2, 3].");
    }
    if (!is_array && initializer && initializer->kind == EXPR_ARRAY) {
        diagnostic(p->compiler, name_token, "error", "E2019",
                   "An array literal requires an array declaration.",
                   "Declare the variable with empty brackets after its name, such as 'let int values[] = [1, 2, 3];'.");
    }
    if (is_const && !initializer) {
        diagnostic(p->compiler, name_token, "error", "E2003",
                   "An immutable binding must be initialized at declaration.",
                   "Give it an initial value, for example 'let limit: int = 10;'.");
    }
    consume(p, TOKEN_SEMICOLON, "Expected ';' after variable declaration.",
            "The declaration may be missing ';' before this token.");
    VarDecl *var = new_var(p->compiler, name_token, token_copy(p->compiler, name_token),
                           type, is_const, global, initializer);
    var->is_compile_time_const = is_compile_time_const;
    var->is_array = is_array;
    var->has_explicit_array_length = has_explicit_array_length;
    var->array_length = has_explicit_array_length ? explicit_array_length :
                        (is_array && initializer && initializer->kind == EXPR_ARRAY ?
                         initializer->as.array.count : 0U);
    Stmt *stmt = new_stmt(p->compiler, STMT_VAR, start);
    stmt->as.variable = var;
    return stmt;
}

static Stmt *parse_if_after_keyword(Parser *p, Token token)
{
    Stmt *stmt = new_stmt(p->compiler, STMT_IF, token);
    consume(p, TOKEN_LEFT_PAREN, "Expected '(' after if.",
            "Use if (condition) { ... }.");
    stmt->as.if_stmt.condition = parse_expression(p);
    consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after if condition.",
            "Close the condition before the block.");
    consume(p, TOKEN_LEFT_BRACE, "Expected '{' before the if body.",
            "Start the block with '{'.");
    stmt->as.if_stmt.then_branch = parse_block_after_open(p, p->previous);
    if (match(p, TOKEN_ELSE)) {
        if (match(p, TOKEN_IF)) {
            if (p->statement_depth >= PARSER_MAX_STATEMENT_DEPTH) {
                if (!p->statement_depth_reported) {
                    diagnostic(p->compiler, p->previous, "error", "E1018",
                               "Maximum statement nesting depth exceeded.",
                               "Reduce nested blocks and control-flow statements; the limit is 256 levels.");
                    p->statement_depth_reported = true;
                }
                synchronize(p);
            } else {
                p->statement_depth++;
                stmt->as.if_stmt.else_branch = parse_if_after_keyword(p, p->previous);
                p->statement_depth--;
            }
        } else {
            consume(p, TOKEN_LEFT_BRACE, "Expected '{' before else body.",
                    "Start the else block with '{'.");
            stmt->as.if_stmt.else_branch = parse_block_after_open(p, p->previous);
        }
    }
    return stmt;
}

static Stmt *parse_match_after_keyword(Parser *p, Token token)
{
    Stmt *stmt = new_stmt(p->compiler, STMT_MATCH, token);
    consume(p, TOKEN_LEFT_PAREN, "Expected '(' after match.",
            "Write match (value) { EnumName.Variant -> { ... } }.");
    stmt->as.match_stmt.value = parse_expression(p);
    consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after match value.",
            "Close the matched expression with ')'.");
    consume(p, TOKEN_LEFT_BRACE, "Expected '{' before match arms.",
            "Place one EnumName.Variant -> statement arm inside braces for each variant.");
    while (p->current.type != TOKEN_RIGHT_BRACE &&
           p->current.type != TOKEN_EOF) {
        Token arm_token = p->current;
        Expr *pattern = parse_expression(p);
        MatchArm *arm = arena_alloc(&p->compiler->arena, sizeof(*arm));
        arm->token = arm_token;
        if (pattern->kind != EXPR_ENUM_VALUE) {
            diagnostic(p->compiler, pattern->token, "error", "E2084",
                       "A match arm must name an enum variant.",
                       "Use a pattern such as Direction.North -> { ... }.");
        } else {
            arm->variant = pattern->as.enum_value.variant;
        }
        consume(p, TOKEN_ARROW, "Expected '->' after the match variant.",
                "Use EnumName.Variant -> { ... }.");
        arm->body = parse_statement(p);
        append_ptr(p->compiler, (void ***)&stmt->as.match_stmt.arms,
                   &stmt->as.match_stmt.arm_count, arm);
        if (match(p, TOKEN_COMMA) || match(p, TOKEN_SEMICOLON)) continue;
        if (p->current.type != TOKEN_RIGHT_BRACE &&
            p->current.start == arm_token.start &&
            p->current.type == arm_token.type) {
            advance_parser(p);
        }
    }
    consume(p, TOKEN_RIGHT_BRACE, "Expected '}' after match arms.",
            "Close the match statement with '}'.");
    return stmt;
}

static Stmt *parse_switch_after_keyword(Parser *p, Token token)
{
    Stmt *stmt = new_stmt(p->compiler, STMT_SWITCH, token);
    consume(p, TOKEN_LEFT_PAREN, "Expected '(' after switch.",
            "Write switch (value) { case 1: ... break; default: ... }.");
    stmt->as.switch_stmt.value = parse_expression(p);
    consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after switch value.",
            "Close the switch selector with ')'.");
    consume(p, TOKEN_LEFT_BRACE, "Expected '{' before switch arms.",
            "Place case labels and an optional default label inside braces.");

    while (p->current.type != TOKEN_RIGHT_BRACE &&
           p->current.type != TOKEN_EOF) {
        Token arm_token = p->current;
        SwitchArm *arm = arena_alloc(&p->compiler->arena, sizeof(*arm));
        arm->token = arm_token;
        arm->label = NULL;
        arm->body = NULL;
        arm->constant_value = 0;
        arm->is_constant = false;
        arm->is_default = false;
        if (match(p, TOKEN_CASE)) {
            arm->label = parse_expression(p);
            consume(p, TOKEN_COLON, "Expected ':' after switch case value.",
                    "Write case CONSTANT: followed by its statements.");
        } else if (match(p, TOKEN_DEFAULT)) {
            arm->is_default = true;
            consume(p, TOKEN_COLON, "Expected ':' after default.",
                    "Write default: followed by its statements.");
        } else {
            diagnostic(p->compiler, p->current, "error", "E1002",
                       "Expected 'case' or 'default' in switch body.",
                       "Start each switch arm with case CONSTANT: or default:.");
            advance_parser(p);
            continue;
        }

        Stmt *body = new_stmt(p->compiler, STMT_BLOCK, arm_token);
        while (p->current.type != TOKEN_CASE &&
               p->current.type != TOKEN_DEFAULT &&
               p->current.type != TOKEN_RIGHT_BRACE &&
               p->current.type != TOKEN_EOF) {
            Token before = p->current;
            Stmt *item = parse_statement(p);
            if (item) append_ptr(p->compiler, (void ***)&body->as.block.items,
                                 &body->as.block.count, item);
            if (p->current.start == before.start && p->current.type == before.type) {
                if (p->current.type != TOKEN_EOF) advance_parser(p);
                else break;
            }
        }
        arm->body = body;
        append_ptr(p->compiler, (void ***)&stmt->as.switch_stmt.arms,
                   &stmt->as.switch_stmt.arm_count, arm);
    }

    consume(p, TOKEN_RIGHT_BRACE, "Expected '}' after switch arms.",
            "Close the switch statement with '}'.");
    return stmt;
}

static Stmt *parse_statement_impl(Parser *p)
{
    Token token = p->current;
    if (match(p, TOKEN_UNSAFE)) {
        consume(p, TOKEN_LEFT_BRACE,
                "Expected '{' after unsafe.",
                "Write unsafe { ... } with pointer operations in the block.");
        Stmt *stmt = new_stmt(p->compiler, STMT_UNSAFE, token);
        stmt->as.unsafe_body = parse_block_after_open(p, p->previous);
        return stmt;
    }
    if (p->current.type == TOKEN_IDENTIFIER && token_is(&p->current, "match")) {
        advance_parser(p);
        return parse_match_after_keyword(p, token);
    }
    if (match(p, TOKEN_SWITCH)) return parse_switch_after_keyword(p, token);
    if (match(p, TOKEN_LET) || match(p, TOKEN_MUT) || match(p, TOKEN_CONST))
        return parse_variable(p, false);
    if (match(p, TOKEN_LEFT_BRACE)) return parse_block_after_open(p, token);

    if (match(p, TOKEN_PRINT)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_PRINT, token);
        consume(p, TOKEN_LEFT_PAREN, "Expected '(' after print.",
                "Use print(expression);.");
        if (p->current.type != TOKEN_RIGHT_PAREN) {
            do {
                Expr *arg = parse_expression(p);
                append_ptr(p->compiler, (void ***)&stmt->as.print.args,
                           &stmt->as.print.count, arg);
            } while (match(p, TOKEN_COMMA));
        }
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after print arguments.",
                "Close the print call with ')'.");
        consume(p, TOKEN_SEMICOLON, "Expected ';' after print statement.",
                "Write print(value);.");
        if (stmt->as.print.count == 0) {
            diagnostic(p->compiler, token, "error", "E1015",
                       "print() needs at least one value.",
                       "For a blank line, use print(\"\");.");
        }
        return stmt;
    }

    if (match(p, TOKEN_IF)) return parse_if_after_keyword(p, token);

    if (match(p, TOKEN_LOOP)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_LOOP, token);
        consume(p, TOKEN_LEFT_PAREN, "Expected '()' after loop.",
                "Write loop() { ... }.");
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after loop's opening parenthesis.",
                "Write loop() with empty parentheses.");
        consume(p, TOKEN_LEFT_BRACE, "Expected '{' before loop body.",
                "Start the loop body with '{'.");
        stmt->as.loop_body = parse_block_after_open(p, p->previous);
        return stmt;
    }

    if (match(p, TOKEN_WHILE)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_WHILE, token);
        consume(p, TOKEN_LEFT_PAREN, "Expected '(' after while.",
                "Write while (condition) { ... }.");
        stmt->as.while_stmt.condition = parse_expression(p);
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after while condition.",
                "Close the condition with ')'.");
        stmt->as.while_stmt.body = parse_statement(p);
        return stmt;
    }

    if (match(p, TOKEN_FOR)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_FOR, token);
        consume(p, TOKEN_LEFT_PAREN, "Expected '(' after for.",
                "Write for (let int i = 0; i < limit; i = i + 1) { ... }.");
        if (match(p, TOKEN_SEMICOLON)) {
            stmt->as.for_stmt.initializer = NULL;
        } else if (match(p, TOKEN_LET) || match(p, TOKEN_MUT) || match(p, TOKEN_CONST)) {
            stmt->as.for_stmt.initializer = parse_variable(p, false);
        } else {
            Stmt *init = new_stmt(p->compiler, STMT_EXPR, p->current);
            init->as.expression = parse_expression(p);
            consume(p, TOKEN_SEMICOLON, "Expected ';' after for initializer.",
                    "Separate the initializer and condition with ';'.");
            stmt->as.for_stmt.initializer = init;
        }
        if (p->current.type != TOKEN_SEMICOLON)
            stmt->as.for_stmt.condition = parse_expression(p);
        consume(p, TOKEN_SEMICOLON, "Expected ';' after for condition.",
                "Separate the condition and increment with ';'.");
        if (p->current.type != TOKEN_RIGHT_PAREN)
            stmt->as.for_stmt.increment = parse_expression(p);
        consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after for clauses.",
                "Close the for header with ')'.");
        stmt->as.for_stmt.body = parse_statement(p);
        return stmt;
    }

    if (match(p, TOKEN_BREAK)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_BREAK, token);
        consume(p, TOKEN_SEMICOLON, "Expected ';' after break.", "Write break;.");
        return stmt;
    }
    if (match(p, TOKEN_CONTINUE)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_CONTINUE, token);
        consume(p, TOKEN_SEMICOLON, "Expected ';' after continue.", "Write continue;.");
        return stmt;
    }
    if (match(p, TOKEN_RETURN)) {
        Stmt *stmt = new_stmt(p->compiler, STMT_RETURN, token);
        if (p->current.type != TOKEN_SEMICOLON) stmt->as.return_value = parse_expression(p);
        consume(p, TOKEN_SEMICOLON, "Expected ';' after return.", "End the return statement with ';'.");
        return stmt;
    }

    Expr *expr = parse_expression(p);
    Stmt *stmt = new_stmt(p->compiler, STMT_EXPR, token);
    stmt->as.expression = expr;
    consume(p, TOKEN_SEMICOLON, "Expected ';' after expression.",
            "End the statement with ';'.");
    return stmt;
}

static Stmt *parse_statement(Parser *p)
{
    if (p->statement_depth >= PARSER_MAX_STATEMENT_DEPTH) {
        if (!p->statement_depth_reported) {
            diagnostic(p->compiler, p->current, "error", "E1018",
                       "Maximum statement nesting depth exceeded.",
                       "Reduce nested blocks and control-flow statements; the limit is 256 levels.");
            p->statement_depth_reported = true;
        }

        /* Discard the over-deep block iteratively instead of recursing further. */
        unsigned brace_depth = 0U;
        unsigned paren_depth = 0U;
        unsigned bracket_depth = 0U;
        bool saw_block = false;
        while (p->current.type != TOKEN_EOF) {
            if (p->current.type == TOKEN_LEFT_BRACE) {
                brace_depth++;
                saw_block = true;
            } else if (p->current.type == TOKEN_RIGHT_BRACE) {
                if (brace_depth == 0U) break;
                brace_depth--;
                if (saw_block && brace_depth == 0U) {
                    advance_parser(p);
                    break;
                }
            } else if (p->current.type == TOKEN_LEFT_PAREN) {
                paren_depth++;
            } else if (p->current.type == TOKEN_RIGHT_PAREN) {
                if (paren_depth > 0U) paren_depth--;
            } else if (p->current.type == TOKEN_LEFT_BRACKET) {
                bracket_depth++;
            } else if (p->current.type == TOKEN_RIGHT_BRACKET) {
                if (bracket_depth > 0U) bracket_depth--;
            } else if (p->current.type == TOKEN_SEMICOLON &&
                       brace_depth == 0U && paren_depth == 0U &&
                       bracket_depth == 0U) {
                advance_parser(p);
                break;
            }
            advance_parser(p);
        }
        return new_stmt(p->compiler, STMT_BLOCK, p->current);
    }

    p->statement_depth++;
    Stmt *stmt = parse_statement_impl(p);
    p->statement_depth--;
    return stmt;
}

static Function *parse_extern_function(Parser *p)
{
    Token string_token = consume(p, TOKEN_STRING,
        "Expected \"C\" after extern.",
        "Use 'extern \"C\" function name(...) -> type;'.");
    bool valid_abi = string_token.length == 3U &&
                     string_token.start[0] == '"' &&
                     string_token.start[1] == 'C' &&
                     string_token.start[2] == '"';
    if (!valid_abi) {
        diagnostic(p->compiler, string_token, "error", "E2160",
                   "Only the C calling convention is supported by FFI.",
                   "Use extern \"C\" for a C ABI declaration.");
    }
    Token function_token = consume(p, TOKEN_FUNCTION,
        "Expected 'function' after extern \"C\".",
        "Use 'extern \"C\" function name(...) -> type;'.");
    (void)function_token;
    Token name_token = consume(p, TOKEN_IDENTIFIER,
        "Expected an external function name.",
        "Use a static C symbol name without spaces or quotes.");
    if (name_token.length == 0U) return NULL;
    Function *function = arena_alloc(&p->compiler->arena, sizeof(*function));
    function->token = name_token;
    function->name = token_copy(p->compiler, name_token);
    function->c_name = arena_alloc(&p->compiler->arena, strlen(function->name) + 1U);
    (void)snprintf(function->c_name, strlen(function->name) + 1U, "%s", function->name);
    function->is_extern = true;
    function->module = p->compiler->current_module;
    consume(p, TOKEN_LEFT_PAREN,
            "Expected '(' after external function name.",
            "Write the parameter list inside parentheses.");
    if (p->current.type != TOKEN_RIGHT_PAREN) {
        do {
            YType type = parse_type(p);
            Token param_name = consume(p, TOKEN_IDENTIFIER,
                "Expected a parameter name after its type.",
                "Use the legacy FFI form: extern \"C\" function name(int value) -> int;");
            VarDecl *param = new_var(p->compiler, param_name,
                token_copy(p->compiler, param_name), type, false, false, NULL);
            param->initialized = true;
            append_ptr(p->compiler, (void ***)&function->params,
                       &function->param_count, param);
            if (!match(p, TOKEN_COMMA)) break;
        } while (p->current.type != TOKEN_RIGHT_PAREN);
    }
    consume(p, TOKEN_RIGHT_PAREN,
            "Expected ')' after external function parameters.",
            "Close the external function parameter list.");
    consume(p, TOKEN_ARROW,
            "Expected '->' before the external return type.",
            "Specify a supported C ABI return type.");
    function->return_type = parse_type(p);
    function->body = NULL;
    consume(p, TOKEN_SEMICOLON,
            "Expected ';' after external function declaration.",
            "External declarations do not have a YLang body.");
    return function;
}

static Function *parse_function(Parser *p)
{
    Token start = p->previous;
    bool new_syntax = start.type == TOKEN_FN;
    YType declared_return_type = TYPE_ERROR;
    if (new_syntax) declared_return_type = parse_type(p);
    Token name_token;
    if (p->current.type == TOKEN_MOVE) {
        advance_parser(p);
        name_token = p->previous;
    } else {
        name_token = consume(p, TOKEN_IDENTIFIER,
            new_syntax ? "Expected a function name after its return type."
                       : "Expected a function name after 'function'.",
            new_syntax ? "For example: fn int add(a: int, b: int) { ... }"
                       : "For example: function add(int a, int b) -> int { ... }");
    }
    Function *function = arena_alloc(&p->compiler->arena, sizeof(*function));
    function->token = name_token;
    function->name = token_copy(p->compiler, name_token);
    function->is_extern = false;
    function->c_name = arena_alloc(&p->compiler->arena, strlen(function->name) + 8);
    (void)sprintf(function->c_name, "yl_fn_%s", function->name);
    consume(p, TOKEN_LEFT_PAREN, "Expected '(' after function name.",
            "Write the parameter list inside parentheses.");
    if (p->current.type != TOKEN_RIGHT_PAREN) {
        do {
            Token param_type_token = p->current;
            Token param_name;
            YType type;
            if (new_syntax) {
                param_name = consume(p, TOKEN_IDENTIFIER,
                    "Expected a parameter name.",
                    "Use the form 'name: Type'.");
                consume(p, TOKEN_COLON,
                        "Expected ':' between the parameter name and its type.",
                        "Use the form 'fn void greet(name: string) { ... }'.");
                type = parse_type(p);
            } else {
                type = parse_type(p);
                param_name = consume(p, TOKEN_IDENTIFIER,
                    "Expected a parameter name after its type.",
                    "For example: function greet(string name) -> void.");
            }
            VarDecl *param = new_var(p->compiler, param_name,
                token_copy(p->compiler, param_name), type, false, false, NULL);
            if (match(p, TOKEN_LEFT_BRACKET)) {
                param->is_array = true;
                consume(p, TOKEN_RIGHT_BRACKET,
                        "Array parameters use empty brackets after the name.",
                        "Use syntax such as function sum(int values[]) -> int.");
            }
            param->initialized = true;
            if (type == TYPE_BORROWED_STRING) param->is_const = true;
            (void)param_type_token;
            append_ptr(p->compiler, (void ***)&function->params,
                       &function->param_count, param);
        } while (match(p, TOKEN_COMMA));
    }
    consume(p, TOKEN_RIGHT_PAREN, "Expected ')' after parameters.",
            "Close the parameter list with ')'.");
    if (new_syntax) {
        function->return_type = declared_return_type;
    } else {
        consume(p, TOKEN_ARROW, "Expected '->' before function return type.",
                "For example: function main() -> int { ... }");
        function->return_type = parse_type(p);
    }
    if (function->return_type == TYPE_BORROWED_STRING) {
        diagnostic(p->compiler, function->token, "error", "E2120",
                   "A borrowed_string cannot be returned.",
                   "Return an owned_string with move(name), or return a regular string copy.");
        function->return_type = TYPE_VOID;
    }
    if (function->return_type == TYPE_ERROR) function->return_type = TYPE_VOID;
    consume(p, TOKEN_LEFT_BRACE, "Expected '{' before function body.",
            "Start the function body with '{'.");
    function->body = parse_block_after_open(p, p->previous);
    (void)start;
    return function;
}

static EnumDecl *parse_enum(Parser *p, Token enum_token)
{
    Token name_token = consume(p, TOKEN_IDENTIFIER,
        "Expected an enum name after 'enum'.",
        "Use a declaration such as enum Color { Red, Green, Blue }.");
    if (name_token.length == 0) return NULL;

    const char *name = token_copy(p->compiler, name_token);
    for (size_t i = 0; i < p->compiler->enum_count; i++) {
        EnumDecl *existing = p->compiler->enums[i];
        if (existing->module == p->compiler->current_module &&
            strcmp(existing->name, name) == 0) {
            diagnostic(p->compiler, name_token, "error", "E2081",
                       "This enum type is already declared in the current module.",
                       "Choose a unique enum type name.");
            break;
        }
    }

    EnumDecl *enumeration = arena_alloc(&p->compiler->arena, sizeof(*enumeration));
    enumeration->token = enum_token;
    enumeration->name = (char *)name;
    enumeration->type = (YType)(TYPE_ENUM_BASE + p->compiler->enum_count);
    enumeration->module = p->compiler->current_module;
    append_ptr(p->compiler, (void ***)&p->compiler->enums,
               &p->compiler->enum_count, enumeration);

    consume(p, TOKEN_LEFT_BRACE, "Expected '{' after the enum name.",
            "List enum variants inside braces, for example enum Color { Red, Green }.");
    while (p->current.type != TOKEN_RIGHT_BRACE &&
           p->current.type != TOKEN_EOF) {
        Token variant_token = consume(p, TOKEN_IDENTIFIER,
            "Expected an enum variant name.",
            "Use a variant identifier such as Red or Green.");
        if (variant_token.length == 0) break;
        char *variant_name = token_copy(p->compiler, variant_token);
        if (find_enum_variant(enumeration, variant_name)) {
            diagnostic(p->compiler, variant_token, "error", "E2082",
                       "This enum variant is declared more than once.",
                       "Each variant name must be unique within its enum.");
        } else {
            EnumVariant *variant = arena_alloc(&p->compiler->arena, sizeof(*variant));
            variant->token = variant_token;
            variant->name = variant_name;
            variant->value = (int64_t)enumeration->variant_count;
            variant->enumeration = enumeration;
            append_ptr(p->compiler, (void ***)&enumeration->variants,
                       &enumeration->variant_count, variant);
        }
        if (match(p, TOKEN_COMMA)) {
            if (p->current.type == TOKEN_RIGHT_BRACE) break;
        } else {
            break;
        }
    }
    if (enumeration->variant_count == 0) {
        diagnostic(p->compiler, name_token, "error", "E2083",
                   "An enum must declare at least one variant.",
                   "Add one or more variants inside the braces.");
    }
    consume(p, TOKEN_RIGHT_BRACE, "Expected '}' after enum variants.",
            "Close the enum declaration with '}'.");
    (void)match(p, TOKEN_SEMICOLON);
    return enumeration;
}

static void parser_validate_raw_pointer_targets(Compiler *compiler,
                                                 YType type, Token token,
                                                 unsigned depth)
{
    if (depth > 64U) return;
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (!composite) return;

    switch (composite->kind) {
        case COMPOSITE_RAW_POINTER:
            if (!ylang_type_is_valid_raw_pointer_target(
                    compiler, composite->element)) {
                diagnostic(compiler, token, "error", "E2163",
                           "A raw pointer cannot target void, null, owned values, or types containing owned storage.",
                           "Point to a storable scalar, enum, struct, tuple, or another raw pointer.");
            }
            /* A pointer may itself point to another pointer or a tuple that
               contains pointers. Revalidate those nested types after any
               recursively declared struct has finished collecting fields. */
            parser_validate_raw_pointer_targets(compiler, composite->element,
                                                token, depth + 1U);
            break;
        case COMPOSITE_TUPLE:
            for (size_t i = 0; i < composite->element_count; i++) {
                parser_validate_raw_pointer_targets(compiler,
                    composite->elements[i], token, depth + 1U);
            }
            break;
        case COMPOSITE_OPTION:
        case COMPOSITE_SLICE:
        case COMPOSITE_REFERENCE:
        case COMPOSITE_DYNAMIC_ARRAY:
            parser_validate_raw_pointer_targets(compiler, composite->element,
                                                token, depth + 1U);
            break;
        case COMPOSITE_RESULT:
            parser_validate_raw_pointer_targets(compiler, composite->element,
                                                token, depth + 1U);
            parser_validate_raw_pointer_targets(compiler, composite->second,
                                                token, depth + 1U);
            break;
    }
}

static StructDecl *parse_struct(Parser *p, Token struct_token)
{
    Token name_token = consume(p, TOKEN_IDENTIFIER,
        "Expected a struct name after 'struct'.",
        "Use a declaration such as struct Point { float x; float y; }.");
    if (name_token.length == 0) return NULL;
    char *name = token_copy(p->compiler, name_token);

    if (find_struct(p->compiler, name) || find_enum(p->compiler, name)) {
        diagnostic(p->compiler, name_token, "error", "E2070",
                   "This type name is already declared in the current module.",
                   "Choose a unique name for the struct or enum.");
    }

    StructDecl *structure = arena_alloc(&p->compiler->arena, sizeof(*structure));
    structure->token = struct_token;
    structure->name = name;
    structure->type = (YType)(TYPE_STRUCT_BASE + p->compiler->struct_count);
    structure->module = p->compiler->current_module;
    size_t c_name_size = strlen(name) + 48;
    structure->c_name = arena_alloc(&p->compiler->arena, c_name_size);
    (void)snprintf(structure->c_name, c_name_size, "yl_struct_%zu_%s",
                   p->compiler->struct_count, name);
    append_ptr(p->compiler, (void ***)&p->compiler->structs,
               &p->compiler->struct_count, structure);

    consume(p, TOKEN_LEFT_BRACE, "Expected '{' after the struct name.",
            "List typed fields inside the braces.");
    while (p->current.type != TOKEN_RIGHT_BRACE &&
           p->current.type != TOKEN_EOF) {
        Token field_type_token = p->current;
        YType field_type = parse_type(p);
        Token field_name_token = consume(p, TOKEN_IDENTIFIER,
            "Expected a field name after its type.",
            "Use fields such as 'int x;' or 'string name;'.");
        if (field_name_token.length == 0) break;
        char *field_name = token_copy(p->compiler, field_name_token);
        bool duplicate = find_struct_field(structure, field_name) != NULL;
        if (duplicate) {
            diagnostic(p->compiler, field_name_token, "error", "E2071",
                       "This struct field is declared more than once.",
                       "Every field name must be unique within its struct.");
        }
        bool recursive_field = field_type != TYPE_ERROR &&
            parser_type_contains_struct(p->compiler, field_type,
                                        structure->type, 0U);
        bool unsupported_owned_field =
            ylang_type_contains_owned_storage(p->compiler, field_type) &&
            field_type != TYPE_OWNED_STRING &&
            !ylang_type_is_struct(p->compiler, field_type);
        if (field_type == TYPE_VOID || field_type == TYPE_ERROR ||
            field_type == TYPE_BORROWED_STRING || unsupported_owned_field ||
            ylang_type_contains_reference(p->compiler, field_type) ||
            recursive_field) {
            diagnostic(p->compiler, field_type_token, "error",
                       (field_type == TYPE_BORROWED_STRING ||
                        unsupported_owned_field) ? "E2118" : "E2072",
                       "This field type is not supported in a struct.",
                       field_type == TYPE_BORROWED_STRING
                           ? "Borrowed strings cannot be stored in struct fields."
                           : unsupported_owned_field
                               ? "Only owned_string fields and nested structs with generated ownership cleanup are supported in this stage."
                               : "Fields must use a valid non-void type; recursive by-value struct fields are not supported.");
        } else if (!duplicate) {
            StructField *field = arena_alloc(&p->compiler->arena, sizeof(*field));
            field->token = field_name_token;
            field->name = field_name;
            field->type = field_type;
            field->index = structure->field_count;
            size_t field_c_name_size = strlen(field_name) + 48;
            field->c_name = arena_alloc(&p->compiler->arena, field_c_name_size);
            (void)snprintf(field->c_name, field_c_name_size, "yl_field_%zu_%s",
                           field->index, field_name);
            append_ptr(p->compiler, (void ***)&structure->fields,
                       &structure->field_count, field);
        }
        consume(p, TOKEN_SEMICOLON, "Expected ';' after the struct field.",
                "Terminate each struct field declaration with ';'.");
    }
    if (structure->field_count == 0) {
        diagnostic(p->compiler, name_token, "error", "E2073",
                   "A struct must declare at least one supported field.",
                   "Add a field such as 'int value;'.");
    }
    consume(p, TOKEN_RIGHT_BRACE, "Expected '}' after struct fields.",
            "Close the struct declaration with '}'.");
    /* A self-pointer is parsed before the struct's remaining fields exist.
       Revalidate pointer targets now that the full field list is available. */
    for (size_t i = 0; i < structure->field_count; i++) {
        StructField *field = structure->fields[i];
        parser_validate_raw_pointer_targets(p->compiler, field->type,
                                            field->token, 0U);
    }
    (void)match(p, TOKEN_SEMICOLON);
    return structure;
}

static char *decode_import_path(Parser *p, Token token)
{
    if (token.length < 2 || token.start[0] != '"' ||
        token.start[token.length - 1] != '"') {
        diagnostic(p->compiler, token, "error", "E1020",
                   "An import path must be a double-quoted string literal.",
                   "Use syntax such as: from \"./module.yl\" import function_name;");
        return arena_strndup(&p->compiler->arena, "", 0);
    }

    StringBuilder decoded;
    sb_init(&decoded);
    size_t end = token.length - 1;
    for (size_t i = 1; i < end; i++) {
        char ch = token.start[i];
        if (ch != '\\') {
            sb_append_n(&decoded, &ch, 1);
            continue;
        }
        if (i + 1 >= end) {
            diagnostic(p->compiler, token, "error", "E1020",
                       "The import path ends with an incomplete escape.",
                       "Use a plain path, or escape a backslash as \\\\.");
            sb_destroy(&decoded);
            return arena_strndup(&p->compiler->arena, "", 0);
        }
        char escaped = token.start[i + 1U];
        unsigned char decoded_byte = 0;
        size_t consumed = 0;
        if ((escaped != '\\' && escaped != '"' && escaped != '/') ||
            !decode_escape_sequence(token.start + i + 1U, end - i - 1U,
                                    &decoded_byte, &consumed)) {
            diagnostic(p->compiler, token, "error", "E1020",
                       "Unsupported escape in import path.",
                       "Use ordinary path characters or escape a backslash.");
            sb_destroy(&decoded);
            return arena_strndup(&p->compiler->arena, "", 0);
        }
        char path_character = (char)decoded_byte;
        sb_append_n(&decoded, &path_character, 1);
        i += consumed;
    }
    char *path = arena_strndup(&p->compiler->arena,
                               decoded.data ? decoded.data : "",
                               decoded.length);
    sb_destroy(&decoded);
    if (path[0] == '\0') {
        diagnostic(p->compiler, token, "error", "E1020",
                   "An import path cannot be empty.",
                   "Provide a relative or absolute .yl file path.");
    }
    return path;
}

static ImportDecl *parse_module_import(Parser *p, Token import_token)
{
    ImportDecl *import = arena_alloc(&p->compiler->arena, sizeof(*import));
    import->is_module_import = true;
    Token path_token = p->current;
    if (p->current.type == TOKEN_STRING) {
        advance_parser(p);
        path_token = p->previous;
        import->path = decode_import_path(p, path_token);
    } else if (p->current.type == TOKEN_IDENTIFIER) {
        StringBuilder path;
        sb_init(&path);
        bool expect_segment = true;
        while (p->current.type == TOKEN_IDENTIFIER) {
            Token segment = p->current;
            advance_parser(p);
            sb_append_n(&path, segment.start, segment.length);
            expect_segment = false;
            if (p->current.type != TOKEN_DOT) break;
            sb_append(&path, ".");
            advance_parser(p);
            if (p->current.type != TOKEN_IDENTIFIER) {
                diagnostic(p->compiler, p->current, "error", "E1020",
                           "Expected a module name after '.'.",
                           "Use a module path such as import std.math;.");
                expect_segment = true;
                break;
            }
            expect_segment = true;
        }
        import->path = expect_segment ?
            arena_strndup(&p->compiler->arena, "", 0) :
            arena_strndup(&p->compiler->arena, path.data ? path.data : "", path.length);
        sb_destroy(&path);
        if (import->path[0] == '\0')
            diagnostic(p->compiler, path_token, "error", "E1020",
                       "A module path cannot be empty.", "Provide a module name such as std.math.");
    } else {
        path_token = consume(p, TOKEN_STRING,
            "Expected a module path after 'import'.",
            "Use import std.math; or import \"./math.yl\" as math;.");
        import->path = decode_import_path(p, path_token);
    }
    import->token = path_token.length ? path_token : import_token;
    if (p->current.type == TOKEN_IDENTIFIER && token_is(&p->current, "as")) {
        advance_parser(p);
        Token alias = consume(p, TOKEN_IDENTIFIER,
            "Expected a local module name after 'as'.",
            "Use an alias such as import std.math as maths;.");
        if (alias.length != 0U) import->module_alias = token_copy(p->compiler, alias);
    } else {
        const char *base = import->path;
        size_t path_length = strlen(import->path);
        /* Strip a source-file extension before splitting dotted module paths;
           otherwise "./helpers.yl" would incorrectly infer the alias "yl". */
        if (path_length >= 3U &&
            strcmp(import->path + path_length - 3U, ".yl") == 0) {
            path_length -= 3U;
        }
        for (size_t i = 0; i < path_length; i++) {
            if (import->path[i] == '.' || import->path[i] == '/' ||
                import->path[i] == '\\') {
                base = import->path + i + 1U;
            }
        }
        size_t length = (size_t)((import->path + path_length) - base);
        if (length == 0U)
            diagnostic(p->compiler, import->token, "error", "E1020",
                       "Could not infer a local name for this module.",
                       "Add an explicit alias with 'as name'.");
        else
            import->module_alias = arena_strndup(&p->compiler->arena, base, length);
    }
    (void)consume(p, TOKEN_SEMICOLON,
                  "Expected ';' after the module import.",
                  "End the import declaration with ';'.");
    return import;
}

static ImportDecl *parse_import(Parser *p, Token from_token)
{
    ImportDecl *import = arena_alloc(&p->compiler->arena, sizeof(*import));
    Token path_token = p->current;
    if (p->current.type == TOKEN_STRING) {
        advance_parser(p);
        path_token = p->previous;
        import->path = decode_import_path(p, path_token);
    } else if (p->current.type == TOKEN_IDENTIFIER) {
        StringBuilder path;
        sb_init(&path);
        bool expect_segment = true;
        while (p->current.type == TOKEN_IDENTIFIER) {
            Token segment = p->current;
            advance_parser(p);
            sb_append_n(&path, segment.start, segment.length);
            expect_segment = false;
            if (p->current.type != TOKEN_DOT) break;
            sb_append_n(&path, ".", 1);
            advance_parser(p);
            if (p->current.type != TOKEN_IDENTIFIER) {
                diagnostic(p->compiler, p->current, "error", "E1020",
                           "Expected a path segment after '.'.",
                           "Use a dotted filename such as from main.yl import helper;");
                expect_segment = true;
                break;
            }
            expect_segment = true;
        }
        if (expect_segment || path.length == 0U) {
            import->path = arena_strndup(&p->compiler->arena, "", 0);
        } else {
            import->path = arena_strndup(&p->compiler->arena,
                                         path.data ? path.data : "",
                                         path.length);
        }
        sb_destroy(&path);
    } else {
        path_token = consume(p, TOKEN_STRING,
            "Expected a module path after 'from'.",
            "Use a quoted relative path or a dotted filename such as from main.yl import helper;");
        import->path = decode_import_path(p, path_token);
    }
    import->token = path_token.length ? path_token : from_token;

    if (p->current.type != TOKEN_IDENTIFIER ||
        !token_is(&p->current, "import")) {
        diagnostic(p->compiler, p->current, "error", "E1020",
                   "Expected 'import' after the module path.",
                   "Use: from \"./module.yl\" import function_name;");
        synchronize(p);
        return import;
    }
    advance_parser(p);

    if (p->current.type != TOKEN_IDENTIFIER) {
        diagnostic(p->compiler, p->current, "error", "E1020",
                   "Expected at least one imported name.",
                   "List one or more function or global names after 'import'.");
        synchronize(p);
        return import;
    }

    do {
        Token name_token = consume(p, TOKEN_IDENTIFIER,
            "Expected an imported function or global name.",
            "Import a declared name, for example 'import system_data;'");
        if (name_token.length == 0) break;
        ImportName *name = arena_alloc(&p->compiler->arena, sizeof(*name));
        name->token = name_token;
        name->source_name = token_copy(p->compiler, name_token);
        name->name = name->source_name;
        append_ptr(p->compiler, (void ***)&import->names,
                   &import->name_count, name);
        /* Accept the function-like spelling for compatibility: import helper()
           names a symbol; it does not call it. */
        if (match(p, TOKEN_LEFT_PAREN)) {
            (void)consume(p, TOKEN_RIGHT_PAREN,
                          "Imported names cannot have arguments.",
                          "Use empty parentheses only, for example import system_data().");
        }
        /* The contextual word as does not become a reserved lexer keyword. */
        if (p->current.type == TOKEN_IDENTIFIER &&
            token_is(&p->current, "as")) {
            advance_parser(p);
            Token alias_token = consume(p, TOKEN_IDENTIFIER,
                "Expected a local name after 'as'.",
                "Use an alias such as 'import trim as trim_text'.");
            if (alias_token.length != 0U)
                name->name = token_copy(p->compiler, alias_token);
        }
        if (p->current.type != TOKEN_COMMA) break;
        advance_parser(p);
        if (p->current.type != TOKEN_IDENTIFIER) {
            diagnostic(p->compiler, p->current, "error", "E1020",
                       "Expected a name after ','.",
                       "Remove the trailing comma or add another imported name.");
            break;
        }
    } while (true);

    (void)consume(p, TOKEN_SEMICOLON,
                  "Expected ';' after the import declaration.",
                  "End the import declaration with ';'.");
    return import;
}

Program *parse_program(Compiler *c)
{
    Parser p;
    parser_init(&p, c, c->source, 1, 1);
    Program *program = arena_alloc(&c->arena, sizeof(*program));
    while (p.current.type != TOKEN_EOF) {
        Token before = p.current;
        if (p.current.type == TOKEN_ERROR) {
            advance_parser(&p);
            continue;
        } else if (p.current.type == TOKEN_IDENTIFIER &&
                   token_is(&p.current, "enum")) {
            Token enum_token = p.current;
            advance_parser(&p);
            (void)parse_enum(&p, enum_token);
        } else if (p.current.type == TOKEN_IDENTIFIER &&
                   token_is(&p.current, "struct")) {
            Token struct_token = p.current;
            advance_parser(&p);
            (void)parse_struct(&p, struct_token);
        } else if (p.current.type == TOKEN_IDENTIFIER &&
                   token_is(&p.current, "extern")) {
            advance_parser(&p);
            Function *function = parse_extern_function(&p);
            if (function) append_ptr(c, (void ***)&program->functions,
                                    &program->function_count, function);
        } else if (p.current.type == TOKEN_IDENTIFIER &&
                   token_is(&p.current, "import")) {
            Token import_token = p.current;
            advance_parser(&p);
            ImportDecl *import = parse_module_import(&p, import_token);
            append_ptr(c, (void ***)&program->imports,
                       &program->import_count, import);
        } else if (p.current.type == TOKEN_IDENTIFIER &&
                   token_is(&p.current, "from")) {
            Token from_token = p.current;
            advance_parser(&p);
            ImportDecl *import = parse_import(&p, from_token);
            append_ptr(c, (void ***)&program->imports,
                       &program->import_count, import);
        } else if (match(&p, TOKEN_LET) || match(&p, TOKEN_MUT) || match(&p, TOKEN_CONST)) {
            Stmt *global_stmt = parse_variable(&p, true);
            append_ptr(c, (void ***)&program->globals, &program->global_count,
                       global_stmt->as.variable);
        } else if (match(&p, TOKEN_FN) || match(&p, TOKEN_FUNCTION)) {
            Function *function = parse_function(&p);
            append_ptr(c, (void ***)&program->functions,
                       &program->function_count, function);
        } else {
            diagnostic(c, p.current, "error", "E1005",
                       "Only imports, global declarations, and function definitions are allowed at file scope.",
                       "Move executable statements into function main().");
            synchronize(&p);
        }
        if (p.current.start == before.start && p.current.type == before.type &&
            p.current.type != TOKEN_EOF) advance_parser(&p);
    }
    c->program = program;
    return program;
}

