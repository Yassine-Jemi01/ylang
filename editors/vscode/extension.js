"use strict";

const vscode = require("vscode");
const childProcess = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

let diagnostics;
let output;
let compilerMissingNoticeShown = false;
const documentStates = new Map();

function setting(name, fallback) {
  return vscode.workspace.getConfiguration("ylang").get(name, fallback);
}

function stateFor(uri) {
  const key = uri.toString();
  let state = documentStates.get(key);
  if (!state) {
    state = { revision: 0, timer: undefined, child: undefined };
    documentStates.set(key, state);
  }
  return state;
}

function cancelPending(document) {
  const state = stateFor(document.uri);
  state.revision += 1;
  if (state.timer) {
    clearTimeout(state.timer);
    state.timer = undefined;
  }
  if (state.child && !state.child.killed) {
    state.child.kill();
  }
  state.child = undefined;
  return state.revision;
}

function compilerExecutable(configured, envPath = process.env.PATH || "", home = os.homedir(), platform = process.platform) {
  const expanded = configured.startsWith("~/")
    ? path.join(home, configured.slice(2))
    : configured;

  // Explicit paths are authoritative. Only search fallback locations for the
  // default command name, so a user's custom compiler choice is never ignored.
  if (path.isAbsolute(expanded) || expanded.includes(path.sep)) return expanded;

  const executableName = platform === "win32" && !/\\.exe$/i.test(expanded)
    ? expanded + ".exe"
    : expanded;
  const searchDirectories = [
    ...envPath.split(path.delimiter).filter(Boolean),
    path.join(home, ".local", "bin"),
    "/usr/local/bin",
    "/opt/homebrew/bin",
    "/usr/bin",
    "/bin"
  ];

  for (const directory of [...new Set(searchDirectories)]) {
    const candidate = path.join(directory, executableName);
    try {
      fs.accessSync(candidate, platform === "win32" ? fs.constants.F_OK : fs.constants.X_OK);
      return candidate;
    } catch (_) {
      // Continue through PATH and standard installation locations.
    }
  }

  // Let execFile produce the normal ENOENT path and the extension's
  // actionable compiler-missing notification.
  return expanded;
}

