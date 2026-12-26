"use strict";

const assert = require("node:assert/strict");
const Module = require("node:module");

class CompletionItem {
  constructor(label, kind) { this.label = label; this.kind = kind; }
}
class MarkdownString {
  constructor(value) { this.value = value; }
}
class SnippetString {
  constructor(value) { this.value = value; }
}
class SignatureHelp {}
class SignatureInformation {
  constructor(label, documentation) {
    this.label = label;
    this.documentation = documentation;
    this.parameters = [];
  }
}
class ParameterInformation {
  constructor(label, documentation) {
    this.label = label;
    this.documentation = documentation;
  }
}

const vscodeMock = {
  CompletionItem,
  CompletionItemKind: { Function: 3 },
  MarkdownString,
  SnippetString,
  SignatureHelp,
  SignatureInformation,
  ParameterInformation
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === "vscode") return vscodeMock;
  return originalLoad.call(this, request, parent, isMain);
};

let extension;
try {
  extension = require("../extension");
} finally {
  Module._load = originalLoad;
}

function documentWithLine(text) {
  return { lineAt() { return { text }; } };
}

const completions = extension._provideIoCompletions(
  documentWithLine("    io."),
  { line: 0, character: 8 }
);
assert.equal(completions.length, 3, "io. should suggest all three safe I/O APIs");
assert.deepEqual(
  completions.map((item) => item.label),
  [
    "io.try_read_file(path)",
    "io.write_file_atomic(path, content)",
    "io.last_error()"
  ]
);
assert.ok(completions[0].documentation.value.includes("owned_string"));
assert.equal(completions[0].insertText.value, "io.try_read_file(\${1:path})");

const filtered = extension._provideIoCompletions(
  documentWithLine("io.write"),
  { line: 0, character: 8 }
);
assert.deepEqual(filtered.map((item) => item.label), [
  "io.write_file_atomic(path, content)"
]);

const nestedCompletions = extension._provideIoCompletions(
  documentWithLine("print(io."),
  { line: 0, character: 9 }
);
assert.equal(
  nestedCompletions.length,
  3,
  "io completions should also work inside nested expressions"
);

const terminalCompletions = extension._provideIoCompletions(
  documentWithLine("terminal."),
  { line: 0, character: 9 }
);
assert.deepEqual(
  terminalCompletions.map((item) => item.label),
  [
    "terminal.read_line(prompt?)",
    "terminal.read_int(prompt?)",
    "terminal.read_float(prompt?)",
    "terminal.read_bool(prompt?)",
    "terminal.write(text)",
    "terminal.write_line(text)",
    "terminal.clear()",
    "terminal.is_interactive()"
  ],
  "the terminal namespace should expose the complete documented API"
);
assert.equal(
  extension._provideIoCompletions(documentWithLine("terminal.read_i"), { line: 0, character: 15 }).length,
  1,
  "terminal completions should filter by the typed prefix"
);

const inputCompletions = extension._provideIoCompletions(
  documentWithLine("input."),
  { line: 0, character: 6 }
);
assert.deepEqual(
  inputCompletions.map((item) => item.label),
  ["input.int(prompt?)", "input.float(prompt?)", "input.string(prompt?)", "input.bool(prompt?)"],
  "the input namespace should expose all four typed readers"
);
const inputReadHelp = extension._provideIoSignatureHelp(
  documentWithLine('input.int("Age: "'),
  { line: 0, character: 21 }
);
assert.equal(inputReadHelp.signatures[0].label, "input.int(prompt?) → int");
assert.equal(inputReadHelp.signatures[0].parameters[0].label, "prompt?");

const terminalReadHelp = extension._provideIoSignatureHelp(
  documentWithLine('terminal.read_int("Age: "'),
  { line: 0, character: 27 }
);
assert.equal(terminalReadHelp.signatures[0].label, "terminal.read_int(prompt?) → int");
assert.equal(terminalReadHelp.signatures[0].parameters[0].label, "prompt?");
assert.equal(terminalReadHelp.activeParameter, 0);

const terminalWriteHelp = extension._provideIoSignatureHelp(
  documentWithLine('terminal.write_line("Hello", '),
  { line: 0, character: 29 }
);
assert.equal(terminalWriteHelp.signatures[0].label, "terminal.write_line(text) → bool");
assert.equal(terminalWriteHelp.activeParameter, 0);


const writeHelp = extension._provideIoSignatureHelp(
  documentWithLine('io.write_file_atomic("tasks.json", '),
  { line: 0, character: 34 }
);
assert.ok(writeHelp instanceof SignatureHelp);
assert.equal(writeHelp.signatures[0].label, "io.write_file_atomic(path, content) → bool");
assert.equal(writeHelp.signatures[0].parameters.length, 2);
assert.equal(writeHelp.activeParameter, 1);

const readHelp = extension._provideIoSignatureHelp(
  documentWithLine("io.try_read_file("),
  { line: 0, character: 18 }
);
assert.equal(readHelp.signatures[0].parameters[0].label, "path");

const errorHelp = extension._provideIoSignatureHelp(
  documentWithLine("io.last_error("),
  { line: 0, character: 14 }
);
assert.equal(errorHelp.signatures[0].parameters.length, 0);


const fsCompletions = extension._provideIoCompletions(
  documentWithLine("fs."),
  { line: 0, character: 3 }
);
assert.deepEqual(
  fsCompletions.map((item) => item.label),
  [
    "fs.list_dir(path)",
    "fs.create_dir(path)",
    "fs.move_path(source, destination)",
    "fs.rename(source, destination)",
    "fs.remove(path)",
    "fs.is_file(path)",
    "fs.is_dir(path)"
  ],
  "the filesystem namespace should expose all documented filesystem helpers"
);
assert.ok(fsCompletions[0].documentation.value.includes("owned_string"));
assert.equal(fsCompletions[2].insertText.value, "fs.move_path(\${1:source}, \${2:destination})");

const fsFiltered = extension._provideIoCompletions(
  documentWithLine("fs.move"),
  { line: 0, character: 7 }
);
assert.deepEqual(fsFiltered.map((item) => item.label), [
  "fs.move_path(source, destination)"
]);

const fsSignature = extension._provideIoSignatureHelp(
  documentWithLine("fs.move_path(source, "),
  { line: 0, character: 22 }
);
assert.equal(fsSignature.signatures[0].label, "fs.move_path(source, destination) → bool");
assert.equal(fsSignature.activeParameter, 1);

console.log("VS Code I/O, filesystem, and terminal autocomplete/signature help tests passed");
