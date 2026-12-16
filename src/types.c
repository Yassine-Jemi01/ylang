#include "internal.h"

#include <stdio.h>
#include <string.h>

static StructDecl *find_struct_for_type(Compiler *compiler, YType type)
{
    if (!compiler) return NULL;
    for (size_t i = 0; i < compiler->struct_count; i++) {
        if (compiler->structs[i]->type == type) return compiler->structs[i];
    }
    return NULL;
}

static EnumDecl *find_enum_for_type(Compiler *compiler, YType type)
{
    if (!compiler) return NULL;
    for (size_t i = 0; i < compiler->enum_count; i++) {
        if (compiler->enums[i]->type == type) return compiler->enums[i];
    }
    return NULL;
}

void ylang_compiler_init_types(Compiler *compiler)
{
    if (!compiler) return;
    if (!compiler->composites) compiler->composite_count = 0U;
}

int ylang_type_register_composite(Compiler *compiler, CompositeType *composite)
{
    if (!compiler || !composite) return -1;
    composite->type = (YType)(TYPE_COMPOSITE_BASE + compiler->composite_count);
    char name_buffer[48];
    (void)snprintf(name_buffer, sizeof(name_buffer), "yl_type_%u",
                   (unsigned)composite->type);
    composite->c_name = arena_strndup(&compiler->arena, name_buffer,
                                      strlen(name_buffer));
    compiler->composites = arena_vector_append(
        &compiler->arena, compiler->composites, compiler->composite_count,
        sizeof(*compiler->composites), &composite);
    compiler->composite_count++;
    return (int)composite->type;
}

CompositeType *ylang_type_composite(Compiler *compiler, YType type)
{
    if (!compiler || type < TYPE_COMPOSITE_BASE) return NULL;
    size_t index = (size_t)(type - TYPE_COMPOSITE_BASE);
    if (index >= compiler->composite_count) return NULL;
    return compiler->composites[index];
}

bool ylang_type_is_composite(Compiler *compiler, YType type)
{
    return ylang_type_composite(compiler, type) != NULL;
}

bool ylang_type_is_struct(Compiler *compiler, YType type)
{
    return find_struct_for_type(compiler, type) != NULL;
}

StructDecl *ylang_type_struct(Compiler *compiler, YType type)
{
    return find_struct_for_type(compiler, type);
}

bool ylang_type_is_option(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_OPTION;
}

bool ylang_type_is_result(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_RESULT;
}

bool ylang_type_is_dynamic_array(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_DYNAMIC_ARRAY;
}

bool ylang_type_is_slice(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_SLICE;
}

bool ylang_type_is_reference(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_REFERENCE;
}

bool ylang_type_is_tuple(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    return composite && composite->kind == COMPOSITE_TUPLE;
}

bool ylang_type_contains_owned_storage(Compiler *c, YType type)
{
    CompositeType *composite = ylang_type_composite(c, type);
    if (!composite) return type == TYPE_OWNED_STRING;
    switch (composite->kind) {
        case COMPOSITE_TUPLE:
            for (size_t i = 0; i < composite->element_count; i++) {
                if (ylang_type_contains_owned_storage(c, composite->elements[i]))
                    return true;
            }
            return false;
        case COMPOSITE_DYNAMIC_ARRAY:
            return true;
        case COMPOSITE_OPTION:
        case COMPOSITE_RESULT:
            if (ylang_type_contains_owned_storage(c, composite->element)) return true;
            if (composite->kind == COMPOSITE_RESULT &&
                ylang_type_contains_owned_storage(c, composite->second)) return true;
            return false;
        case COMPOSITE_SLICE:
        case COMPOSITE_REFERENCE:
            return false;
    }
    return false;
}

static void append_type_name(Compiler *compiler, YType type, StringBuilder *sb,
                             unsigned depth)
{
    if (depth > 64U) {
        sb_append(sb, "<recursive>");
        return;
    }
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (composite) {
        if (composite->display_name) {
            sb_append(sb, composite->display_name);
            return;
        }
        switch (composite->kind) {
            case COMPOSITE_TUPLE:
                sb_append(sb, "(");
                for (size_t i = 0; i < composite->element_count; i++) {
                    if (i) sb_append(sb, ", ");
                    append_type_name(compiler, composite->elements[i], sb, depth + 1U);
                }
                sb_append(sb, ")");
                break;
            case COMPOSITE_DYNAMIC_ARRAY:
                sb_append(sb, "Array<");
                append_type_name(compiler, composite->element, sb, depth + 1U);
                sb_append(sb, ">");
                break;
            case COMPOSITE_SLICE:
                sb_append(sb, composite->is_mutable ? "&mut [" : "&[");
                append_type_name(compiler, composite->element, sb, depth + 1U);
                sb_append(sb, "]");
                break;
            case COMPOSITE_REFERENCE:
                sb_append(sb, composite->is_mutable ? "&mut " : "&");
                append_type_name(compiler, composite->element, sb, depth + 1U);
                break;
            case COMPOSITE_OPTION:
                sb_append(sb, "Option<");
                append_type_name(compiler, composite->element, sb, depth + 1U);
                sb_append(sb, ">");
                break;
            case COMPOSITE_RESULT:
                sb_append(sb, "Result<");
                append_type_name(compiler, composite->element, sb, depth + 1U);
                sb_append(sb, ", ");
                append_type_name(compiler, composite->second, sb, depth + 1U);
                sb_append(sb, ">");
                break;
        }
        return;
    }
    StructDecl *structure = find_struct_for_type(compiler, type);
    if (structure) {
        sb_append(sb, structure->name);
        return;
    }
    EnumDecl *enumeration = find_enum_for_type(compiler, type);
    if (enumeration) {
        sb_append(sb, enumeration->name);
        return;
    }
    sb_append(sb, type_name(type));
}