const SHORT_MESSAGES = {
  E1001: "Invalid character",
  E1002: "Syntax error",
  E1003: "Expected a value",
  E1004: "Invalid assignment",
  E1005: "Put this code inside a function",
  E1010: "Invalid f-string",
  E1011: "Extra '}' in f-string",
  E1012: "Missing '}' in f-string",
  E1013: "Empty f-string placeholder",
  E1014: "Invalid f-string expression",
  E1015: "print() needs a value",
  E1016: "Unknown standard-library namespace",
  E1017: "Expression nesting too deep",
  E1020: "Invalid import declaration",
  E1022: "Imported file not found",
  E1023: "Circular import",
  E1024: "Imported name not found",
  E1025: "Conflicting or duplicate import",
  E1026: "Cannot import the entry point",
  E2001: "Type mismatch",
  E2002: "Unknown type",
  E2003: "const needs a value",
  E2004: "Name already declared",
  E2005: "void cannot be used here",
  E2010: "Integer is too large",
  E2011: "Invalid float value",
  E2012: "char must be one byte",
  E2013: "Cannot use void in an f-string",
  E2014: "No calls or assignments inside f-strings",
  E2015: "String literals cannot contain NUL bytes",
  E2017: "const arrays are not supported",
  E2018: "Array needs an initializer",
  E2019: "Array literal needs an array declaration",
  E2020: "Unknown variable",
  E2021: "Variable may be uninitialized",
  E2022: "Cannot change a const variable",
  E2023: "Assignment cannot be used as a value",
  E2024: "Array literal cannot be empty",
  E2025: "Array elements must have the same type",
  E2026: "Only named fixed-size arrays can be indexed",
  E2027: "Indexing requires an array",
  E2028: "Array index must be an integer",
  E2029: "Array must be indexed before use",
  E2030: "Minus needs a number",
  E2031: "'not' needs true or false",
  E2032: "'and' and 'or' need true/false values",
  E2033: "'%' needs integers",
  E2034: "Use matching number types",
  E2035: "Compare matching types",
  E2036: "Compare values of the same type",
  E2037: "Whole-array assignment is not supported",
  E2038: "Array needs an array literal initializer",
  E2040: "Unknown function",
  E2041: "Wrong number of arguments",
  E2042: "Argument type mismatch",
  E2043: "Duplicate function definition",
  E2044: "This function requires string arguments",
  E2045: "Invalid conversion argument type",
  E2050: "Cannot print a void value",
  E2051: "if condition must be true or false",
  E2052: "'break' or 'continue' must be inside loop()",
  E2053: "Return value missing",
  E2054: "void function cannot return a value",
  E2055: "Return type mismatch",
  E2056: "Global value must be a constant",
  E2060: "Missing main() function",
  E2061: "Invalid main() function",
  E2062: "Some path is missing a return",
  E2057: "match needs an enum value",
  E2058: "Enum type mismatch in match arm",
  E2059: "Duplicate enum match arm",
  E2063: "match is not exhaustive",
  E2064: "match value cannot call or assign",
  E2074: "Incorrect struct constructor argument count",
  E2075: "Struct field type mismatch",
  E2076: "Field access requires a struct",
  E2077: "Unknown struct field",
  E2078: "Unsupported struct assignment target",
  E2079: "Struct values cannot be printed directly",
  E2070: "Duplicate type name",
  E2071: "Duplicate struct field",
  E2072: "Unsupported struct field type",
  E2073: "Struct needs a field",
  E2080: "Unknown enum variant",
  E2081: "Duplicate enum type",
  E2082: "Duplicate enum variant",
  E2083: "Empty enum declaration",
  E2084: "Match arm needs an enum variant",
  E2085: "Wrong number of GUI arguments",
  E2086: "Wrong number of conversion arguments",
  E2087: "Wrong number of length arguments",
  E2088: "Wrong number of library arguments",
  E2089: "Unknown GUI function",
  E2090: "GUI argument type mismatch",
  E2091: "Cannot print enum values",
  E2092: "Invalid assignment target",
  E2093: "Invalid increment target",
  E2094: "Function needs an array argument",
  E2095: "'+=' needs an int or float target",
  E2096: "length needs an array",
  E2097: "Wrong number of math arguments",
  E2098: "Math arguments must be float",
  E2099: "Array element type mismatch",
  E2155: "Bitwise operators require int operands"
};

