"use strict";

const assert = require("node:assert/strict");
const Module = require("node:module");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

class Position {
  constructor(line, character) {
    this.line = line;
    this.character = character;
  }
}
class Range {
  constructor(start, end) {
    this.start = start;
    this.end = end;
  }
}
class Diagnostic {
  constructor(range, message, severity) {
    this.range = range;
    this.message = message;
    this.severity = severity;
  }
}
class Location {
  constructor(uri, range) {
    this.uri = uri;
    this.range = range;
  }
}
class DiagnosticRelatedInformation {
  constructor(location, message) {
    this.location = location;
    this.message = message;
  }
}

const vscodeMock = {
  Position,
  Range,
  Diagnostic,
  Location,
  DiagnosticRelatedInformation,
  DiagnosticSeverity: { Error: 0, Warning: 1 }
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

const document = {
  uri: {
    scheme: "file",
    fsPath: "/workspace/main.yl",
    toString() { return this.fsPath; }
  }
};

// Compiler discovery should honor PATH first, then the standard user/system
// install locations, while preserving explicitly configured paths.
const compilerRoot = fs.mkdtempSync(path.join(os.tmpdir(), "ylang-compiler-path-test-"));
try {
  const pathBin = path.join(compilerRoot, "path-bin");
  const userBin = path.join(compilerRoot, ".local", "bin");
  fs.mkdirSync(pathBin, { recursive: true });
  fs.mkdirSync(userBin, { recursive: true });
  const executableName = process.platform === "win32" ? "ylang.exe" : "ylang";
  const pathCompiler = path.join(pathBin, executableName);
  const userCompiler = path.join(userBin, executableName);
  fs.writeFileSync(pathCompiler, "");
  fs.writeFileSync(userCompiler, "");
  if (process.platform !== "win32") {
    fs.chmodSync(pathCompiler, 0o755);
    fs.chmodSync(userCompiler, 0o755);
  }
  assert.equal(
    extension._compilerExecutable("ylang", pathBin, compilerRoot, process.platform),
    pathCompiler,
    "compiler discovery should prefer the executable found on PATH"
  );
  assert.equal(
    extension._compilerExecutable("ylang", "", compilerRoot, process.platform),
    userCompiler,
    "compiler discovery should find a standard per-user installation"
  );
  const explicitCompiler = path.join(compilerRoot, "custom", "ylang");
  assert.equal(
    extension._compilerExecutable(explicitCompiler, pathBin, compilerRoot, process.platform),
    explicitCompiler,
    "an explicitly configured compiler path must remain authoritative"
  );
} finally {
  fs.rmSync(compilerRoot, { recursive: true, force: true });
}


const diagnostics = extension._parseDiagnostics([
  "error[E1002]: Expected ';' after variable declaration.",
  "  --> /tmp/ylang-check/main.yl:12:30",
  "   |",
  " 12 |     let string file_path = io.read_line();",
  "   |                              ^",
  "   = help: End the declaration with a semicolon.",
  "",
  "error[E2025]: All array elements must have the same type.",
  "  --> /tmp/ylang-check/main.yl:18:25",
  "   |",
  " 18 |     let int values[] = [1, true];",
  "   |                         ^",
  "   = help: Use one element type throughout the array literal.",
  "ylang: check failed with 2 error(s)."
].join("\n"), document);

assert.equal(diagnostics.length, 2, "both compiler errors should be parsed");
assert.equal(diagnostics[0].range.start.line, 11, "source lines should become zero-based");
assert.equal(diagnostics[0].range.start.character, 29, "source columns should become zero-based");
assert.equal(diagnostics[0].source, "YLang");
assert.equal(diagnostics[0].code, "E1002");
assert.ok(
  diagnostics[0].relatedInformation.some((item) => item.message.includes("Hint: End the declaration")),
  "compiler help text should be available as related information"
);
assert.ok(
  diagnostics[0].relatedInformation.some((item) => item.message.includes("Expected ';' after variable declaration")),
  "full compiler explanation should be retained"
);
assert.equal(diagnostics[1].code, "E2025");
assert.equal(diagnostics[1].message, "Array elements must have the same type");

const unknown = extension._parseDiagnostics([
  "error[E9999]: A new compiler diagnostic.",
  "  --> /tmp/ylang-check/main.yl:2:3",
  "   |",
  "  2 | x",
  "   |   ^"
].join("\n"), document);
assert.equal(unknown.length, 1);
assert.equal(unknown[0].message, "A new compiler diagnostic");


const v2Diagnostics = extension._parseDiagnostics([
  "error[E1022]: Imported source file could not be resolved or read.",
  "  --> /workspace/main.yl:2:1",
  "   |",
  '  2 | from "./math.yl" import add;',
  "   | ^",
  "error[E2063]: This match is not exhaustive.",
  "  --> /workspace/main.yl:8:5",
  "   |",
  "  8 | match (direction) {",
  "   |     ^",
  "error[E2077]: This struct has no field with that name.",
  "  --> /workspace/main.yl:10:15",
  "   |",
  " 10 | print(point.z);",
  "   |               ^"
].join("\n"), document);
assert.equal(v2Diagnostics.length, 3, "YLang 2.0 import, enum, and struct diagnostics should parse");
assert.equal(v2Diagnostics[0].message, "Imported file not found");
assert.equal(v2Diagnostics[1].message, "match is not exhaustive");
assert.equal(v2Diagnostics[2].message, "Unknown struct field");


const scratchRoot = fs.mkdtempSync(path.join(os.tmpdir(), "ylang-relative-import-test-"));
try {
  const sourcePath = path.join(scratchRoot, "main.yl");
  fs.writeFileSync(path.join(scratchRoot, "math.yl"), "function add() -> int { return 42; }\n");
  const scratchDocument = {
    uri: { scheme: "file", fsPath: sourcePath },
    getText() { return 'from "./math.yl" import add;\nfunction main() -> int { return add(); }\n'; }
  };
  const scratch = extension._temporarySource(scratchDocument);
  assert.equal(path.dirname(scratch.tempFile), scratchRoot,
    "unsaved checks should preserve the original directory for relative imports");
  assert.ok(path.basename(scratch.tempFile).endsWith(".yl"),
    "temporary compiler input should retain the YLang source extension");
  extension._cleanupTemporarySource(scratch);
  assert.equal(fs.existsSync(scratch.tempFile), false, "temporary source should be cleaned up");
} finally {
  fs.rmSync(scratchRoot, { recursive: true, force: true });
}

console.log("VS Code diagnostic parser tests passed");