const char *ylang_type_name(Compiler *compiler, YType type)
{
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (!composite) {
        StructDecl *structure = find_struct_for_type(compiler, type);
        if (structure) return structure->name;
        EnumDecl *enumeration = find_enum_for_type(compiler, type);
        if (enumeration) return enumeration->name;
        return type_name(type);
    }
    if (!composite->display_name) {
        StringBuilder sb;
        sb_init(&sb);
        append_type_name(compiler, type, &sb, 0U);
        composite->display_name = arena_strndup(&compiler->arena,
            sb.data ? sb.data : "", sb.length);
        sb_destroy(&sb);
    }
    return composite->display_name;
}

YType ylang_type_make_tuple(Compiler *compiler, YType *elements, size_t count)
{
    if (!compiler || !elements || count < 2U || count > 64U) return TYPE_ERROR;
    for (size_t i = 0; i < compiler->composite_count; i++) {
        CompositeType *existing = compiler->composites[i];
        if (existing->kind != COMPOSITE_TUPLE ||
            existing->element_count != count) continue;
        if (memcmp(existing->elements, elements,
                   count * sizeof(*elements)) == 0) {
            return existing->type;
        }
    }
    CompositeType *composite = arena_alloc(&compiler->arena, sizeof(*composite));
    composite->kind = COMPOSITE_TUPLE;
    composite->element_count = count;
    composite->elements = arena_alloc(&compiler->arena,
                                      count * sizeof(*elements));
    memcpy(composite->elements, elements, count * sizeof(*elements));
    if (ylang_type_register_composite(compiler, composite) < 0) return TYPE_ERROR;
    return composite->type;
}

YType ylang_type_make_dynamic_array(Compiler *compiler, YType element)
{
    if (!compiler || element != TYPE_INT) return TYPE_ERROR;
    for (size_t i = 0; i < compiler->composite_count; i++) {
        CompositeType *existing = compiler->composites[i];
        if (existing->kind == COMPOSITE_DYNAMIC_ARRAY &&
            existing->element == element) return existing->type;
    }
    CompositeType *composite = arena_alloc(&compiler->arena, sizeof(*composite));
    composite->kind = COMPOSITE_DYNAMIC_ARRAY;
    composite->element = element;
    if (ylang_type_register_composite(compiler, composite) < 0) return TYPE_ERROR;
    return composite->type;
}

const char *ylang_c_base_type(Compiler *compiler, YType type)
{
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (composite && composite->kind == COMPOSITE_DYNAMIC_ARRAY) return "int64_t";
    if (composite) return composite->c_name;
    StructDecl *structure = find_struct_for_type(compiler, type);
    if (structure) return structure->c_name;
    EnumDecl *enumeration = find_enum_for_type(compiler, type);
    if (enumeration) return "int64_t";
    switch (type) {
        case TYPE_INT: return "int64_t";
        case TYPE_FLOAT: return "double";
        case TYPE_BOOL: return "bool";
        case TYPE_CHAR: return "char";
        case TYPE_CHR: return "uint32_t";
        case TYPE_BYTE: return "uint8_t";
        case TYPE_I8: return "int8_t";
        case TYPE_I16: return "int16_t";
        case TYPE_I32: return "int32_t";
        case TYPE_I64: return "int64_t";
        case TYPE_U8: return "uint8_t";
        case TYPE_U16: return "uint16_t";
        case TYPE_U32: return "uint32_t";
        case TYPE_U64: return "uint64_t";
        case TYPE_RAW_PTR_INT: return "const int64_t *";
        case TYPE_MUT_RAW_PTR_INT: return "int64_t *";
        case TYPE_STRING:
        case TYPE_BORROWED_STRING:
        case TYPE_OWNED_STRING: return "const char *";
        case TYPE_HTTP_TASK:
        case TYPE_HTTP_STREAM: return "int64_t";
        case TYPE_VOID: return "void";
        case TYPE_ERROR: return "int";
        default: return "int64_t";
    }
}
