// Checks Vue templates for logic in conditions, and for text and values written in place. See ../README.md.
//   node template-check.mjs [--json] FILE_OR_DIR...      no path: the current folder
// Exit codes: 0 clean, 1 findings, 2 cannot run (no Vue compiler, a file that does not parse).
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { DEPENDENCY_DIR, trackedIn } from "../files.mjs";
import { canonicalString, fill, Need } from "../settings.mjs";
import { checkedEmits } from "./checked-emits.mjs";
import { isPlainString } from "./declared-names.mjs";

const EXIT_CLEAN = 0;
const EXIT_FINDINGS = 1;
const EXIT_CANNOT = 2;
const ARGS_START = 2;
const JSON_FLAG = "--json";
const FLAG_PREFIX = "-";
const CURRENT_DIR = ".";
const HIDDEN_PREFIX = ".";
const OUTPUT_DIR = "dist";
const GIT_DIR = ".git";
const VUE_SUFFIX = ".vue";
const PACKAGE_JSON = "package.json";
const COMPILERS = Object.freeze(["vue/compiler-sfc", "@vue/compiler-sfc"]);
const HTML_LANG = "html";
const TEMPLATE_OPEN = "<template>";
const TEMPLATE_CLOSE = "</template>";
const ENCODING = "utf8";
const EMPTY_SFC_ERROR = "At least one <template>";
const CHECK_ID = "vue-template";
const NEWLINE = "\n";
const LIST_JOIN = ", ";
const LABEL_JOIN = ": ";
const Failure = Object.freeze({
  EXPRESSION: "cannot parse the expression \"{source}\": {reason}",
  FOR: "cannot parse v-for=\"{source}\"",
  OLD_COMPILER: "this Vue compiler is not supported (Vue 3 is needed)",
  LANGUAGE: "cannot check a template in {lang}, only HTML",
  NO_SOURCE: "template src not found: {src}",
  NO_TREE: "this Vue compiler gives no template tree",
  UNUSABLE_COMPILER: "the Vue compiler at {path} has no parse or no babelParse",
  NO_COMPILER: "no Vue 3 compiler found ({names}); install the project's packages",
  OPTION: "unknown option",
});
const FINDING_LINE = "{file}:{line} {kind}: {message}";
const SKIPPED_LINE = "note: not read: {places}. Name a folder to have it read.";
const UNTRACKED_PLACE = "untracked files in {folder}";
const CANNOT_LINE = "template-check cannot run: {reason}";
const SPACE = " ";
const EMPTY = "";
const KEY_FIELD = "key";
const FIRST_GROUP = "$1";
const MINUS = "-";
const NOT = "!";
const PLUS = "+";
const KEY_JOIN = ":";
const OPEN_PAREN = "(";
const CLOSE_PAREN = "\n)";
const ARROW_TAIL = "\n) => 0";
const BABEL_OPTIONS = Object.freeze({ plugins: ["typescript"], tokens: true });
const WHITESPACE_RUN = /\s+/g;
const LEADING_SPACE = /^\s*/;
const WORDS = /[\p{L}\p{N}]+/gu;
const PLAIN_WORDS = new Set(["0", "1"]);
const FOR_PARTS = /^([\s\S]*?)\s+(?:in|of)\s+(\S[\s\S]*)$/;
const FOR_PARENS = /^\s*\(([\s\S]*)\)\s*$/;
const UPPER_LETTER = /[A-Z]/g;
const ALLOWED_NUMBERS = new Set([0, 1, -1]);
const KEY_FUNCTIONS = new Set(["t", "$t", "te", "tm", "rt"]);
const TEXT_ATTRIBUTES = new Set(["aria-label", "placeholder", "title", "alt", "label"]);
const CONDITION_DIRECTIVES = new Set(["if", "else-if", "show"]);
const TEXT_DIRECTIVES = new Set(["text", "html"]);
const TRANSLATE_DIRECTIVE = "t";
const STYLING_ATTRIBUTES = new Set(["class", "style"]);
const AND_OR_FIELD = "right";
const TYPE_FIELDS = new Set(["typeAnnotation", "typeParameters", "typeArguments", "returnType"]);

