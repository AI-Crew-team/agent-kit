// ESLint rule (oxlint loads it through jsPlugins): a value written in code must be a named constant, and text a person
// reads comes from an i18n key or a named constant. What it fails on and what it leaves alone: ../README.md.
// Options: { text = true, keyFunctions = ["t", "$t", "te", "tm", "rt"] }.

import { readFileSync } from "node:fs";
import { declaresEvents, EMITS_MACRO, isPlainString, isTypeChecked } from "../vue/declared-names.mjs";

const ALLOWED_NUMBERS = new Set([0, 1, -1]);
const DEFAULT_KEY_FUNCTIONS = Object.freeze(["t", "$t", "te", "tm", "rt"]);
const CONSTANT_NAME = /^[A-Z][A-Za-z0-9_]*$/;
const WHITESPACE = /\s/;
const WHITESPACE_RUN = /\s+/g;
const LETTER_OR_DIGIT = /[\p{L}\p{N}]/u;
const EQUALITY = /^[!=]==?$/;
const SPACE = " ";
const MESSAGE_ID = "literal";
const MESSAGE_NAMED_BY_VALUE = "namedByValue";
const NAME_VALUE_JOIN = "_";
const RULE_TYPE = "suggestion";
const SCHEMA_OBJECT = "object";
const SCHEMA_ARRAY = "array";
const CONST_KIND = "const";
const TYPEOF = "typeof";
const MINUS = "-";
const TEMPLATE_GAP = "${…}";
const BACKTICK = "`";
const DESCRIPTION = "Values and text in code are named constants or i18n keys; no magic numbers or hard-coded strings.";
const NAMED_BY_VALUE_TEXT = "Constant {{name}} is named after its value: name what the value means.";
const LITERAL_TEXT =
  "Hard-coded value {{value}}: name it as an UPPER_CASE const (or a frozen PascalCase enum object), or for text a person reads use an i18n key.";
const TypeOf = Object.freeze({ BIGINT: "bigint", BOOLEAN: "boolean", NUMBER: "number", STRING: "string" });

