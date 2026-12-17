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

static bool type_contains_owned_storage_inner(Compiler *c, YType type,
                                               unsigned depth)
{
    if (depth > 64U) return true;
    if (type == TYPE_OWNED_STRING) return true;
    CompositeType *composite = ylang_type_composite(c, type);
    if (composite) {
        switch (composite->kind) {
            case COMPOSITE_TUPLE:
                for (size_t i = 0; i < composite->element_count; i++) {
                    if (type_contains_owned_storage_inner(
                            c, composite->elements[i], depth + 1U)) return true;
                }
                return false;
            case COMPOSITE_DYNAMIC_ARRAY:
                return true;
            case COMPOSITE_OPTION:
            case COMPOSITE_RESULT:
                if (type_contains_owned_storage_inner(
                        c, composite->element, depth + 1U)) return true;
                if (composite->kind == COMPOSITE_RESULT &&
                    type_contains_owned_storage_inner(
                        c, composite->second, depth + 1U)) return true;
                return false;
            case COMPOSITE_SLICE:
            case COMPOSITE_REFERENCE:
            case COMPOSITE_RAW_POINTER:
                return false;
        }
    }
    StructDecl *structure = find_struct_for_type(c, type);
    if (structure) {
        for (size_t i = 0; i < structure->field_count; i++) {
            if (type_contains_owned_storage_inner(
                    c, structure->fields[i]->type, depth + 1U)) return true;
        }
    }
    return false;
}

bool ylang_type_contains_owned_storage(Compiler *c, YType type)
{
    return type_contains_owned_storage_inner(c, type, 0U);
}

static bool type_contains_reference_inner(Compiler *c, YType type,
                                          unsigned depth)
{
    if (depth > 64U) return true;
    CompositeType *composite = ylang_type_composite(c, type);
    if (composite) {
        if (composite->kind == COMPOSITE_REFERENCE) return true;
        switch (composite->kind) {
            case COMPOSITE_TUPLE:
                for (size_t i = 0; i < composite->element_count; i++) {
                    if (type_contains_reference_inner(
                            c, composite->elements[i], depth + 1U)) return true;
                }
                return false;
            case COMPOSITE_DYNAMIC_ARRAY:
            case COMPOSITE_SLICE:
            case COMPOSITE_OPTION:
                return type_contains_reference_inner(
                    c, composite->element, depth + 1U);
            case COMPOSITE_RESULT:
                return type_contains_reference_inner(
                           c, composite->element, depth + 1U) ||
                       type_contains_reference_inner(
                           c, composite->second, depth + 1U);
            case COMPOSITE_RAW_POINTER:
            case COMPOSITE_REFERENCE:
                return false;
        }
    }
    StructDecl *structure = find_struct_for_type(c, type);
    if (structure) {
        for (size_t i = 0; i < structure->field_count; i++) {
            if (type_contains_reference_inner(
                    c, structure->fields[i]->type, depth + 1U)) return true;
        }
    }
    return false;
}

bool ylang_type_contains_reference(Compiler *c, YType type)
{
    return type_contains_reference_inner(c, type, 0U);
}

YType ylang_type_make_raw_pointer(Compiler *compiler, YType pointee,
                                  bool is_mutable)
{
    if (!compiler || !ylang_type_is_valid_raw_pointer_target(compiler, pointee))
        return TYPE_ERROR;
    for (size_t i = 0; i < compiler->composite_count; i++) {
        CompositeType *existing = compiler->composites[i];
        if (existing->kind == COMPOSITE_RAW_POINTER &&
            existing->element == pointee &&
            existing->is_mutable == is_mutable) return existing->type;
    }
    CompositeType *composite = arena_alloc(&compiler->arena, sizeof(*composite));
    composite->kind = COMPOSITE_RAW_POINTER;
    composite->element = pointee;
    composite->is_mutable = is_mutable;
    if (ylang_type_register_composite(compiler, composite) < 0) return TYPE_ERROR;
    return composite->type;
}

bool ylang_type_is_raw_pointer(Compiler *compiler, YType type)
{
    if (type == TYPE_RAW_PTR_INT || type == TYPE_MUT_RAW_PTR_INT) return true;
    CompositeType *composite = ylang_type_composite(compiler, type);
    return composite && composite->kind == COMPOSITE_RAW_POINTER;
}