const Directive = Object.freeze({ BIND: "bind", FOR: "for", ON: "on", SLOT: "slot" });
const Kind = Object.freeze({ CONDITION: "condition", RAW_TEXT: "raw-text", RAW_ATTRIBUTE: "raw-attribute", LITERAL: "literal" });
const MESSAGES = Object.freeze({
  [Kind.CONDITION]: "Logic in a template condition; give it a name in the script:",
  [Kind.RAW_TEXT]: "Text written in the template; use an i18n key or a named constant:",
  [Kind.RAW_ATTRIBUTE]: "Text written in a text attribute; use an i18n key or a named constant:",
  [Kind.LITERAL]: "Value written in the template; name it in the script:",
});
// Node types of the Vue template AST.
const Template = Object.freeze({ ELEMENT: 1, TEXT: 2, INTERPOLATION: 5, ATTRIBUTE: 6, DIRECTIVE: 7 });
const Js = Object.freeze({
  BIGINT: "BigIntLiteral",
  BINARY: "BinaryExpression",
  ARRAY: "ArrayExpression",
  CALL: "CallExpression",
  CONDITIONAL: "ConditionalExpression",
  EXPRESSION_STATEMENT: "ExpressionStatement",
  IDENTIFIER: "Identifier",
  LOGICAL: "LogicalExpression",
  MEMBER: "MemberExpression",
  NON_NULL: "TSNonNullExpression",
  NUMBER: "NumericLiteral",
  OBJECT: "ObjectExpression",
  OBJECT_PROPERTY: "ObjectProperty",
  OPTIONAL_CALL: "OptionalCallExpression",
  OPTIONAL_MEMBER: "OptionalMemberExpression",
  PRIVATE_NAME: "PrivateName",
  STRING: "StringLiteral",
  TEMPLATE: "TemplateLiteral",
  THIS: "ThisExpression",
  UNARY: "UnaryExpression",
});
const CALLS = new Set([Js.CALL, Js.OPTIONAL_CALL]);
const MEMBERS = new Set([Js.MEMBER, Js.OPTIONAL_MEMBER]);
const NUMBERS = new Set([Js.NUMBER, Js.BIGINT]);

class CannotRun extends Error {}

const hasText = (value) => (value.match(WORDS) ?? []).some((word) => !PLAIN_WORDS.has(word));
const collapse = (value) => value.replace(WHITESPACE_RUN, SPACE).trim();
const kebab = (name) => name.replace(UPPER_LETTER, (letter) => MINUS + letter.toLowerCase());
const isNode = (value) => !!value && typeof value.type === "string";

const isFixedString = (node) => node.type === Js.STRING || (node.type === Js.TEMPLATE && node.expressions.length === 0);

const childrenOf = (node) => Object.values(node).flat().filter(isNode);

// The fixed strings under a node, in source order.
function fixedStrings(node, found = []) {
  if (isFixedString(node)) found.push(node);
  else for (const child of childrenOf(node)) fixedStrings(child, found);
  return found.sort((a, b) => a.start - b.start);
}

const namesIn = (node) => [...(node.type === Js.IDENTIFIER ? [node.name] : []), ...childrenOf(node).flatMap(namesIn)];

// The names that the functions and variables written in an expression give a meaning of their own.
function ownNames(node) {
  const own = [...(node.params ?? []), node.id];
  return [...own.filter(isNode).flatMap(namesIn), ...childrenOf(node).flatMap(ownNames)];
}

const without = (names, gone) => new Set([...names].filter((name) => !gone.includes(name)));

/** The tokens joined, each fixed string as one word in one spelling. */
function respelled(code, tokens, strings) {
  const words = [];
  let done = 0;
  for (const token of tokens) {
    if (token.start < done) continue;
    const string = strings.find((node) => node.start === token.start);
    done = string ? string.end : token.end;
    const word = code.slice(token.start, done);
    words.push(string ? canonicalString(word) : word);
  }
  return words.join(SPACE);
}

