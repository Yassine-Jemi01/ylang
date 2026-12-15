import importlib.util
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).resolve().parents[1] / "ylang-lsp.py"
SPEC = importlib.util.spec_from_file_location("ylang_lsp", MODULE_PATH)
LSP = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(LSP)


class YLangLspSymbolsTests(unittest.TestCase):
    def test_return_type_first_function(self):
        found = LSP.symbols("fn int add(left: int, right: int) { return left + right; }")
        self.assertEqual(len(found), 1)
        self.assertEqual(found[0]["name"], "add")
        self.assertEqual(found[0]["kind"], "function")
        self.assertEqual(found[0]["detail"], "function(left: int, right: int) -> int")

    def test_legacy_function(self):
        found = LSP.symbols("function add(int left, int right) -> int { return left + right; }")
        self.assertEqual(found[0]["name"], "add")
        self.assertEqual(found[0]["kind"], "function")

    def test_immutable_and_mutable_annotated_bindings(self):
        source = "const LIMIT: int = 100;\nlet limit: int = 10;\nlet mut score: int = 0;\nmut count: u64;"
        found = LSP.symbols(source)
        by_name = {item["name"]: item for item in found}
        self.assertEqual(by_name["LIMIT"]["detail"], "constant: int")
        self.assertEqual(by_name["limit"]["detail"], "variable: int")
        self.assertEqual(by_name["score"]["detail"], "variable: int")
        self.assertEqual(by_name["count"]["detail"], "variable: u64")

    def test_legacy_typed_and_const_bindings(self):
        source = "let int age = 16;\nlet const int LIMIT = 100;"
        found = LSP.symbols(source)
        by_name = {item["name"]: item for item in found}
        self.assertEqual(by_name["age"]["detail"], "variable: int")
        self.assertEqual(by_name["LIMIT"]["detail"], "variable: int")

    def test_document_symbol_positions_are_zero_based(self):
        source = "fn int first() { return 1; }\\nconst LIMIT: int = 10;\\nlet mut score: int = 0;"
        found = {item["name"]: item for item in LSP.symbols(source)}
        self.assertEqual(found["first"]["line"], 0)
        self.assertEqual(found["LIMIT"]["line"], 1)
        self.assertEqual(found["score"]["line"], 2)
        for name, item in found.items():
            self.assertEqual(item["character"], source.splitlines()[item["line"]].index(name))

    def test_document_symbol_protocol_classifies_constants(self):
        uri = "file:///tmp/ylang-symbols.yl"
        LSP.DOCS[uri] = "fn int first() { return 1; }\\nconst LIMIT: int = 10;"
        responses = []
        original_respond = LSP.respond
        LSP.respond = lambda request_id, result: responses.append((request_id, result))
        try:
            LSP.handle({
                "jsonrpc": "2.0",
                "id": 7,
                "method": "textDocument/documentSymbol",
                "params": {"textDocument": {"uri": uri}},
            })
        finally:
            LSP.respond = original_respond
            LSP.DOCS.pop(uri, None)
        self.assertEqual(responses[0][0], 7)
        symbols = {item["name"]: item for item in responses[0][1]}
        self.assertEqual(symbols["LIMIT"]["kind"], 14)
        self.assertEqual(symbols["LIMIT"]["range"]["start"]["line"], 1)
        self.assertEqual(symbols["first"]["kind"], 12)

    def test_2_4_keyword_and_fixed_width_type_completion(self):
        self.assertIn("fn", LSP.KEYWORDS)
        self.assertIn("match", LSP.KEYWORDS)
        for type_name in ("i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "byte"):
            self.assertIn(type_name, LSP.TYPES)

    def test_struct_enum_and_inferred_binding(self):
        source = "struct Point {}\nenum Direction { North }\nlet answer = 42;"
        found = {item["name"]: item for item in LSP.symbols(source)}
        self.assertEqual(found["Point"]["kind"], "struct")
        self.assertEqual(found["Direction"]["kind"], "enum")
        self.assertEqual(found["answer"]["kind"], "variable")


if __name__ == "__main__":
    unittest.main()
