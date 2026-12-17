#include "internal.h"

#include <stdlib.h>
#include <string.h>

static bool hex_digit_value(unsigned char ch, unsigned *value)
{
    if (ch >= '0' && ch <= '9') {
        *value = (unsigned)(ch - '0');
        return true;
    }
    if (ch >= 'a' && ch <= 'f') {
        *value = (unsigned)(ch - 'a') + 10U;
        return true;
    }
    if (ch >= 'A' && ch <= 'F') {
        *value = (unsigned)(ch - 'A') + 10U;
        return true;
    }
    return false;
}

/*
 * Decode the characters immediately after a backslash.
 * `consumed` is the number of source characters after the backslash.
 * On an unknown or incomplete escape, return false and leave outputs alone.
 */
bool decode_escape_sequence(const char *text, size_t available,
                            unsigned char *value, size_t *consumed)
{
    if (!text || available == 0U || !value || !consumed) return false;

    unsigned char ch = (unsigned char)text[0];
    switch (ch) {
        case 'a': *value = 7U; *consumed = 1U; return true;
        case 'b': *value = 8U; *consumed = 1U; return true;
        case 'f': *value = 12U; *consumed = 1U; return true;
        case 'v': *value = 11U; *consumed = 1U; return true;
        case 'e': *value = 0x1BU; *consumed = 1U; return true;
        case 'n': *value = (unsigned char)'\n'; *consumed = 1U; return true;
        case 'r': *value = (unsigned char)'\r'; *consumed = 1U; return true;
        case 't': *value = (unsigned char)'\t'; *consumed = 1U; return true;
        case '\\': *value = (unsigned char)'\\'; *consumed = 1U; return true;
        case '\'': *value = (unsigned char)'\''; *consumed = 1U; return true;
        case '"': *value = (unsigned char)'"'; *consumed = 1U; return true;
        case '{': *value = (unsigned char)'{'; *consumed = 1U; return true;
        case '}': *value = (unsigned char)'}'; *consumed = 1U; return true;
        case '/': *value = (unsigned char)'/'; *consumed = 1U; return true;
        case 'x': {
            if (available < 3U) return false;
            unsigned high = 0;
            unsigned low = 0;
            if (!hex_digit_value((unsigned char)text[1], &high) ||
                !hex_digit_value((unsigned char)text[2], &low)) {
                return false;
            }
            *value = (unsigned char)((high << 4U) | low);
            *consumed = 3U;
            return true;
        }
        default:
            if (ch >= '0' && ch <= '7') {
                unsigned octal = (unsigned)(ch - '0');
                size_t digits = 1U;
                while (digits < 3U && digits < available &&
                       text[digits] >= '0' && text[digits] <= '7') {
                    octal = (octal << 3U) | (unsigned)(text[digits] - '0');
                    digits++;
                }
                *value = (unsigned char)(octal & 0xFFU);
                *consumed = digits;
                return true;
            }
            return false;
    }
}

static bool decode_unicode_escape(const char *text, size_t available,
                                  uint32_t *scalar, size_t *consumed)
{
    if (!text || !scalar || !consumed || available == 0U) return false;

    const size_t digits = text[0] == 'u' ? 4U : text[0] == 'U' ? 8U : 0U;
    if (digits == 0U || available < digits + 1U) return false;

    uint32_t value = 0U;
    for (size_t i = 0U; i < digits; i++) {
        unsigned digit = 0U;
        if (!hex_digit_value((unsigned char)text[i + 1U], &digit)) return false;
        value = (value << 4U) | (uint32_t)digit;
    }
    if (value > UINT32_C(0x10FFFF) ||
        (value >= UINT32_C(0xD800) && value <= UINT32_C(0xDFFF))) {
        return false;
    }

    *scalar = value;
    *consumed = digits + 1U;
    return true;
}

static size_t encode_utf8(uint32_t scalar, unsigned char output[4])
{
    if (scalar <= UINT32_C(0x7F)) {
        output[0] = (unsigned char)scalar;
        return 1U;
    }
    if (scalar <= UINT32_C(0x7FF)) {
        output[0] = (unsigned char)(0xC0U | (scalar >> 6U));
        output[1] = (unsigned char)(0x80U | (scalar & 0x3FU));
        return 2U;
    }
    if (scalar <= UINT32_C(0xFFFF)) {
        output[0] = (unsigned char)(0xE0U | (scalar >> 12U));
        output[1] = (unsigned char)(0x80U | ((scalar >> 6U) & 0x3FU));
        output[2] = (unsigned char)(0x80U | (scalar & 0x3FU));
        return 3U;
    }
    output[0] = (unsigned char)(0xF0U | (scalar >> 18U));
    output[1] = (unsigned char)(0x80U | ((scalar >> 12U) & 0x3FU));
    output[2] = (unsigned char)(0x80U | ((scalar >> 6U) & 0x3FU));
    output[3] = (unsigned char)(0x80U | (scalar & 0x3FU));
    return 4U;
}

bool decode_unicode_escape_sequence(const char *text, size_t available,
                                    unsigned char output[4], size_t *output_length,
                                    size_t *consumed)
{
    if (!output || !output_length) return false;
    uint32_t scalar = 0U;
    if (!decode_unicode_escape(text, available, &scalar, consumed)) return false;
    *output_length = encode_utf8(scalar, output);
    return true;
}

/*
 * Decode a quoted YLang string or character token into bytes.
 * Recognized escapes share one implementation for the C code-generation path.
 * Unknown escapes preserve the language's existing compatibility behavior:
 * backslash and preserve the escaped character (for example, \\q becomes q).
 */
bool decode_quoted_literal(Token token, unsigned char **bytes, size_t *length)
{
    if (!bytes || !length) return false;
    *bytes = NULL;
    *length = 0U;

    if (token.length < 2U || !token.start) return false;
    const char quote = token.start[0];
    if ((quote != '"' && quote != '\'') ||
        token.start[token.length - 1U] != quote) {
        return false;
    }

    unsigned char *result = malloc(token.length);
    if (!result) return false;

    const size_t end = token.length - 1U;
    size_t out = 0U;
    for (size_t i = 1U; i < end; i++) {
        unsigned char ch = (unsigned char)token.start[i];
        if (ch == (unsigned char)'\\' && i + 1U < end) {
            const char *escape = token.start + i + 1U;
            const size_t available = end - i - 1U;
            if (escape[0] == 'u' || escape[0] == 'U') {
                uint32_t scalar = 0U;
                size_t consumed = 0U;
                if (!decode_unicode_escape(escape, available, &scalar, &consumed)) {
                    free(result);
                    return false;
                }
                unsigned char encoded[4];
                const size_t encoded_length = encode_utf8(scalar, encoded);
                memcpy(result + out, encoded, encoded_length);
                out += encoded_length;
                i += consumed;
                continue;
            }

            unsigned char decoded = 0U;
            size_t consumed = 0U;
            if (decode_escape_sequence(escape, available, &decoded, &consumed)) {
                ch = decoded;
                i += consumed;
            } else {
                ch = (unsigned char)token.start[++i];
            }
        }
        result[out++] = ch;
    }

    *bytes = result;
    *length = out;
    return true;
}