function shortMessage(code, original) {
  if (code && SHORT_MESSAGES[code]) {
    if (code === "E1002") {
      const expected = String(original || "").match(/Expected ['"](.+?)['"]/i);
      if (expected) return "Expected " + expected[1];
    }
    return SHORT_MESSAGES[code];
  }

  const message = String(original || "YLang error").replace(/\s+/g, " ").trim();
  if (message.length <= 58) return message.replace(/\.$/, "");
  return message.slice(0, 55).trimEnd() + "...";
}

function parseDiagnostics(text, document) {
  const lines = text.split(/\r?\n/);
  const blocks = [];
  let current;

  for (const line of lines) {
    const header = line.match(/^(error|warning)(?:\[([^\]]+)\])?:\s*(.*)$/);
    if (header) {
      if (current) blocks.push(current);
      current = {
        severity: header[1],
        code: header[2] || undefined,
        message: header[3],
        lines: [line]
      };
    } else if (current) {
      current.lines.push(line);
    }
  }
  if (current) blocks.push(current);

  const found = [];
  for (const block of blocks) {
    const locationLine = block.lines.find((line) => /^\s*-->\s+.+:\d+:\d+\s*$/.test(line));
    if (!locationLine) continue;

    const location = locationLine.match(/^\s*-->\s+(.+):(\d+):(\d+)\s*$/);
    if (!location) continue;

    const sourceLine = Number(location[2]);
    const sourceColumn = Number(location[3]);
    if (!Number.isInteger(sourceLine) || sourceLine < 1 ||
        !Number.isInteger(sourceColumn) || sourceColumn < 1) {
      continue;
    }

    const caretLine = block.lines.find((line) => /^\s*\|\s*\^+/.test(line));
    const caretMatch = caretLine && caretLine.match(/^\s*\|\s*(\^+)/);
    const width = caretMatch ? caretMatch[1].length : 1;
    const start = new vscode.Position(sourceLine - 1, sourceColumn - 1);
    const end = new vscode.Position(sourceLine - 1, sourceColumn - 1 + width);
    const severity = block.severity === "warning"
      ? vscode.DiagnosticSeverity.Warning
      : vscode.DiagnosticSeverity.Error;

    const message = shortMessage(block.code, block.message);
    const diagnostic = new vscode.Diagnostic(new vscode.Range(start, end), message, severity);
    diagnostic.source = "YLang";
    if (block.code) diagnostic.code = block.code;

    // Keep inline diagnostics short, but retain the compiler's complete explanation
    // and actionable help text in the hover/related-information UI.
    const relatedInformation = [];
    if (block.message && message !== block.message.replace(/\.$/, "")) {
      relatedInformation.push(new vscode.DiagnosticRelatedInformation(
        new vscode.Location(document.uri, start),
        block.message
      ));
    }
    const helpLine = block.lines.find((line) => /^\s*=\s*help:\s*/.test(line));
    if (helpLine) {
      const hint = helpLine.replace(/^\s*=\s*help:\s*/, "").trim();
      if (hint) {
        relatedInformation.push(new vscode.DiagnosticRelatedInformation(
          new vscode.Location(document.uri, start),
          "Hint: " + hint
        ));
      }
    }
    if (relatedInformation.length) diagnostic.relatedInformation = relatedInformation;
    found.push(diagnostic);
  }

  return found;
}

let temporarySourceCounter = 0;

function temporarySource(document) {
  const originalPath = document.uri.scheme === "file" ? document.uri.fsPath : "";
  const originalName = originalPath ? path.basename(originalPath) : "untitled.yl";
  const filename = originalName.toLowerCase().endsWith(".yl") ? originalName : "untitled.yl";

  // Keep the scratch source beside the real file so imports such as
  // from "./math.yl" import add; resolve exactly as they do for the saved file.
  if (originalPath) {
    const sourceDirectory = path.dirname(originalPath);
    const stem = filename.replace(/\.yl$/i, "");
    for (let attempt = 0; attempt < 8; attempt += 1) {
      const tempFile = path.join(
        sourceDirectory,
        `.${stem}.ylang-check-${process.pid}-${Date.now()}-${temporarySourceCounter++}.yl`
      );
      try {
        fs.writeFileSync(tempFile, document.getText(), { encoding: "utf8", flag: "wx" });
        return { tempFile, tempDirectory: undefined };
      } catch (error) {
        if (error.code === "EEXIST") continue;
        break;
      }
    }
  }

  // Untitled files (or read-only source directories) still get ordinary
  // diagnostics through a system temporary directory. Relative imports may
  // not resolve in this fallback because there is no writable sibling path.
  const tempDirectory = fs.mkdtempSync(path.join(os.tmpdir(), "ylang-vscode-"));
  const tempFile = path.join(tempDirectory, filename);
  fs.writeFileSync(tempFile, document.getText(), "utf8");
  return { tempDirectory, tempFile };
}

function cleanupTemporarySource(temporary) {
  try {
    if (temporary.tempDirectory) {
      fs.rmSync(temporary.tempDirectory, { recursive: true, force: true });
    } else {
      fs.rmSync(temporary.tempFile, { force: true });
    }
  } catch (cleanupError) {
    output.appendLine("Could not remove temporary files: " + String(cleanupError));
  }
}

function showCompilerMissing(compiler) {
  output.appendLine("Could not start YLang compiler: " + compiler);
  output.appendLine("Set ylang.compilerPath to the full path of your ylang executable.");
  if (compilerMissingNoticeShown) return;
  compilerMissingNoticeShown = true;
  vscode.window.showErrorMessage(
    "YLang compiler was not found. Set 'ylang.compilerPath' to its full path.",
    "Open Setting"
  ).then((choice) => {
    if (choice === "Open Setting") {
      vscode.commands.executeCommand(
        "workbench.action.openSettings",
        "ylang.compilerPath"
      );
    }
  });
}

function checkDocument(document, revision) {
  if (document.languageId !== "ylang") return;
  const state = stateFor(document.uri);
  if (state.revision !== revision) return;

  let temporary;
  try {
    temporary = temporarySource(document);
  } catch (error) {
    output.appendLine("Could not create temporary source: " + String(error));
    return;
  }

  const configuredCompiler = setting("compilerPath", "ylang");
  const compiler = compilerExecutable(configuredCompiler);
  const cwd = document.uri.scheme === "file"
    ? path.dirname(document.uri.fsPath)
    : (vscode.workspace.workspaceFolders?.[0]?.uri.fsPath || os.homedir());
  const timeout = setting("checkTimeoutMs", 10000);

  output.appendLine("Checking " + document.uri.fsPath + " with " + compiler);
  const child = childProcess.execFile(
    compiler,
    ["check", temporary.tempFile],
    { cwd, timeout, maxBuffer: 1024 * 1024, encoding: "utf8" },
    (error, stdout, stderr) => {
      cleanupTemporarySource(temporary);

      if (state.child === child) state.child = undefined;
      if (state.revision !== revision) return;

      if (error && error.code === "ENOENT") {
        diagnostics.delete(document.uri);
        showCompilerMissing(compiler);
        return;
      }

      compilerMissingNoticeShown = false;
      const combined = [stderr || "", stdout || ""].filter(Boolean).join("\n");
      const parsed = parseDiagnostics(combined, document);
      diagnostics.set(document.uri, parsed);

      if (error && error.killed) {
        output.appendLine("YLang check timed out after " + timeout + " ms.");
      } else if (error && !parsed.length && error.code !== 0) {
        // Log all unparsed failures, including exit code 1, rather than silently
        // clearing diagnostics if the compiler output format ever changes.
        output.appendLine("YLang check exited unexpectedly: " + error.message);
        if (combined.trim()) output.appendLine(combined.trim());
      } else if (parsed.length) {
        output.appendLine(parsed.length + " diagnostic(s) found.");
      } else {
        output.appendLine("No errors found.");
      }
    }
  );
  state.child = child;
}

function scheduleCheck(document, delayMs = 350) {
  if (document.languageId !== "ylang") return;
  const state = stateFor(document.uri);
  const revision = cancelPending(document);
  state.timer = setTimeout(() => {
    state.timer = undefined;
    checkDocument(document, revision);
  }, delayMs);
}

function checkCurrentFile() {
  const document = vscode.window.activeTextEditor?.document;
  if (!document || document.languageId !== "ylang") {
    vscode.window.showInformationMessage("Open a YLang (.yl) file first.");
    return;
  }
  scheduleCheck(document, 0);
  output.show(true);
}

function quotePosixShellArgument(value) {
  return "'" + String(value).replace(/'/g, "'\\''") + "'";
}

async function debugCurrentFile() {
  const document = vscode.window.activeTextEditor?.document;
  if (!document || document.languageId !== "ylang") {
    vscode.window.showInformationMessage("Open a YLang (.yl) file first.");
    return;
  }
  if (document.uri.scheme !== "file") {
    vscode.window.showErrorMessage("Save the YLang file to disk before starting the debugger.");
    return;
  }
  if (process.platform === "win32") {
    vscode.window.showInformationMessage(
      "Interactive YLang debugging currently supports GDB on Linux and LLDB on macOS. Windows debug integration is not implemented yet."
    );
    return;
  }
  if (!(await document.save())) {
    vscode.window.showInformationMessage("Save the YLang file before debugging.");
    return;
  }

  const sourcePath = document.uri.fsPath;
  const sourceDirectory = path.dirname(sourcePath);
  const sourceName = path.basename(sourcePath, path.extname(sourcePath));
  const executablePath = path.join(sourceDirectory, sourceName + ".debug");
  const compiler = compilerExecutable(setting("compilerPath", "ylang"));

  output.appendLine("Starting YLang debug build for " + sourcePath);
  output.appendLine("The integrated terminal will open GDB (Linux) or LLDB (macOS).");
  const terminal = vscode.window.createTerminal({
    name: "YLang Debug: " + sourceName,
    cwd: sourceDirectory
  });
  terminal.show();
  terminal.sendText([
    quotePosixShellArgument(compiler),
    "debug",
    quotePosixShellArgument(sourcePath),
    "-o",
    quotePosixShellArgument(executablePath)
  ].join(" "));
}


const IO_API = [
  {
    name: "try_read_file",
    label: "io.try_read_file(path)",
    insertText: "io.try_read_file(\${1:path})",
    detail: "Read a text file without terminating the program",
    documentation: "Returns an \`owned_string\`. On failure, returns an empty string and records the reason in \`io.last_error()\`. A successfully read empty file clears the previous error. Embedded NUL bytes are rejected.",
    parameters: [{ name: "path", documentation: "Path to the text file." }],
    returns: "owned_string"
  },
  {
    name: "write_file_atomic",
    label: "io.write_file_atomic(path, content)",
    insertText: "io.write_file_atomic(\${1:path}, \${2:content})",
    detail: "Atomically write or replace a text file",
    documentation: "Returns \`true\` on success or \`false\` on failure. Writes a uniquely created temporary file in the target directory, flushes it, then atomically replaces the target. It does not create missing parent directories.",
    parameters: [
      { name: "path", documentation: "Destination file path." },
      { name: "content", documentation: "Text to write to the destination." }
    ],
    returns: "bool"
  },
  {
    name: "last_error",
    label: "io.last_error()",
    insertText: "io.last_error()",
    detail: "Get the latest text-I/O diagnostic",
    documentation: "Returns the latest text-I/O diagnostic, or \`No error\` after a successful operation. A later successful \`io.try_read_file\` or \`io.write_file_atomic\` clears the previous diagnostic.",
    parameters: [],
    returns: "string"
  }
];

const FS_API = [
  {
    name: "list_dir",
    label: "fs.list_dir(path)",
    insertText: "fs.list_dir(\${1:path})",
    detail: "List direct entries in a directory",
    documentation: "Returns an \`owned_string\` with one entry name per line. The listing is non-recursive, ordering is platform-dependent, and filenames containing newlines are ambiguous.",
    parameters: [{ name: "path", documentation: "Directory path to inspect." }],
    returns: "owned_string"
  },
  {
    name: "create_dir",
    label: "fs.create_dir(path)",
    insertText: "fs.create_dir(\${1:path})",
    detail: "Create one directory level",
    documentation: "Returns \`true\` when one directory level is created. It does not create missing parents and returns \`false\` when the directory already exists.",
    parameters: [{ name: "path", documentation: "Directory path to create." }],
    returns: "bool"
  },
  {
    name: "move_path",
    label: "fs.move_path(source, destination)",
    insertText: "fs.move_path(\${1:source}, \${2:destination})",
    detail: "Move a file or directory",
    documentation: "Returns \`false\` when the destination already exists or the move fails. Cross-volume moves may fail; the destination check is not atomic against concurrent changes.",
    parameters: [
      { name: "source", documentation: "Existing file or directory path." },
      { name: "destination", documentation: "New path; it must not already exist." }
    ],
    returns: "bool"
  },
  {
    name: "rename",
    label: "fs.rename(source, destination)",
    insertText: "fs.rename(\${1:source}, \${2:destination})",
    detail: "Rename a file or directory",
    documentation: "Uses the same filesystem move semantics as \`fs.move_path\` and returns a boolean status.",
    parameters: [
      { name: "source", documentation: "Existing file or directory path." },
      { name: "destination", documentation: "New path; it must not already exist." }
    ],
    returns: "bool"
  },
  {
    name: "remove",
    label: "fs.remove(path)",
    insertText: "fs.remove(\${1:path})",
    detail: "Remove a file or empty directory",
    documentation: "Returns \`true\` on success. Directories must be empty; this operation is not recursive.",
    parameters: [{ name: "path", documentation: "File or empty directory path." }],
    returns: "bool"
  },
  {
    name: "is_file",
    label: "fs.is_file(path)",
    insertText: "fs.is_file(\${1:path})",
    detail: "Check whether a path is a regular file",
    documentation: "Returns \`true\` for a regular file. Symbolic links are followed where supported.",
    parameters: [{ name: "path", documentation: "Path to inspect." }],
    returns: "bool"
  },
  {
    name: "is_dir",
    label: "fs.is_dir(path)",
    insertText: "fs.is_dir(\${1:path})",
    detail: "Check whether a path is a directory",
    documentation: "Returns \`true\` for a directory. Symbolic links are followed where supported.",
    parameters: [{ name: "path", documentation: "Path to inspect." }],
    returns: "bool"
  }
];

const TERMINAL_API = [
  {
    name: "read_line",
    label: "terminal.read_line(prompt?)",
    insertText: "terminal.read_line()",
    detail: "Read one line of text",
    documentation: "Returns an \`owned_string\`. The optional prompt is printed and flushed before reading. EOF returns an empty owned string.",
    parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }],
    returns: "owned_string"
  },
  {
    name: "read_int",
    label: "terminal.read_int(prompt?)",
    insertText: "terminal.read_int()",
    detail: "Read a signed 64-bit integer",
    documentation: "Returns an \`int\`. The optional prompt is printed and flushed. Invalid input or overflow causes a runtime error.",
    parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }],
    returns: "int"
  },
  {
    name: "read_float",
    label: "terminal.read_float(prompt?)",
    insertText: "terminal.read_float()",
    detail: "Read a finite floating-point value",
    documentation: "Returns a \`float\`. The optional prompt is printed and flushed. Invalid or non-finite input causes a runtime error.",
    parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }],
    returns: "float"
  },
  {
    name: "read_bool",
    label: "terminal.read_bool(prompt?)",
    insertText: "terminal.read_bool()",
    detail: "Read a boolean value",
    documentation: "Returns a \`bool\`. Accepts true, false, yes, no, 1, or 0. The prompt is optional.",
    parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }],
    returns: "bool"
  },
  {
    name: "write",
    label: "terminal.write(text)",
    insertText: "terminal.write(\${1:text})",
    detail: "Write text without a newline",
    documentation: "Writes text, flushes stdout, and returns a \`bool\` status.",
    parameters: [{ name: "text", documentation: "Text to write." }],
    returns: "bool"
  },
  {
    name: "write_line",
    label: "terminal.write_line(text)",
    insertText: "terminal.write_line(\${1:text})",
    detail: "Write text followed by a newline",
    documentation: "Writes text followed by a newline, flushes stdout, and returns a \`bool\` status.",
    parameters: [{ name: "text", documentation: "Text to write." }],
    returns: "bool"
  },
  {
    name: "clear",
    label: "terminal.clear()",
    insertText: "terminal.clear()",
    detail: "Clear the terminal screen",
    documentation: "Emits the ANSI clear-screen and home-cursor sequence. Returns a \`bool\` status.",
    parameters: [],
    returns: "bool"
  },
  {
    name: "is_interactive",
    label: "terminal.is_interactive()",
    insertText: "terminal.is_interactive()",
    detail: "Check whether stdin is attached to a terminal",
    documentation: "Returns \`true\` when standard input is attached to a terminal.",
    parameters: [],
    returns: "bool"
  }
];