/** The source of a node as a key holds it: fixed strings in one spelling. */
function keySource(parsed, node) {
  let text = EMPTY;
  let done = node.start;
  for (const string of parsed.strings) {
    if (string.start < done || string.end > node.end) continue;
    text += parsed.code.slice(done, string.start) + canonicalString(parsed.code.slice(string.start, string.end));
    done = string.end;
  }
  return collapse(text + parsed.code.slice(done, node.end));
}

/** The expression or statements of a piece of template code, with its tokens joined so that spacing does not matter. */
function parseCode(compiler, source, { open = OPEN_PAREN, close = CLOSE_PAREN, statements = false } = {}) {
  const attempts = statements ? [[open, close], [EMPTY, EMPTY]] : [[open, close]];
  let failure;
  for (const [head, tail] of attempts) {
    const code = head + source + tail;
    try {
      const file = compiler.babelParse(code, BABEL_OPTIONS);
      const inner = file.tokens.filter((token) => token.start >= head.length && token.end <= head.length + source.length);
      const strings = fixedStrings(file.program);
      const normalised = respelled(code, inner, strings);
      const [first] = file.program.body;
      const wrapped = head !== EMPTY && first.type === Js.EXPRESSION_STATEMENT;
      return { root: wrapped ? first.expression : file.program, code, normalised, strings };
    } catch (error) {
      failure = error;
    }
  }
  throw new CannotRun(fill(Failure.EXPRESSION, { source: collapse(source), reason: failure.message }));
}

const unwrap = (node) => (node.type === Js.NON_NULL ? unwrap(node.expression) : node);

function isPath(node) {
  const n = unwrap(node);
  if (n.type === Js.IDENTIFIER || n.type === Js.THIS) return true;
  if (!MEMBERS.has(n.type) || n.computed) return false;
  return (n.property.type === Js.IDENTIFIER || n.property.type === Js.PRIVATE_NAME) && isPath(n.object);
}

function calleeName(callee) {
  if (callee.type === Js.IDENTIFIER) return callee.name;
  return MEMBERS.has(callee.type) && !callee.computed ? callee.property.name : EMPTY;
}

const isKeyCall = (node, keys) => keys.has(calleeName(node.callee));
const isEmitCall = (node, emits) => CALLS.has(node.type) && node.callee.type === Js.IDENTIFIER && emits.has(node.callee.name);
function isPlainCondition(node, keys) {
  if (node.type === Js.UNARY) return node.operator === NOT && isPath(node.argument);
  if (!CALLS.has(node.type)) return isPath(node);
  return isPath(node.callee) && node.arguments.every((arg, at) => isPath(arg) || (at === 0 && isKeyCall(node, keys) && isFixedString(arg)));
}

/** The literals of an expression that need a name: not 0, 1, -1, "", i18n keys, declared events, object keys or types. */
function literals(node, allowed, found = [], negated = false) {
  const { keys, emits } = allowed;
  if (node.type === Js.STRING) {
    if (node.value !== EMPTY) found.push(node);
    return found;
  }
  if (NUMBERS.has(node.type)) {
    if (!ALLOWED_NUMBERS.has(Number(negated ? -node.value : node.value))) found.push(node);
    return found;
  }
  if (node.type === Js.TEMPLATE && node.quasis.some((quasi) => quasi.value.raw !== EMPTY)) found.push(node);
  const skipped = CALLS.has(node.type) && isKeyCall(node, keys) ? node.arguments[0] : null;
  const event = isEmitCall(node, emits) && isPlainString(node.arguments[0]) ? node.arguments[0] : null;
  const minus = node.type === Js.UNARY && node.operator === MINUS;
  for (const [field, value] of Object.entries(node)) {
    if (TYPE_FIELDS.has(field)) continue;
    if (field === KEY_FIELD && node.type === Js.OBJECT_PROPERTY && !node.computed) continue;
    for (const child of Array.isArray(value) ? value : [value]) {
      if (!isNode(child) || child === event) continue;
      if (child === skipped && isKey(child)) keyExpressions(child).forEach((test) => literals(test, allowed, found));
      else literals(child, allowed, found, minus);
    }
  }
  return found;
}

