#include "internal.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fail(const char *message)
{
    fprintf(stderr, "frontend unit test failed: %s\n", message);
    return 1;
}

static int test_lexer(void)
{
    const char *source = "let mut count: int = 12 + 3;\nfn int // ignored comment\ncount++ += count -> count == 3\n";
    const TokenType expected[] = {
        TOKEN_LET, TOKEN_MUT, TOKEN_IDENTIFIER, TOKEN_COLON, TOKEN_IDENTIFIER, TOKEN_EQUAL, TOKEN_NUMBER,
        TOKEN_PLUS, TOKEN_NUMBER, TOKEN_SEMICOLON, TOKEN_NEWLINE,
        TOKEN_FN, TOKEN_IDENTIFIER, TOKEN_NEWLINE, TOKEN_IDENTIFIER, TOKEN_PLUS_PLUS, TOKEN_PLUS_EQUAL,
        TOKEN_IDENTIFIER, TOKEN_ARROW, TOKEN_IDENTIFIER, TOKEN_EQUAL_EQUAL,
        TOKEN_NUMBER, TOKEN_NEWLINE, TOKEN_EOF
    };
    Lexer lexer = lexer_init(source);
    for (size_t i = 0; i < sizeof(expected) / sizeof(expected[0]); i++) {
        Token token = lexer_next(&lexer);
        if (token.type != expected[i]) {
            fprintf(stderr, "lexer token %zu: expected %s, got %s at %zu:%zu\n",
                    i, token_type_name(expected[i]), token_type_name(token.type),
                    token.line, token.column);
            return 1;
        }
    }

    Lexer v24_tokens = lexer_init("async unsafe move & &mut ? | :: switch case default");
    const TokenType v24_expected[] = {
        TOKEN_ASYNC, TOKEN_UNSAFE, TOKEN_MOVE, TOKEN_AMPERSAND,
        TOKEN_AMPERSAND, TOKEN_MUT, TOKEN_QUESTION, TOKEN_PIPE,
        TOKEN_DOUBLE_COLON, TOKEN_SWITCH, TOKEN_CASE, TOKEN_DEFAULT, TOKEN_EOF
    };
    for (size_t i = 0; i < sizeof(v24_expected) / sizeof(v24_expected[0]); i++) {
        Token token = lexer_next(&v24_tokens);
        if (token.type != v24_expected[i]) {
            fprintf(stderr, "2.4 lexer token %zu: expected %s, got %s\\n",
                    i, token_type_name(v24_expected[i]), token_type_name(token.type));
            return 1;
        }
    }

    Lexer logical_operators = lexer_init("true && false || !false");
    const TokenType logical_expected[] = {
        TOKEN_TRUE, TOKEN_AND, TOKEN_FALSE, TOKEN_OR, TOKEN_BANG, TOKEN_FALSE, TOKEN_EOF
    };
    for (size_t i = 0; i < sizeof(logical_expected) / sizeof(logical_expected[0]); i++) {
        Token token = lexer_next(&logical_operators);
        if (token.type != logical_expected[i]) {
            return fail("symbolic logical operators must tokenize as &&, ||, and !");
        }
    }

    Lexer octal_character = lexer_init("'\\101'");
    Token octal_token = lexer_next(&octal_character);
    if (octal_token.type != TOKEN_CHAR || octal_token.length != 6U) {
        return fail("lexer must consume up to three octal digits in a character escape");
    }

    Lexer hex_character = lexer_init("'\\x42'");
    Token character = lexer_next(&hex_character);
    if (character.type != TOKEN_CHAR || character.length != 6U) {
        return fail("lexer must consume two hexadecimal digits in a character escape");
    }

    Lexer null_literal = lexer_init("null");
    Token null_token = lexer_next(&null_literal);
    if (null_token.type != TOKEN_NULL || strcmp(token_type_name(null_token.type), "NULL") != 0) {
        return fail("null must tokenize as a dedicated keyword");
    }

    Lexer bad_comment = lexer_init("/* never closed");
    Token error = lexer_next(&bad_comment);
    if (error.type != TOKEN_ERROR || !error.message ||
        strstr(error.message, "Unterminated block comment") == NULL) {
        return fail("unterminated block comment must return a lexer error token");
    }
    return 0;
}