const INPUT_API = [
  { name: "int", label: "input.int(prompt?)", insertText: "input.int()", detail: "Read a signed 64-bit integer", documentation: "Returns an int. The prompt is optional; invalid input or overflow causes a runtime error.", parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }], returns: "int" },
  { name: "float", label: "input.float(prompt?)", insertText: "input.float()", detail: "Read a finite floating-point value", documentation: "Returns a float. The prompt is optional; invalid or non-finite input causes a runtime error.", parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }], returns: "float" },
  { name: "string", label: "input.string(prompt?)", insertText: "input.string()", detail: "Read one line of text", documentation: "Returns an owned_string. The prompt is optional.", parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }], returns: "owned_string" },
  { name: "bool", label: "input.bool(prompt?)", insertText: "input.bool()", detail: "Read a boolean value", documentation: "Returns a bool. Accepts true, false, yes, no, 1, or 0. The prompt is optional.", parameters: [{ name: "prompt?", documentation: "Optional text displayed before waiting for input." }], returns: "bool" }
];

function apiForName(namespace, name) {
  const api = namespace === "terminal" ? TERMINAL_API : namespace === "input" ? INPUT_API : namespace === "fs" ? FS_API : IO_API;
  return api.find((entry) => entry.name === name);
}

function provideIoCompletions(document, position) {
  const line = document.lineAt(position.line).text.slice(0, position.character);
  const match = line.match(/\b(io|terminal|input|fs)\.([A-Za-z_]*)$/);
  if (!match) return undefined;
  const namespace = match[1];
  const prefix = match[2];
  const api = namespace === "terminal" ? TERMINAL_API : namespace === "input" ? INPUT_API : namespace === "fs" ? FS_API : IO_API;
  return api
    .filter((entry) => entry.name.startsWith(prefix))
    .map((entry) => {
      const item = new vscode.CompletionItem(entry.label, vscode.CompletionItemKind.Function);
      item.detail = entry.detail + " → " + entry.returns;
      item.documentation = new vscode.MarkdownString(entry.documentation);
      item.insertText = new vscode.SnippetString(entry.insertText);
      item.filterText = namespace + "." + entry.name;
      item.sortText = "0_" + entry.name;
      return item;
    });
}