// calls whose first argument is the path of a module
const MODULE_PATH_CALLS = new Set(["require", "vi.mock", "vi.doMock", "vi.importActual", "vi.importMock", "jest.mock"]);
const SNAPSHOT_MATCHERS = new Set(["toMatchInlineSnapshot", "toThrowErrorMatchingInlineSnapshot"]);
const URL_CLASS = "URL";
// Vue reads the name of the model from the source
const MODEL_MACRO = "defineModel";
const TEMPLATE_REF = "useTemplateRef";
const VUE = "vue";
const COMPONENT_FILE = /\.vue$/;
const ENCODING = "utf8";
const TAG = /<([A-Za-z][^\s/>]*)((?:"[^"]*"|'[^']*'|[^>"'])*)>/g;
const ATTRIBUTE = /([^\s=>"'/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+)))?/g;
const NOT_MARKUP = /<!--[\s\S]*?-->|<(script|style)\b[\s\S]*?<\/\1>/g;
const Sfc = Object.freeze({ SCRIPT: "script", SETUP: "setup", LANG: "lang", REF: "ref", TEMPLATE_OPEN: "<template", TEMPLATE_CLOSE: "</template>" });
const NAME_JOIN = ".";
const Meta = Object.freeze({ GLOB: "glob", URL: "url" });

const Node = Object.freeze({
  ARROW: "ArrowFunctionExpression",
  BINARY: "BinaryExpression",
  CALL: "CallExpression",
  CONDITIONAL: "ConditionalExpression",
  EXPORT_ALL: "ExportAllDeclaration",
  EXPORT_NAMED: "ExportNamedDeclaration",
  EXPRESSION_STATEMENT: "ExpressionStatement",
  FUNCTION_DECLARATION: "FunctionDeclaration",
  FUNCTION_EXPRESSION: "FunctionExpression",
  IDENTIFIER: "Identifier",
  LITERAL: "Literal",
  MEMBER: "MemberExpression",
  META_PROPERTY: "MetaProperty",
  NEW: "NewExpression",
  IMPORT_DECLARATION: "ImportDeclaration",
  IMPORT_SPECIFIER: "ImportSpecifier",
  IMPORT_EXPRESSION: "ImportExpression",
  JSX_ATTRIBUTE: "JSXAttribute",
  METHOD_DEFINITION: "MethodDefinition",
  PROPERTY: "Property",
  PROPERTY_DEFINITION: "PropertyDefinition",
  ACCESSOR_PROPERTY: "AccessorProperty",
  TAGGED_TEMPLATE: "TaggedTemplateExpression",
  UNARY: "UnaryExpression",
  VARIABLE_DECLARATOR: "VariableDeclarator",
  TS_ABSTRACT_ACCESSOR: "TSAbstractAccessorProperty",
  TS_ABSTRACT_METHOD: "TSAbstractMethodDefinition",
  TS_ABSTRACT_PROPERTY: "TSAbstractPropertyDefinition",
  TS_ENUM_MEMBER: "TSEnumMember",
  IMPORT_ATTRIBUTE: "ImportAttribute",
  TS_EXTERNAL_MODULE: "TSExternalModuleReference",
  TS_IMPORT_TYPE: "TSImportType",
  TS_LITERAL_TYPE: "TSLiteralType",
  TS_METHOD_SIGNATURE: "TSMethodSignature",
  TS_MODULE: "TSModuleDeclaration",
  TS_PROPERTY_SIGNATURE: "TSPropertySignature",
  TS_TEMPLATE_TYPE: "TSTemplateLiteralType",
});
const FUNCTION_NODES = new Set([Node.FUNCTION_DECLARATION, Node.FUNCTION_EXPRESSION, Node.ARROW]);
const SOURCE_NODES = new Set([Node.IMPORT_DECLARATION, Node.EXPORT_NAMED, Node.EXPORT_ALL, Node.IMPORT_EXPRESSION]);
const KEY_NODES = new Set([
  Node.PROPERTY,
  Node.PROPERTY_DEFINITION,
  Node.METHOD_DEFINITION,
  Node.ACCESSOR_PROPERTY,
  Node.TS_ABSTRACT_ACCESSOR,
  Node.TS_ABSTRACT_METHOD,
  Node.TS_ABSTRACT_PROPERTY,
  Node.TS_METHOD_SIGNATURE,
  Node.TS_PROPERTY_SIGNATURE,
]);
const TYPE_NODES = new Set([Node.TS_LITERAL_TYPE, Node.TS_TEMPLATE_TYPE, Node.TS_IMPORT_TYPE, Node.TS_ENUM_MEMBER]);

const TEXT_ATTRIBUTES = new Set(["aria-label", "placeholder", "title", "alt", "label"]);
const TEST_ROOTS = new Set(["describe", "it", "test", "suite"]);
// These take a table or a condition and return the function that takes the title.
const TEST_FACTORIES = new Set(["each", "for", "skipIf", "runIf"]);
const TEST_MODIFIERS = new Set([
  ...TEST_FACTORIES,
  "only",
  "skip",
  "todo",
  "concurrent",
  "sequential",
  "shuffle",
  "fails",
  "fixme",
  "describe",
  "step",
  "serial",
  "parallel",
]);

function isNamedConstant(node) {
  for (let cur = node.parent; cur; cur = cur.parent) {
    if (cur.type === Node.VARIABLE_DECLARATOR) {
      return cur.parent.kind === CONST_KIND && cur.id.type === Node.IDENTIFIER && CONSTANT_NAME.test(cur.id.name);
    }
    if (FUNCTION_NODES.has(cur.type)) return false;
  }
  return false;
}

function isTypePosition(node) {
  for (let child = node, cur = node.parent; cur; child = cur, cur = cur.parent) {
    if (TYPE_NODES.has(cur.type)) return true;
    if (cur.type === Node.TS_MODULE && cur.id === child) return true;
  }
  return false;
}

const propertyName = (member) => (member.computed ? "" : member.property.name);

function calleeName(callee) {
  if (callee.type === Node.IDENTIFIER) return callee.name;
  return callee.type === Node.MEMBER ? propertyName(callee) : "";
}

const isImportMeta = (node, name) =>
  node.type === Node.MEMBER && node.object.type === Node.META_PROPERTY && propertyName(node) === name;

function dottedName(callee) {
  if (callee.type === Node.IDENTIFIER) return callee.name;
  if (callee.type !== Node.MEMBER || callee.object.type !== Node.IDENTIFIER) return "";
  return [callee.object.name, propertyName(callee)].join(NAME_JOIN);
}

// A bundler, a test runner or a snapshot tool reads this from the source, so a constant in its place would break it.
function isReadFromSource(node) {
  const p = node.parent;
  if (p.type === Node.CALL && p.arguments[0] === node && MODULE_PATH_CALLS.has(dottedName(p.callee))) return true;
  if (p.type === Node.CALL && p.arguments.includes(node) && SNAPSHOT_MATCHERS.has(calleeName(p.callee))) return true;
  if (p.type === Node.NEW && p.arguments[0] === node && p.callee.name === URL_CLASS) {
    return !!p.arguments[1] && isImportMeta(p.arguments[1], Meta.URL);
  }
  if (p.type === Node.CALL && p.arguments[0] === node && p.callee.name === MODEL_MACRO) return true;
  for (let child = node, cur = p; cur && !FUNCTION_NODES.has(cur.type); child = cur, cur = cur.parent) {
    if (cur.type === Node.IMPORT_EXPRESSION && cur.options === child) return true;
    if (cur.type === Node.CALL && cur.callee !== child && isImportMeta(cur.callee, Meta.GLOB)) return true;
  }
  return false;
}

// The tags of a piece of a component: { name, attributes }, an attribute without a value as "".
const tagsIn = (markup) => [...markup.matchAll(TAG)].map(([, name, rest]) => ({
  name,
  attributes: new Map([...rest.matchAll(ATTRIBUTE)].map(([, key, ...values]) => [key, values.find((value) => value !== undefined) ?? ""])),
}));

const setupTag = (source) => tagsIn(source).find(({ name, attributes }) => name === Sfc.SCRIPT && attributes.has(Sfc.SETUP));

function hasStaticRef(source) {
  const markup = source.replace(NOT_MARKUP, "");
  const template = markup.slice(Math.max(markup.indexOf(Sfc.TEMPLATE_OPEN), 0), markup.lastIndexOf(Sfc.TEMPLATE_CLOSE) + 1);
  return tagsIn(template).some(({ attributes }) => attributes.get(Sfc.REF));
}

/** The whole source of a component. A linter may hand over its script alone; then the file is read. */
function componentSource(context) {
  if (!COMPONENT_FILE.test(context.filename)) return "";
  const { text } = context.sourceCode;
  if (setupTag(text)) return text;
  try {
    return readFileSync(context.filename, ENCODING);
  } catch {
    return "";
  }
}

// The one place that defines the name an identifier stands for; undefined for a global.
function definitionOf(context, identifier) {
  let scope = context.sourceCode.getScope(identifier);
  while (scope && !scope.set.has(identifier.name)) scope = scope.upper;
  const defs = scope?.set.get(identifier.name).defs ?? [];
  return defs.length === 1 ? defs[0].node : undefined;
}

const inFunction = (node) => !!node && (FUNCTION_NODES.has(node.type) || inFunction(node.parent));
const isNamedConst = (node) => node?.type === Node.VARIABLE_DECLARATOR && node.parent.kind === CONST_KIND && node.id.type === Node.IDENTIFIER;

function isDeclaredEmit(context, call) {
  const declared = definitionOf(context, call.callee);
  const macro = declared?.init;
  if (!isNamedConst(declared) || macro?.type !== Node.CALL || macro.callee.name !== EMITS_MACRO) return false;
  return !definitionOf(context, macro.callee) && declaresEvents(macro, context.sourceCode.ast.body);
}

// vue-tsc compares the name only in `const x = useTemplateRef("x")` at the top of the script, with no type given,
// and only when the template has a `ref="..."`; with none it takes any name.
function isCheckedTemplateRef(context, call, component) {
  if (call.callee.name !== TEMPLATE_REF || call.typeArguments || call.typeParameters) return false;
  const imported = definitionOf(context, call.callee);
  if (imported?.type !== Node.IMPORT_SPECIFIER || imported.imported.name !== TEMPLATE_REF || imported.parent.source.value !== VUE) return false;
  return isNamedConst(call.parent) && !inFunction(call.parent) && hasStaticRef(component());
}

// The name of an event or a template ref that Vue's type check compares with its declaration.
function isDeclaredName(context, node, component) {
  const call = node.parent;
  if (call?.type !== Node.CALL || call.arguments[0] !== node || !isPlainString(node) || call.callee.type !== Node.IDENTIFIER) return false;
  if (!isDeclaredEmit(context, call) && !isCheckedTemplateRef(context, call, component)) return false;
  return isTypeChecked(setupTag(component())?.attributes.get(Sfc.LANG));
}

function isKey(node, keyFunctions) {
  let cur = node;
  while (cur.parent && cur.parent.type === Node.CONDITIONAL && cur.parent.test !== cur) cur = cur.parent;
  const p = cur.parent;
  return !!p && p.type === Node.CALL && p.arguments[0] === cur && keyFunctions.has(calleeName(p.callee));
}

function isTestCallee(callee) {
  let cur = callee;
  if (cur.type === Node.CALL || cur.type === Node.TAGGED_TEMPLATE) {
    cur = cur.type === Node.CALL ? cur.callee : cur.tag;
    if (cur.type !== Node.MEMBER || !TEST_FACTORIES.has(propertyName(cur))) return false;
  } else if (cur.type === Node.MEMBER && TEST_FACTORIES.has(propertyName(cur))) {
    return false;
  }
  while (cur.type === Node.MEMBER) {
    if (!TEST_MODIFIERS.has(propertyName(cur))) return false;
    cur = cur.object;
  }
  return cur.type === Node.IDENTIFIER && TEST_ROOTS.has(cur.name);
}

function isTestTitle(node) {
  const p = node.parent;
  return p.type === Node.CALL && p.arguments[0] === node && isTestCallee(p.callee);
}

function isStructural(node) {
  const p = node.parent;
  if (!p) return false;
  if (SOURCE_NODES.has(p.type) && p.source === node) return true;
  if (p.type === Node.IMPORT_ATTRIBUTE || p.type === Node.TS_EXTERNAL_MODULE) return true;
  if (p.type === Node.EXPRESSION_STATEMENT && p.directive) return true;
  if (KEY_NODES.has(p.type) && p.key === node && !p.computed) return true;
  if (p.type === Node.JSX_ATTRIBUTE && !TEXT_ATTRIBUTES.has(p.name.name)) return true;
  if (p.type === Node.BINARY && EQUALITY.test(p.operator)) {
    const other = p.left === node ? p.right : p.left;
    if (other.type === Node.UNARY && other.operator === TYPEOF) return true;
  }
  return isTestTitle(node) || isTypePosition(node) || isReadFromSource(node);
}

// Text a person reads has whitespace and something besides it; a separator such as "\n" or " " is a value.
const isText = (s) => WHITESPACE.test(s) && s.trim() !== "";

function numberValue(node) {
  const p = node.parent;
  if (p && p.type === Node.UNARY && p.operator === MINUS && p.argument === node) return -node.value;
  return node.value;
}

function isPlainValue(node, text) {
  if (node.regex) return false;
  const v = node.value;
  if (v === null || typeof v === TypeOf.BOOLEAN) return true;
  if (typeof v === TypeOf.NUMBER || typeof v === TypeOf.BIGINT) return ALLOWED_NUMBERS.has(Number(numberValue(node)));
  if (typeof v === TypeOf.STRING) return v === "" || (!text && isText(v));
  return false;
}

export default {
  meta: {
    type: RULE_TYPE,
    docs: { description: DESCRIPTION },
    schema: [
      {
        type: SCHEMA_OBJECT,
        properties: {
          text: { type: TypeOf.BOOLEAN },
          keyFunctions: { type: SCHEMA_ARRAY, items: { type: TypeOf.STRING } },
        },
        additionalProperties: false,
      },
    ],
    messages: {
      [MESSAGE_NAMED_BY_VALUE]: NAMED_BY_VALUE_TEXT,
      [MESSAGE_ID]: LITERAL_TEXT,
    },
  },
  create(context) {
    const options = context.options[0] ?? {};
    const text = options.text ?? true;
    const keyFunctions = new Set(options.keyFunctions ?? DEFAULT_KEY_FUNCTIONS);
    let source;
    const component = () => (source ??= componentSource(context));
    const check = (node, value) => {
      if (isStructural(node) || isKey(node, keyFunctions) || isNamedConstant(node)) return;
      if (isDeclaredName(context, node, component)) return;
      context.report({ node, messageId: MESSAGE_ID, data: { value } });
    };
    return {
      VariableDeclarator(node) {
        const init = node.init;
        if (node.id.type !== Node.IDENTIFIER || !init || init.type !== Node.LITERAL || typeof init.value !== TypeOf.NUMBER) return;
        if (node.id.name.endsWith(NAME_VALUE_JOIN + Math.abs(init.value))) {
          context.report({ node, messageId: MESSAGE_NAMED_BY_VALUE, data: { name: node.id.name } });
        }
      },
      Literal(node) {
        if (isPlainValue(node, text)) return;
        check(node, node.raw);
      },
      TemplateLiteral(node) {
        const parts = node.quasis.map((q) => q.value.cooked ?? "");
        if (parts.join("") === "" || (!text && parts.some(isText))) return;
        check(node, BACKTICK + node.quasis.map((q) => q.value.raw).join(TEMPLATE_GAP) + BACKTICK);
      },
      JSXText(node) {
        if (!text || !LETTER_OR_DIGIT.test(node.value) || isNamedConstant(node)) return;
        const value = node.value.trim().replace(WHITESPACE_RUN, SPACE);
        context.report({ node, messageId: MESSAGE_ID, data: { value } });
      },
    };
  },
};