// A key may be chosen by a ternary; then each branch is a key.
function isKey(node) {
  if (node.type === Js.CONDITIONAL) return isKey(node.consequent) && isKey(node.alternate);
  return isFixedString(node) || node.type === Js.TEMPLATE || isPath(node);
}

// What chooses between the keys, or is put into one, is no key itself.
function keyExpressions(node) {
  if (node.type === Js.CONDITIONAL) return [node.test, ...keyExpressions(node.consequent), ...keyExpressions(node.alternate)];
  if (node.type === Js.TEMPLATE) return node.expressions.flatMap(keyExpressions);
  return isFixedString(node) || isPath(node) ? [] : [node];
}

/** The strings that are what a `:class` or `:style` gets: they name styles, as in a static `class`. */
function stylingStrings(node, found = new Set()) {
  if (!node) return found;
  const visit = (child) => stylingStrings(child, found);
  if (node.type === Js.STRING) found.add(node);
  else if (node.type === Js.TEMPLATE) {
    found.add(node);
    node.expressions.forEach(visit);
  } else if (node.type === Js.CONDITIONAL) {
    visit(node.consequent);
    visit(node.alternate);
  } else if (node.type === Js.LOGICAL) visit(node[AND_OR_FIELD]);
  else if (node.type === Js.ARRAY) node.elements.forEach(visit);
  else if (node.type === Js.OBJECT) node.properties.forEach((property) => visit(property.value));
  return found;
}

/** The literals whose text ends up on screen when the expression is shown. */
function shownText(node, found = []) {
  if (node.type === Js.STRING) {
    if (hasText(node.value)) found.push(node);
  } else if (node.type === Js.TEMPLATE) {
    if (node.quasis.some((quasi) => hasText(quasi.value.cooked ?? EMPTY))) found.push(node);
    for (const part of node.expressions) shownText(part, found);
  } else if (node.type === Js.CONDITIONAL) {
    shownText(node.consequent, found);
    shownText(node.alternate, found);
  } else if (node.type === Js.LOGICAL || (node.type === Js.BINARY && node.operator === PLUS)) {
    shownText(node.left, found);
    shownText(node.right, found);
  }
  return found;
}

