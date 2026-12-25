"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "..");
const manifest = JSON.parse(fs.readFileSync(path.join(root, "package.json"), "utf8"));

assert.equal(manifest.publisher, "yassine-jemi01");
assert.equal(manifest.version, "0.8.2");
assert.ok(manifest.engines.vscode, "the VS Code engine range must be declared");
assert.ok(manifest.main && fs.existsSync(path.join(root, manifest.main)), "the extension entry point must exist");

const language = manifest.contributes.languages.find((item) => item.id === "ylang");
assert.ok(language, "the ylang language must be contributed");
assert.ok(language.extensions.includes(".yl"), "YLang files must be registered as .yl");
const explorerExcludes = manifest.contributes.configurationDefaults["files.exclude"];
assert.equal(explorerExcludes["**/.*.ylang-check-*.yl"], true,
  "temporary YLang check files must stay hidden from the Explorer");
assert.equal(language.configuration, "./language-configuration.json");
assert.deepEqual(language.icon, {
  light: "./assets/ylang-mark.svg",
  dark: "./assets/ylang-mark.svg",
}, "the language icon must use the compact YLang mark, not the full wordmark");
assert.ok(fs.existsSync(path.join(root, "assets/ylang-mark.svg")), "the compact YLang mark asset must exist");

const commands = new Map((manifest.contributes.commands || []).map((item) => [item.command, item.title]));
assert.equal(commands.get("ylang.checkCurrentFile"), "YLang: Check Current File");
assert.equal(commands.get("ylang.showOutput"), "YLang: Show Output");
assert.equal(commands.get("ylang.debugCurrentFile"), "YLang: Debug Current File");

const extensionConfigPath = path.join(root, "extension.js");
const extensionSource = fs.readFileSync(extensionConfigPath, "utf8");
assert.match(extensionSource, /registerCommand\("ylang\.debugCurrentFile", debugCurrentFile\)/,
  "debug command must be registered in activate()");
assert.match(extensionSource, /terminal\.sendText\(/,
  "debug command should run the compiler inside the user's normal integrated shell");
assert.match(extensionSource, /quotePosixShellArgument\(sourcePath\)/,
  "debug command must quote paths safely when launching the compiler");
assert.match(extensionSource, /registerSignatureHelpProvider/,
  "YLang signature help provider must be registered");
assert.match(extensionSource, /const FS_API = \[/,
  "the VS Code extension must expose the built-in filesystem API");
assert.match(extensionSource, /const TERMINAL_API = \[/,
  "the VS Code extension must expose the built-in terminal API");
assert.match(extensionSource, /terminal\.read_int\(prompt\?\)/,
  "terminal input signature help must document the optional prompt");
assert.match(extensionSource, /registerCompletionItemProvider/,
  "YLang completion provider must be registered");
assert.doesNotMatch(extensionSource, /shellPath:\s*compiler/,
  "the compiler is a command, not an interactive terminal shell");

console.log("VS Code YLang extension manifest tests passed");
