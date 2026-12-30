// The hard-coded value check for Swift, on the token tree of swift-lexer.mjs. What it allows: ../README.md.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { CannotRun, fill } from "../settings.mjs";
import { namedAfter } from "./named.mjs";
import { isValue, Kind, lex, SwiftError } from "./swift-lexer.mjs";

const ENCODING = "utf-8";
// how far ahead of a token its partner stands: `: value`, `= - value`
const SECOND = 2;
const CRLF = /\r\n/g;
const NEWLINE = "\n";
const EMPTY = "";
const UNDERSCORES = /_/g;
const WHITESPACE = /\s/;
const ALLOWED_NUMBERS = Object.freeze(new Set([0, 1]));
const NAMED_BY_VALUE = "named-by-value:";
const BRACE = "{";
const PAREN = "(";
const COMMA = ",";
const SEMICOLON = ";";
const COLON = ":";
const DOT = ".";
const EQUALS = "=";
const MINUS = "-";
const AT = "@";
const LET = "let";
const CASE = "case";
const ENUM = "enum";
const STATIC = "static";
const LOCALIZED = "localized";
const TITLED = Object.freeze(new Set(["@Test", "@Suite"]));
// Swift requires a literal in these
const LITERAL_ONLY = Object.freeze(new Set([
  "@available", "@objc", "#available", "#unavailable", "@backDeployed", "@_cdecl", "@_silgen_name", "#externalMacro",
  "#warning", "#error",
]));
// and in these, on the line of a compile condition
const CONDITION_CALLS = Object.freeze(new Set(["swift", "compiler", "canImport"]));
const CONDITIONS = Object.freeze(new Set(["#if", "#elseif"]));
// the comments before the first code, and the header lines in them that mark a generated file
const HEADER = /^(?:\s|\/\/[^\n]*|\/\*[\s\S]*?\*\/)*/;
const GENERATED = /^[ \t]*\/\/ (?:@generated(?![\p{L}\p{N}_-])|Code generated .* DO NOT EDIT\.$)/mu;
const STRING_CALL = "String";
const LOCALIZED_CALL = "NSLocalizedString";
const MODIFIERS = Object.freeze(new Set([
  STATIC, "public", "private", "internal", "fileprivate", "open", "package", "nonisolated", "lazy", "final", "dynamic",
]));
// a `let` after one of these binds in a condition or a pattern, it declares nothing
const BINDS = Object.freeze(new Set(["if", "guard", "while", "for", CASE, COMMA, "&&", "||"]));
// words that end the search for the `enum` before a body
const OTHER_HEADS = Object.freeze(new Set([
  CASE, "func", "var", LET, "struct", "class", "actor", "extension", "protocol", "switch", SEMICOLON, EQUALS,
]));
const JOINING_WORDS = Object.freeze(new Set(["as", "is"]));
const MESSAGES = Object.freeze({
  VALUE: "hard-coded value {value}: name it as a static let, or for text a person reads use an i18n key",
  NAMED: "constant {name} is named after its value: name what the value means",
  UNREADABLE: "{file}:{line}: {reason}",
  BAD_FILE: "{file}: {reason}",
});

const isLiteral = (token) => token.kind === Kind.NUMBER || token.kind === Kind.STRING || token.kind === Kind.REGEX;
const is = (token, text) => !!token && token.kind !== Kind.STRING && token.text === text;
const numberOf = (token) => Number(token.text.replace(UNDERSCORES, EMPTY));
const isGroup = (token, open) => token?.kind === Kind.GROUP && token.text === open;

// every literal under a token may stand, closure bodies excepted
function allowDeep(allowed, token) {
  if (isLiteral(token)) allowed.add(token);
  if (token.kind === Kind.STRING) token.codes.flat().forEach((inner) => allowDeep(allowed, inner));
  if (token.kind === Kind.GROUP && token.text !== BRACE) token.items.forEach((inner) => allowDeep(allowed, inner));
}

// does the line that `next` begins go on with the expression that `previous` ends?
function continues(previous, next) {
  if (previous.kind === Kind.OPERATOR && !previous.postfix) return true;
  if (previous.kind === Kind.PUNCTUATION) return true;
  // a leading dot goes on with a member chain, a leading colon with a ternary
  if (is(next, DOT) || is(next, COLON)) return true;
  if (next.kind === Kind.OPERATOR) return next.spaceAfter;
  return next.kind === Kind.WORD && JOINING_WORDS.has(next.text);
}