function templateChecker(compiler, file, keys, declaredEmits) {
  const findings = [];
  // The emit functions that keep their meaning in the element being read: a loop or a slot may take the name.
  let emits = declaredEmits;
  const add = (kind, loc, subject, keyParts = [subject]) => {
    const lead = loc.source.match(LEADING_SPACE)[0];
    findings.push({
      check: CHECK_ID,
      kind,
      key: [kind, ...keyParts].join(KEY_JOIN),
      file,
      line: loc.start.line + lead.split(NEWLINE).length - 1,
      message: [MESSAGES[kind], subject].join(SPACE),
    });
  };
  const written = (parsed, node) => collapse(parsed.code.slice(node.start, node.end));

  // shownAs: the kind to report for literals whose text is shown; other literals are Kind.LITERAL.
  const values = (parsed, loc, shownAs, styling = new Set()) => {
    const shown = new Set(shownAs ? shownText(parsed.root) : []);
    const allowed = { keys, emits: without(emits, ownNames(parsed.root)) };
    for (const node of new Set([...shown, ...literals(parsed.root, allowed)])) {
      if (styling.has(node)) continue;
      const value = written(parsed, node);
      add(shown.has(node) ? shownAs : Kind.LITERAL, loc, value, [parsed.normalised, keySource(parsed, node)]);
    }
  };

  const directive = (prop) => {
    const { name, arg, exp, loc } = prop;
    if (arg && !arg.isStatic) values(parseCode(compiler, arg.content), loc);
    if (!exp || name === TRANSLATE_DIRECTIVE) return;
    const source = exp.content;
    if (name === Directive.FOR) {
      const parts = source.match(FOR_PARTS);
      if (!parts) throw new CannotRun(fill(Failure.FOR, { source: collapse(source) }));
      const aliases = parts[1].replace(FOR_PARENS, FIRST_GROUP);
      values(parseCode(compiler, aliases, { close: ARROW_TAIL }), loc);
      values(parseCode(compiler, parts.at(-1)), loc);
    } else if (name === Directive.SLOT) {
      values(parseCode(compiler, source, { close: ARROW_TAIL }), loc);
    } else if (name === Directive.ON) {
      values(parseCode(compiler, source, { statements: true }), loc);
    } else {
      const parsed = parseCode(compiler, source);
      if (CONDITION_DIRECTIVES.has(name)) {
        if (!isPlainCondition(parsed.root, keys)) add(Kind.CONDITION, loc, collapse(source), [parsed.normalised]);
        return;
      }
      const textAttribute = name === Directive.BIND && arg?.isStatic && TEXT_ATTRIBUTES.has(kebab(arg.content));
      let shownAs;
      if (textAttribute) shownAs = Kind.RAW_ATTRIBUTE;
      else if (TEXT_DIRECTIVES.has(name)) shownAs = Kind.RAW_TEXT;
      const styled = name === Directive.BIND && arg?.isStatic && STYLING_ATTRIBUTES.has(arg.content);
      values(parsed, loc, shownAs, styled ? stylingStrings(parsed.root) : undefined);
    }
  };

  const attribute = (prop) => {
    const value = prop.value?.content ?? EMPTY;
    if (!TEXT_ATTRIBUTES.has(prop.name) || !hasText(value)) return;
    add(Kind.RAW_ATTRIBUTE, prop.loc, collapse(value), [prop.name, collapse(value)]);
  };

  // The names that `v-for` and `v-slot` of an element define for it and what is in it.
  const scopeNames = (node) => node.props.flatMap((prop) => {
    if (prop.type !== Template.DIRECTIVE || !prop.exp) return [];
    let source;
    if (prop.name === Directive.SLOT) source = prop.exp.content;
    else if (prop.name === Directive.FOR) source = prop.exp.content.match(FOR_PARTS)?.[1].replace(FOR_PARENS, FIRST_GROUP);
    return source ? ownNames(parseCode(compiler, source, { close: ARROW_TAIL }).root) : [];
  });

  const walk = (node) => {
    const outside = emits;
    if (emits.size && node.type === Template.ELEMENT) emits = without(emits, scopeNames(node));
    if (node.type === Template.TEXT) {
      if (hasText(node.content)) add(Kind.RAW_TEXT, node.loc, collapse(node.content));
    } else if (node.type === Template.INTERPOLATION) {
      values(parseCode(compiler, node.content.content), node.loc, Kind.RAW_TEXT);
    } else if (node.type === Template.ELEMENT) {
      for (const prop of node.props) {
        if (prop.type === Template.DIRECTIVE) directive(prop);
        else if (prop.type === Template.ATTRIBUTE) attribute(prop);
      }
    }
    for (const child of node.children ?? []) {
      if (typeof child === "object") walk(child);
    }
    emits = outside;
  };

  return { walk, findings };
}

function descriptorOf(compiler, source, filename) {
  const { descriptor, errors } = compiler.parse(source, { filename });
  const real = errors.filter((error) => !error.message.startsWith(EMPTY_SFC_ERROR));
  if (real.length) throw new CannotRun(real.map((error) => error.message).join(NEWLINE));
  if (!descriptor) throw new CannotRun(Failure.OLD_COMPILER);
  return descriptor;
}

/** Findings for one .vue source. A `<template src>` is read relative to filename. Throws when it cannot check. */
export function checkTemplate(source, filename, compiler, { keyFunctions = KEY_FUNCTIONS } = {}) {
  const component = descriptorOf(compiler, source, filename);
  let { template } = component;
  let file = filename;
  if (!template) return [];
  if (template.lang && template.lang !== HTML_LANG) {
    throw new CannotRun(fill(Failure.LANGUAGE, { lang: template.lang }));
  }
  if (template.src) {
    file = join(dirname(filename), template.src);
    if (!existsSync(file)) throw new CannotRun(fill(Failure.NO_SOURCE, { src: template.src }));
    ({ template } = descriptorOf(compiler, [TEMPLATE_OPEN, readFileSync(file, ENCODING), TEMPLATE_CLOSE].join(EMPTY), file));
    if (!template) return [];
  }
  if (!template.ast) throw new CannotRun(Failure.NO_TREE);
  const checker = templateChecker(compiler, file, new Set(keyFunctions), checkedEmits(compiler, component));
  checker.walk(template.ast);
  return checker.findings;
}