function provideIoSignatureHelp(document, position) {
  const line = document.lineAt(position.line).text.slice(0, position.character);
  const match = line.match(/\b(io|terminal|input|fs)\.([A-Za-z_]+)\s*\(([^()]*)$/);
  if (!match) return undefined;

  const namespace = match[1];
  const entry = apiForName(namespace, match[2]);
  if (!entry) return undefined;
  const help = new vscode.SignatureHelp();
  const signature = new vscode.SignatureInformation(
    entry.label + " → " + entry.returns,
    entry.documentation
  );
  signature.parameters = entry.parameters.map((parameter) =>
    new vscode.ParameterInformation(parameter.name, parameter.documentation)
  );
  help.signatures = [signature];
  help.activeSignature = 0;
  help.activeParameter = entry.parameters.length
    ? Math.min((match[3].match(/,/g) || []).length, entry.parameters.length - 1)
    : 0;
  return help;
}

function activate(context) {
  diagnostics = vscode.languages.createDiagnosticCollection("ylang");
  output = vscode.window.createOutputChannel("YLang");
  context.subscriptions.push(diagnostics, output);

  context.subscriptions.push(
    vscode.languages.registerCompletionItemProvider(
      { language: "ylang" },
      { provideCompletionItems: provideIoCompletions },
      "."
    ),
    vscode.languages.registerSignatureHelpProvider(
      { language: "ylang" },
      { provideSignatureHelp: provideIoSignatureHelp },
      "(",
      ","
    )
  );

  context.subscriptions.push(
    vscode.commands.registerCommand("ylang.checkCurrentFile", checkCurrentFile),
    vscode.commands.registerCommand("ylang.showOutput", () => output.show()),
    vscode.commands.registerCommand("ylang.debugCurrentFile", debugCurrentFile)
  );

  context.subscriptions.push(
    vscode.workspace.onDidOpenTextDocument((document) => {
      if (setting("checkOnOpen", true)) scheduleCheck(document, 100);
    }),
    vscode.workspace.onDidChangeTextDocument((event) => {
      if (setting("checkOnChange", true)) scheduleCheck(event.document, 450);
    }),
    vscode.workspace.onDidSaveTextDocument((document) => {
      if (setting("checkOnSave", true)) scheduleCheck(document, 0);
    }),
    vscode.workspace.onDidCloseTextDocument((document) => {
      const key = document.uri.toString();
      const state = documentStates.get(key);
      if (state) {
        if (state.timer) clearTimeout(state.timer);
        if (state.child && !state.child.killed) state.child.kill();
        documentStates.delete(key);
      }
      diagnostics.delete(document.uri);
    }),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (event.affectsConfiguration("ylang.compilerPath") ||
          event.affectsConfiguration("ylang.checkOnChange") ||
          event.affectsConfiguration("ylang.checkOnOpen") ||
          event.affectsConfiguration("ylang.checkOnSave") ||
          event.affectsConfiguration("ylang.checkTimeoutMs")) {
        for (const document of vscode.workspace.textDocuments) {
          if (document.languageId === "ylang") scheduleCheck(document, 0);
        }
      }
    })
  );

  for (const document of vscode.workspace.textDocuments) {
    if (document.languageId === "ylang" && setting("checkOnOpen", true)) {
      scheduleCheck(document, 100);
    }
  }
}

function deactivate() {
  for (const state of documentStates.values()) {
    if (state.timer) clearTimeout(state.timer);
    if (state.child && !state.child.killed) state.child.kill();
  }
  documentStates.clear();
}

module.exports = {
  activate,
  deactivate,
  _compilerExecutable: compilerExecutable,
  _parseDiagnostics: parseDiagnostics,
  _temporarySource: temporarySource,
  _cleanupTemporarySource: cleanupTemporarySource,
  _provideIoCompletions: provideIoCompletions,
  _provideIoSignatureHelp: provideIoSignatureHelp
};