bool ylang_type_pointer_is_mutable(Compiler *compiler, YType type)
{
    if (type == TYPE_MUT_RAW_PTR_INT) return true;
    if (type == TYPE_RAW_PTR_INT) return false;
    CompositeType *composite = ylang_type_composite(compiler, type);
    return composite && composite->kind == COMPOSITE_RAW_POINTER &&
           composite->is_mutable;
}

YType ylang_type_pointer_element(Compiler *compiler, YType type)
{
    if (type == TYPE_RAW_PTR_INT || type == TYPE_MUT_RAW_PTR_INT) return TYPE_INT;
    CompositeType *composite = ylang_type_composite(compiler, type);
    return composite && composite->kind == COMPOSITE_RAW_POINTER ?
           composite->element : TYPE_ERROR;
}

bool ylang_type_pointer_compatible(Compiler *compiler, YType target, YType source)
{
    if (!ylang_type_is_raw_pointer(compiler, target) ||
        !ylang_type_is_raw_pointer(compiler, source)) return false;
    if (target == source) return true;
    return ylang_type_pointer_element(compiler, target) ==
               ylang_type_pointer_element(compiler, source) &&
           !ylang_type_pointer_is_mutable(compiler, target) &&
           ylang_type_pointer_is_mutable(compiler, source);
}

bool ylang_type_is_valid_raw_pointer_target(Compiler *compiler, YType type)
{
    if (!compiler || type == TYPE_ERROR || type == TYPE_VOID ||
        type == TYPE_NULL || type == TYPE_OWNED_STRING) return false;
    if (ylang_type_contains_owned_storage(compiler, type)) return false;
    CompositeType *composite = ylang_type_composite(compiler, type);
    if (composite) {
        return composite->kind == COMPOSITE_TUPLE ||
               composite->kind == COMPOSITE_RAW_POINTER;
    }
    if (find_struct_for_type(compiler, type)) return true;
    if (find_enum_for_type(compiler, type)) return true;
    switch (type) {
        case TYPE_INT: case TYPE_FLOAT: case TYPE_BOOL:
        case TYPE_CHAR: case TYPE_CHR: case TYPE_STRING:
        case TYPE_BORROWED_STRING: case TYPE_HTTP_TASK:
        case TYPE_HTTP_STREAM: case TYPE_BYTE:
        case TYPE_I8: case TYPE_I16: case TYPE_I32: case TYPE_I64:
        case TYPE_U8: case TYPE_U16: case TYPE_U32: case TYPE_U64:
        case TYPE_RAW_PTR_INT: case TYPE_MUT_RAW_PTR_INT:
            return true;
        default:
            return false;
    }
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
            case COMPOSITE_RAW_POINTER:
                sb_append(sb, composite->is_mutable ? "*mut " : "*");
                append_type_name(compiler, composite->element, sb, depth + 1U);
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

YType ylang_type_make_reference(Compiler *compiler, YType referent,
                                  bool is_mutable)
{
    if (!compiler || referent == TYPE_ERROR || referent == TYPE_VOID ||
        referent == TYPE_NULL) return TYPE_ERROR;
    for (size_t i = 0; i < compiler->composite_count; i++) {
        CompositeType *existing = compiler->composites[i];
        if (existing->kind == COMPOSITE_REFERENCE &&
            existing->element == referent &&
            existing->is_mutable == is_mutable) return existing->type;
    }
    CompositeType *composite = arena_alloc(&compiler->arena, sizeof(*composite));
    composite->kind = COMPOSITE_REFERENCE;
    composite->element = referent;
    composite->is_mutable = is_mutable;
    if (ylang_type_register_composite(compiler, composite) < 0) return TYPE_ERROR;
    return composite->type;
}

YType ylang_type_reference_element(Compiler *compiler, YType type)
{
    CompositeType *composite = ylang_type_composite(compiler, type);
    return composite && composite->kind == COMPOSITE_REFERENCE
        ? composite->element : TYPE_ERROR;
}

bool ylang_type_reference_is_mutable(Compiler *compiler, YType type)
{
    CompositeType *composite = ylang_type_composite(compiler, type);
    return composite && composite->kind == COMPOSITE_REFERENCE &&
           composite->is_mutable;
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