static int test_arena(void)
{
    Arena arena = {0};
    int *items = NULL;
    for (int i = 0; i < 128; i++) {
        int item = i * 3;
        items = arena_vector_append(&arena, items, (size_t)i,
                                    sizeof(*items), &item);
    }
    for (int i = 0; i < 128; i++) {
        if (items[i] != i * 3) {
            arena_destroy(&arena);
            return fail("arena vector growth must preserve existing items");
        }
    }

    char *copy = arena_strndup(&arena, "YLang compiler", 5);
    if (strcmp(copy, "YLang") != 0) {
        arena_destroy(&arena);
        return fail("arena_strndup must copy exactly the requested bytes");
    }

    unsigned char *zeroed = arena_alloc(&arena, 4);
    for (size_t i = 0; i < 4; i++) {
        if (zeroed[i] != 0) {
            arena_destroy(&arena);
            return fail("arena allocations must be zero-initialized");
        }
    }

    void *aligned = arena_alloc(&arena, sizeof(max_align_t));
    if ((uintptr_t)aligned % _Alignof(max_align_t) != 0) {
        arena_destroy(&arena);
        return fail("arena allocations must meet max_align_t alignment");
    }

    arena_destroy(&arena);
    return 0;
}

static int test_string_builder(void)
{
    StringBuilder sb;
    sb_init(&sb);
    sb_append(&sb, "YLang");
    sb_append_n(&sb, " compiler", strlen(" compiler"));
    sb_appendf(&sb, " %d", 2);

    const char *expected = "YLang compiler 2";
    const int failed = !sb.data || sb.length != strlen(expected) ||
                       strcmp(sb.data, expected) != 0;
    sb_destroy(&sb);
    if (failed) return fail("string builder append operations must preserve contents and length");
    if (sb.data != NULL || sb.length != 0 || sb.capacity != 0) {
        return fail("string builder destroy must reset its state");
    }
    return 0;
}

static int test_diagnostic_accounting(void)
{
    Compiler compiler = {0};
    compiler.quiet_diagnostics = true;
    Token token = {
        .type = TOKEN_EOF,
        .start = "",
        .length = 0,
        .line = 1,
        .column = 1,
        .message = NULL
    };

    diagnostic(&compiler, token, "error", "E9000", "test error", NULL);
    if (!compiler.had_error || compiler.error_count != 1 ||
        compiler.warning_count != 0) {
        return fail("error diagnostics must update compiler error accounting");
    }

    diagnostic(&compiler, token, "warning", "W9000", "test warning", NULL);
    if (compiler.error_count != 1 || compiler.warning_count != 1) {
        return fail("warning diagnostics must update warning accounting separately");
    }
    return 0;
}