const endsStatement = (items, at, from) => {
  const token = items[at];
  return !token || is(token, SEMICOLON) || (at > from && token.newline && !continues(items[at - 1], token));
};

// where the declaration that begins before `at` starts, and whether it is static
function modifiersBefore(items, at) {
  let index = at - 1;
  let isStatic = false;
  for (; index >= 0; index -= 1) {
    const token = items[index];
    const before = items[index - 1];
    if (token.kind === Kind.WORD && (MODIFIERS.has(token.text) || token.text.startsWith(AT))) isStatic ||= token.text === STATIC;
    else if (!(isGroup(token, PAREN) && (MODIFIERS.has(before?.text) || before?.text.startsWith(AT)))) break;
  }
  return { index, isStatic };
}

// a `let` whose initialiser may hold values: a static one, or one at file scope
function declaresConstant(items, at, top) {
  const { index, isStatic } = modifiersBefore(items, at);
  if (isStatic) return true;
  if (!top) return false;
  const previous = items[index];
  if (!previous || is(previous, SEMICOLON) || isGroup(previous, BRACE)) return true;
  return items[index + 1].newline && !(previous.kind !== Kind.STRING && BINDS.has(previous.text));
}

// the number an initialiser is: `10`, `-10` or `Int(10)`
function integerIn(expression) {
  const [first, second] = expression;
  if (expression.length === 1 && first.kind === Kind.NUMBER) return numberOf(first);
  if (expression.length === 1 && isGroup(first, PAREN)) return integerIn(first.items);
  if (expression.length > 1 && (is(first, MINUS) || (first.kind === Kind.WORD && isGroup(second, PAREN)))) return integerIn(expression.slice(1));
  return undefined;
}

function split(items) {
  const parts = [[]];
  for (const token of items) {
    if (is(token, COMMA)) parts.push([]);
    else parts.at(-1).push(token);
  }
  return parts;
}

function checkNames(pattern, expression, report) {
  if (isGroup(pattern, PAREN) && expression.length === 1 && isGroup(expression[0], PAREN)) {
    const values = split(expression[0].items);
    split(pattern.items).forEach(([name], index) => name && values[index]?.length && checkNames(name, values[index], report));
    return;
  }
  const value = integerIn(expression);
  if (value !== undefined && pattern.kind === Kind.WORD && namedAfter(pattern.text, value)) report(pattern);
}

// marks the initialisers of the bindings of the `let` at `at`
function allowBindings(items, at, allowed, report) {
  let index = at + 1;
  while (items[index]) {
    const pattern = items[index];
    let equals = index;
    while (!endsStatement(items, equals, index) && !is(items[equals], EQUALS)) equals += 1;
    if (!is(items[equals], EQUALS)) return;
    const from = equals + 1;
    let end = from;
    const nextBinding = () => is(items[end], COMMA) && (is(items[end + SECOND], COLON) || is(items[end + SECOND], EQUALS));
    while (!endsStatement(items, end, from) && !nextBinding()) end += 1;
    const expression = items.slice(from, end);
    expression.forEach((token) => allowDeep(allowed, token));
    if (expression.length) checkNames(pattern, expression, report);
    if (!nextBinding()) return;
    index = end + 1;
  }
}

// the raw values of the cases of an enum body
function allowRawValues(items, at, allowed) {
  for (let index = at + 1; !endsStatement(items, index, at + 1); index += 1) {
    if (!is(items[index], EQUALS)) continue;
    const value = is(items[index + 1], MINUS) ? items[index + SECOND] : items[index + 1];
    if (value && isLiteral(value)) allowed.add(value);
  }
}

function isEnumBody(items, at) {
  for (let index = at - 1; index >= 0; index -= 1) {
    const token = items[index];
    if (is(token, ENUM)) return true;
    if (isGroup(token, BRACE) || OTHER_HEADS.has(token.text)) return false;
  }
  return false;
}

const onlyArgument = (items, at) => items[at + 1] === undefined || is(items[at + 1], COMMA);
const isKey = (token) => token?.kind === Kind.STRING && !token.codes.length && !WHITESPACE.test(token.value);

