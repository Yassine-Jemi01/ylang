#ifndef YLANG_LEXER_H
#define YLANG_LEXER_H

#include <stddef.h>

typedef enum {
    TOKEN_EOF,
    TOKEN_ERROR,
    TOKEN_IDENTIFIER,
    TOKEN_NUMBER,
    TOKEN_STRING,
    TOKEN_CHAR,
    TOKEN_FSTRING,
    TOKEN_NEWLINE,

    TOKEN_LET,
    TOKEN_MUT,
    TOKEN_CONST,
    TOKEN_FN,
    TOKEN_PRINT,
    TOKEN_IF,
    TOKEN_ELSE,
    TOKEN_TRUE,
    TOKEN_FALSE,
    TOKEN_FUNCTION,
    TOKEN_LOOP,
    TOKEN_WHILE,
    TOKEN_FOR,
    TOKEN_BREAK,
    TOKEN_CONTINUE,
    TOKEN_RETURN,
    TOKEN_AND,
    TOKEN_OR,
    TOKEN_NOT,
    TOKEN_AWAIT,
    TOKEN_TRY,
    TOKEN_CATCH,
    TOKEN_CLASS,

    TOKEN_LEFT_PAREN,
    TOKEN_RIGHT_PAREN,
    TOKEN_LEFT_BRACE,
    TOKEN_RIGHT_BRACE,
    TOKEN_LEFT_BRACKET,
    TOKEN_RIGHT_BRACKET,
    TOKEN_DOT,
    TOKEN_COLON,

    TOKEN_PLUS,
    TOKEN_PLUS_EQUAL,
    TOKEN_PLUS_PLUS,
    TOKEN_MINUS,
    TOKEN_ARROW,
    TOKEN_STAR,
    TOKEN_SLASH,
    TOKEN_PERCENT,

    TOKEN_EQUAL,
    TOKEN_EQUAL_EQUAL,
    TOKEN_BANG,
    TOKEN_BANG_EQUAL,
    TOKEN_LESS,
    TOKEN_LESS_EQUAL,
    TOKEN_GREATER,
    TOKEN_GREATER_EQUAL,

    TOKEN_SEMICOLON,
    TOKEN_COMMA,

    /* YLang 2.4 language-construction tokens. Appended to preserve old values. */
    TOKEN_ASYNC,
    TOKEN_UNSAFE,
    TOKEN_MOVE,
    TOKEN_AMPERSAND,
    TOKEN_QUESTION,
    TOKEN_PIPE,
    TOKEN_DOUBLE_COLON,
    TOKEN_CARET,
    TOKEN_TILDE,
    TOKEN_SHIFT_LEFT,
    TOKEN_SHIFT_RIGHT,
    TOKEN_NULL,
    TOKEN_SWITCH,
    TOKEN_CASE,
    TOKEN_DEFAULT
} TokenType;

typedef struct {
    TokenType type;
    const char *start;
    size_t length;
    size_t line;
    size_t column;
    const char *message;
} Token;

typedef struct {
    const char *source;
    size_t start;
    size_t current;
    size_t line;
    size_t column;
    size_t token_line;
    size_t token_column;
} Lexer;

Lexer lexer_init(const char *source);
Token lexer_next(Lexer *lexer);
const char *token_type_name(TokenType type);

#endif