static int test_escape_decoding(void)
{
    unsigned char value = 0;
    size_t consumed = 0;
    if (!decode_escape_sequence("x4142", 5U, &value, &consumed) ||
        value != 0x41U || consumed != 3U) {
        return fail("hex escapes must consume exactly two digits");
    }
    if (decode_escape_sequence("q", 1U, &value, &consumed)) {
        return fail("unknown escape sequences must be reported to the caller");
    }
    const struct { const char *text; size_t length; unsigned char expected; size_t consumed; } escapes[] = {
        { "a", 1U, 7U, 1U }, { "b", 1U, 8U, 1U },
        { "f", 1U, 12U, 1U }, { "v", 1U, 11U, 1U },
        { "e", 1U, 27U, 1U }, { "101", 3U, 65U, 3U },
        { "377", 3U, 255U, 3U }
    };
    for (size_t i = 0U; i < sizeof(escapes) / sizeof(escapes[0]); i++) {
        if (!decode_escape_sequence(escapes[i].text, escapes[i].length, &value, &consumed) ||
            value != escapes[i].expected || consumed != escapes[i].consumed) {
            return fail("standard control and octal escapes must decode correctly");
        }
    }

    const char *literal = "\"A\\x4142\\q\\0Z\"";
    Token string_token = {
        .type = TOKEN_STRING,
        .start = literal,
        .length = strlen(literal),
        .line = 1,
        .column = 1,
        .message = NULL
    };
    unsigned char *bytes = NULL;
    size_t length = 0;
    const unsigned char expected[] = { 'A', 'A', '4', '2', 'q', 0, 'Z' };
    if (!decode_quoted_literal(string_token, &bytes, &length)) {
        return fail("quoted strings must decode successfully");
    }
    const int bad_string = length != sizeof(expected) ||
                           memcmp(bytes, expected, sizeof(expected)) != 0;
    free(bytes);
    if (bad_string) {
        return fail("quoted string decoding must preserve exact bytes and embedded NULs");
    }

    const char *unicode_literal = "\"\\u0041 \\U0001F600\"";
    Token unicode_token = {
        .type = TOKEN_STRING,
        .start = unicode_literal,
        .length = strlen(unicode_literal),
        .line = 1,
        .column = 1,
        .message = NULL
    };
    bytes = NULL;
    length = 0U;
    const unsigned char unicode_expected[] = {
        'A', ' ', 0xF0U, 0x9FU, 0x98U, 0x80U
    };
    if (!decode_quoted_literal(unicode_token, &bytes, &length)) {
        return fail("Unicode string escapes must decode successfully");
    }
    const int bad_unicode = length != sizeof(unicode_expected) ||
                            memcmp(bytes, unicode_expected, sizeof(unicode_expected)) != 0;
    free(bytes);
    if (bad_unicode) {
        return fail("Unicode escapes must encode scalar values as UTF-8");
    }

    const char *invalid_unicode[] = {
        "\"\\uD800\"",
        "\"\\U00110000\"",
        "\"\\u12G4\"",
        "\"\\U0001F60\""
    };
    for (size_t i = 0U; i < sizeof(invalid_unicode) / sizeof(invalid_unicode[0]); i++) {
        Token invalid_token = {
            .type = TOKEN_STRING,
            .start = invalid_unicode[i],
            .length = strlen(invalid_unicode[i]),
            .line = 1,
            .column = 1,
            .message = NULL
        };
        bytes = NULL;
        length = 0U;
        if (decode_quoted_literal(invalid_token, &bytes, &length)) {
            free(bytes);
            return fail("invalid Unicode escapes must be rejected");
        }
    }

    const char *character = "'\\n'";
    Token char_token = {
        .type = TOKEN_CHAR,
        .start = character,
        .length = strlen(character),
        .line = 1,
        .column = 1,
        .message = NULL
    };
    bytes = NULL;
    length = 0;
    if (!decode_quoted_literal(char_token, &bytes, &length)) {
        return fail("quoted character escapes must decode successfully");
    }
    const int bad_char = length != 1U || bytes[0] != (unsigned char)'\n';
    free(bytes);
    if (bad_char) {
        return fail("character escape decoding must match string escape decoding");
    }
    return 0;
}

static int test_parser(void)
{
    const char *source =
        "let int base = 2;\n"
        "const LIMIT: int = 10;\n"
        "let fixed: int[3] = [1, 2, 3];\n"
        "enum Direction { North, East }\n"
        "struct Point { int x; int y; }\n"
        "fn int add(left: int, right: int) { return left + right; }\n"
        "fn int main() {\n"
        "    let answer: int = add(base, LIMIT);\n"
        "    mut counter: int = 0;\n"
        "    counter = counter + 1;\n"
        "    return answer;\n"
        "}\n";
    Compiler compiler = {0};
    compiler.filename = "frontend-unit.yl";
    compiler.source = (char *)source;
    compiler.source_length = strlen(source);

    Program *program = parse_program(&compiler);
    const int failed = compiler.had_error || !program ||
                       program->global_count != 3 ||
                       program->function_count != 2 ||
                       !program->globals[0]->is_const ||
                       program->globals[0]->is_compile_time_const ||
                       !program->globals[1]->is_const ||
                       !program->globals[1]->is_compile_time_const ||
                       program->functions[0]->param_count != 2 ||
                       compiler.enum_count != 1 ||
                       compiler.struct_count != 1;
    arena_destroy(&compiler.arena);
    if (failed) return fail("legacy declarations and YLang 2.4 globals, functions, parameters, and locals should parse");
    return 0;
}

int main(void)
{
    if (test_lexer() != 0) return EXIT_FAILURE;
    if (test_arena() != 0) return EXIT_FAILURE;
    if (test_string_builder() != 0) return EXIT_FAILURE;
    if (test_diagnostic_accounting() != 0) return EXIT_FAILURE;
    if (test_escape_decoding() != 0) return EXIT_FAILURE;
    if (test_parser() != 0) return EXIT_FAILURE;
    puts("Frontend unit tests passed.");
    return EXIT_SUCCESS;
}