// does the line of the token at `at` begin a compile condition?
function onConditionLine(items, at) {
  let index = at;
  while (index > 0 && !items[index].newline) index -= 1;
  return CONDITIONS.has(items[index].text);
}

// what a call or an attribute lets stand in its parentheses
function allowArguments(name, group, condition, allowed) {
  const [first, second, third] = group.items;
  if (TITLED.has(name) && first?.kind === Kind.STRING && onlyArgument(group.items, 0)) allowed.add(first);
  if (LITERAL_ONLY.has(name) || (condition && CONDITION_CALLS.has(name))) group.items.forEach((token) => allowDeep(allowed, token));
  if (name === LOCALIZED_CALL && isKey(first) && onlyArgument(group.items, 0)) allowed.add(first);
  if (name === STRING_CALL && is(first, LOCALIZED) && is(second, COLON) && isKey(third) && onlyArgument(group.items, group.items.indexOf(third))) {
    allowed.add(third);
  }
}

function mark(items, { top, enumBody, condition = false }, allowed, report) {
  items.forEach((token, at) => {
    const next = items[at + 1];
    const inCondition = condition || onConditionLine(items, at);
    if (token.kind === Kind.WORD) {
      if (token.text === LET && declaresConstant(items, at, top)) allowBindings(items, at, allowed, report);
      if (token.text === CASE && enumBody) allowRawValues(items, at, allowed);
      if (isGroup(next, PAREN)) allowArguments(token.text, next, inCondition, allowed);
    }
    if (token.kind === Kind.GROUP) {
      const body = token.text === BRACE;
      mark(token.items, { top: false, enumBody: body && isEnumBody(items, at), condition: !body && inCondition }, allowed, report);
    }
    if (token.kind === Kind.STRING) token.codes.forEach((code) => mark(code, { top: false, enumBody: false }, allowed, report));
  });
}

// the key of a literal that may not stand in place
function keyOf(token, text) {
  if (token.kind === Kind.NUMBER) return ALLOWED_NUMBERS.has(numberOf(token)) ? undefined : token.text;
  if (token.kind === Kind.REGEX) return token.text;
  const { value } = token;
  if (value === EMPTY || (!text && value.trim() !== EMPTY && WHITESPACE.test(value))) return undefined;
  return JSON.stringify(token.text);
}

function findingsIn(source, text) {
  if (GENERATED.test(HEADER.exec(source)[0])) return [];
  const tree = lex(source);
  const allowed = new Set();
  const found = [];
  mark(tree, { top: true, enumBody: false }, allowed, ({ line, text: name }) => {
    found.push({ line, key: NAMED_BY_VALUE + name, message: fill(MESSAGES.NAMED, { name }) });
  });
  const visit = (token) => {
    if (token.kind === Kind.GROUP) token.items.forEach(visit);
    if (token.kind === Kind.STRING) token.codes.flat().forEach(visit);
    if (!isLiteral(token) || allowed.has(token)) return;
    const key = keyOf(token, text);
    if (key !== undefined) found.push({ line: token.line, key, message: fill(MESSAGES.VALUE, { value: key }) });
  };
  tree.forEach(visit);
  return found.sort((a, b) => a.line - b.line);
}

function read(root, file) {
  try {
    const bytes = readFileSync(join(root, file));
    // the decoder drops a byte order mark
    return new TextDecoder(ENCODING, { fatal: true }).decode(bytes).replace(CRLF, NEWLINE);
  } catch (error) {
    throw new CannotRun(fill(MESSAGES.BAD_FILE, { file, reason: error.message }));
  }
}

/** The findings in the Swift files (paths relative to root): { file, line, key, message }. */
export function scanSwift(root, files, { text }) {
  return files.flatMap((file) => {
    const source = read(root, file);
    try {
      return findingsIn(source, text).map((finding) => ({ file, ...finding }));
    } catch (error) {
      const line = error instanceof SwiftError ? error.line : undefined;
      // a file nested too deep for the scanner is one it cannot read, not one without findings
      if (line === undefined) throw new CannotRun(fill(MESSAGES.BAD_FILE, { file, reason: error.message }));
      throw new CannotRun(fill(MESSAGES.UNREADABLE, { file, line, reason: error.message }));
    }
  });
}
