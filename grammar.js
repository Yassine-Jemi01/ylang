module.exports = grammar({
  name: "ylang",

  extras: $ => [/\s/, $.line_comment, $.block_comment],

  word: $ => $.identifier,

  conflicts: $ => [
    [$._type, $.identifier],
    [$.call_expression, $.struct_initializer],
    [$.array_type, $.array_expression],
  ],

  rules: {
    source_file: $ => repeat($._statement),

    _statement: $ => choice(
      $.function_declaration,
      $.struct_declaration,
      $.enum_declaration,
      $.variable_declaration,
      $.import_declaration,
      $.from_import_declaration,
      $.if_statement,
      $.while_statement,
      $.for_statement,
      $.loop_statement,
      $.match_statement,
      $.switch_statement,
      $.return_statement,
      $.break_statement,
      $.continue_statement,
      $.expression_statement,
      $.block
    ),

    function_declaration: $ => choice(
      seq("function", field("name", $.identifier),
        "(", optional($.parameter_list), ")", "->",
        field("return_type", $._type), $.block),
      seq("fn", field("return_type", $._type), field("name", $.identifier),
        "(", optional($.parameter_list), ")", $.block)
    ),
    parameter_list: $ => commaSep1($.parameter),
    parameter: $ => choice(
      seq(field("type", $._type), field("name", $.identifier)),
      seq(field("name", $.identifier), ":", field("type", $._type))
    ),
    struct_declaration: $ => seq(
      "struct", field("name", $.type_identifier), "{",
      repeat($.field_declaration), "}"
    ),
    field_declaration: $ => seq($._type, $.identifier, optional("[]"), ";"),
    enum_declaration: $ => seq(
      "enum", field("name", $.type_identifier), "{",
      commaSep1($.enum_variant), optional(","), "}"
    ),
    enum_variant: $ => $.identifier,
    variable_declaration: $ => seq(
      choice(
        seq("let", optional(choice("const", "mut")),
          field("type", $._type), field("name", $.identifier)),
        seq(choice("let", "mut"), optional("mut"),
          field("name", $.identifier), ":", field("type", $._type)),
        seq("const", field("type", $._type), field("name", $.identifier))
      ),
      optional("[]"), optional(seq("=", $._expression)), ";"
    ),
    import_declaration: $ => seq(
      "import", choice($.string, $.module_path),
      optional(seq("as", $.identifier)), ";"
    ),
    module_path: $ => seq($.identifier, repeat1(seq(".", $.identifier))),
    from_import_declaration: $ => seq(
      "from", choice($.identifier, $.module_path, $.string),
      "import", commaSep1($.import_name), ";"
    ),
    import_name: $ => seq(
      field("name", $.identifier),
      optional(seq("as", field("alias", $.identifier)))
    ),
    if_statement: $ => seq("if", "(", $._expression, ")", $.block,
      optional(seq("else", choice($.block, $.if_statement)))),
    while_statement: $ => seq("while", "(", $._expression, ")", $.block),
    for_statement: $ => seq("for", "(", optional($._expression), ";",
      optional($._expression), ";", optional($._expression), ")", $.block),
    loop_statement: $ => seq("loop", $.block),
    match_statement: $ => seq("match", "(", $._expression, ")", "{",
      repeat($.match_arm), "}"),
    switch_statement: $ => seq("switch", "(", field("value", $._expression), ")", "{",
      repeat($.switch_arm), "}"),
    switch_arm: $ => choice(
      seq("case", field("label", $._expression), ":", repeat($._statement)),
      seq("default", ":", repeat($._statement))
    ),
    match_arm: $ => seq(
      field("pattern", choice($.identifier, $.qualified_identifier, $.integer, $.string, "true", "false", "_")),
      "->", choice($.block, $._expression), optional(",")
    ),
    return_statement: $ => seq("return", optional($._expression), ";"),
    break_statement: $ => seq("break", ";"),
    continue_statement: $ => seq("continue", ";"),
    block: $ => seq("{", repeat($._statement), "}"),
    expression_statement: $ => seq($._expression, ";"),

    _type: $ => choice(
      $.primitive_type, $.type_identifier,
      $.array_type, $.qualified_type,
      $.reference_type, $.raw_pointer_type
    ),
    reference_type: $ => seq("&", optional("mut"), $._type),
    raw_pointer_type: $ => seq("*", optional("mut"), $._type),
    primitive_type: $ => choice(
      "int", "float", "bool", "char", "byte", "string",
      "borrowed_string", "owned_string", "void", "http_task", "http_stream"
    ),
    type_identifier: $ => /[A-Z][A-Za-z0-9_]*/,
    qualified_type: $ => seq($.type_identifier, ".", $.type_identifier),
    array_type: $ => seq(
      choice($.primitive_type, $.type_identifier), "[",
      optional($.integer), "]"
    ),

    _expression: $ => choice(
      $.assignment_expression,
      $.binary_expression,
      $.unary_expression,
      $.await_expression,
      $.call_expression,
      $.member_expression,
      $.index_expression,
      $.struct_initializer,
      $.array_expression,
      $.parenthesized_expression,
      $.identifier,
      $.qualified_identifier,
      $.integer,
      $.float,
      $.string,
      $.character,
      $.format_string,
      $.boolean
    ),
    assignment_expression: $ => prec.right(1, seq(
      field("left", choice($.identifier, $.member_expression, $.index_expression, $.unary_expression)),
      field("operator", choice("=", "+=", "-=", "*=", "/=")),
      field("right", $._expression)
    )),
    binary_expression: $ => {
      const table = [
        [prec.left, 11, choice("*", "/", "%")],
        [prec.left, 10, choice("+", "-")],
        [prec.left, 9, choice("<<", ">>")],
        [prec.left, 8, choice("<", "<=", ">", ">=")],
        [prec.left, 7, choice("==", "!=")],
        [prec.left, 6, "&"],
        [prec.left, 5, "^"],
        [prec.left, 4, "|"],
        [prec.left, 3, "and"],
        [prec.left, 2, "or"],
      ];
      return choice(...table.map(([fn, precedence, operator]) =>
        fn(precedence, seq(
          field("left", $._expression),
          field("operator", operator),
          field("right", $._expression)
        ))
      ));
    },
    unary_expression: $ => prec(13, seq(
      choice("!", "-", "~", "not", "&", "*"),
      optional("mut"),
      $._expression
    )),
    await_expression: $ => prec(13, seq("await", $._expression)),
    call_expression: $ => prec(14, seq(
      field("function", choice($.identifier, $.member_expression, $.qualified_identifier)),
      "(", optional($.argument_list), ")"
    )),
    argument_list: $ => commaSep1($._expression),
    member_expression: $ => prec.left(14, seq($._expression, ".", field("property", $.identifier))),
    qualified_identifier: $ => prec(14, seq($.identifier, ".", $.identifier)),
    index_expression: $ => prec.left(14, seq($._expression, "[", $._expression, "]")),
    struct_initializer: $ => prec(2, seq($.type_identifier, "(", optional($.argument_list), ")")),
    array_expression: $ => seq("[", optional(commaSep1($._expression)), "]"),
    parenthesized_expression: $ => seq("(", $._expression, ")"),
    integer: $ => /(?:0[xX][0-9a-fA-F]+|[0-9]+)/,
    float: $ => /[0-9]+\.[0-9]+(?:[eE][+-]?[0-9]+)?/,
    string: $ => seq('"', repeat(choice($.escape_sequence, /[^"\\\n]/)), '"'),
    format_string: $ => seq('f"', repeat(choice($.interpolation, $.escape_sequence, /[^"\\\n{}]/)), '"'),
    interpolation: $ => seq("{", $._expression, "}"),
    character: $ => seq("'", choice($.escape_sequence, /[^'\\\n]/), "'"),
    escape_sequence: $ => /\\(?:[\\'"nrt0]|x[0-9a-fA-F]{2})/,
    boolean: $ => choice("true", "false"),
    identifier: $ => /[A-Za-z_][A-Za-z0-9_]*/,
    line_comment: $ => token(seq("//", /.*/)),
    block_comment: $ => token(seq("/*", /[^*]*\*+([^/*][^*]*\*+)*/, "/")),
  }
});

function commaSep1(rule) {
  return seq(rule, repeat(seq(",", rule)), optional(","));
}