export function compilerFor(file) {
  const require = createRequire(join(resolve(dirname(file)), PACKAGE_JSON));
  let unusable = "";
  for (const name of COMPILERS) {
    let found;
    try {
      found = require.resolve(name);
    } catch {
      continue;
    }
    const compiler = require(found);
    if (compiler.parse && compiler.babelParse) return compiler;
    unusable = found;
  }
  // one that is installed and cannot be used is a failure: installing is not what is missing
  if (unusable) throw new CannotRun(fill(Failure.UNUSABLE_COMPILER, { path: unusable }));
  throw Object.assign(new CannotRun(fill(Failure.NO_COMPILER, { names: COMPILERS.join(LIST_JOIN) })), { need: Need.VUE_COMPILER });
}

// The .vue files under a folder of output or a cache: `tracked` is what git holds, so a person may have written it.
function guardedFiles(folder) {
  const held = new Set(trackedIn(folder).map((file) => join(folder, file)));
  const files = readdirSync(folder, { recursive: true })
    .filter((file) => file.endsWith(VUE_SUFFIX) && !file.split(sep).includes(DEPENDENCY_DIR))
    .map((file) => join(folder, file));
  return { tracked: files.filter((file) => held.has(file)), untracked: files.filter((file) => !held.has(file)) };
}

// The .vue files under a folder. In dist and in dot folders only what git tracks is read. `skipped` gets what was left out.
function vueFiles(path, found, skipped) {
  for (const entry of readdirSync(path, { withFileTypes: true })) {
    const child = join(path, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === GIT_DIR) continue;
      if (entry.name === DEPENDENCY_DIR) skipped.push(child);
      else if (entry.name === OUTPUT_DIR || entry.name.startsWith(HIDDEN_PREFIX)) {
        const { tracked, untracked } = guardedFiles(child);
        found.push(...tracked);
        if (untracked.length) skipped.push(fill(UNTRACKED_PLACE, { folder: child }));
      } else vueFiles(child, found, skipped);
    } else if (entry.name.endsWith(VUE_SUFFIX)) {
      found.push(child);
    }
  }
  return found;
}

function main(args) {
  const findings = [];
  const problems = [];
  const files = new Set();
  const skipped = [];
  const paths = args.filter((arg) => arg !== JSON_FLAG);
  for (const path of paths.length ? paths : [CURRENT_DIR]) {
    try {
      if (path.startsWith(FLAG_PREFIX)) throw new CannotRun(Failure.OPTION);
      if (statSync(path).isDirectory()) vueFiles(path, [], skipped).forEach((file) => files.add(resolve(file)));
      else if (path.endsWith(VUE_SUFFIX)) files.add(resolve(path));
    } catch (error) {
      problems.push([path, error.message].join(LABEL_JOIN));
    }
  }
  for (const full of files) {
    const file = relative(process.cwd(), full);
    try {
      findings.push(...checkTemplate(readFileSync(full, ENCODING), file, compilerFor(full)));
    } catch (error) {
      problems.push([file, error.message].join(LABEL_JOIN));
    }
  }
  if (args.includes(JSON_FLAG)) console.log(JSON.stringify(findings));
  else for (const found of findings) console.log(fill(FINDING_LINE, found));
  if (skipped.length) console.error(fill(SKIPPED_LINE, { places: skipped.join(LIST_JOIN) }));
  for (const problem of problems) console.error(fill(CANNOT_LINE, { reason: problem }));
  if (problems.length) return EXIT_CANNOT;
  return findings.length ? EXIT_FINDINGS : EXIT_CLEAN;
}

const invoked = process.argv[1];
if (invoked && existsSync(invoked) && realpathSync(invoked) === fileURLToPath(import.meta.url)) {
  try {
    process.exitCode = main(process.argv.slice(ARGS_START));
  } catch (error) {
    console.error(fill(CANNOT_LINE, { reason: error.message }));
    process.exitCode = EXIT_CANNOT;
  }
}
