// ESLint rule: a value written in code must be a named constant (house rule: no hard-coded values, no magic numbers).
// Allowed where it stands: 0, 1, -1, "", true/false/null, a string with whitespace (text a person reads), template
// text with whitespace, import and export sources, directives, non-computed property keys, and `typeof x === "<type>"`.
// Everything else (numbers, single-token strings such as keys, file names, statuses, flags, and regex literals)
// may appear only inside a const whose name starts with a capital (UPPER_CASE value or PascalCase frozen enum).
// A constant named after its own value (`const N_10 = 10`) is reported too.

const ALLOWED_NUMBERS = new Set([0, 1, -1]);
const CONSTANT_NAME = /^[A-Z][A-Za-z0-9_]*$/;
const WHITESPACE = /\s/;
const EQUALITY = /^[!=]==?$/;
const MESSAGE_ID = "literal";
const MESSAGE_NAMED_BY_VALUE = "namedByValue";
const NAME_VALUE_JOIN = "_";
const RULE_TYPE = "suggestion";
const CONST_KIND = "const";
const TYPEOF = "typeof";
const MINUS = "-";
const TEMPLATE_GAP = "${…}";
const BACKTICK = "`";
const TypeOf = Object.freeze({ BIGINT: "bigint", BOOLEAN: "boolean", NUMBER: "number", STRING: "string" });

const Node = Object.freeze({
  ARROW: "ArrowFunctionExpression",
  BINARY: "BinaryExpression",
  EXPORT_ALL: "ExportAllDeclaration",
  EXPORT_NAMED: "ExportNamedDeclaration",
  EXPRESSION_STATEMENT: "ExpressionStatement",
  FUNCTION_DECLARATION: "FunctionDeclaration",
  FUNCTION_EXPRESSION: "FunctionExpression",
  IDENTIFIER: "Identifier",
  LITERAL: "Literal",
  IMPORT_DECLARATION: "ImportDeclaration",
  IMPORT_EXPRESSION: "ImportExpression",
  METHOD_DEFINITION: "MethodDefinition",
  PROPERTY: "Property",
  PROPERTY_DEFINITION: "PropertyDefinition",
  UNARY: "UnaryExpression",
  VARIABLE_DECLARATOR: "VariableDeclarator",
});
const FUNCTION_NODES = new Set([Node.FUNCTION_DECLARATION, Node.FUNCTION_EXPRESSION, Node.ARROW]);
const SOURCE_NODES = new Set([Node.IMPORT_DECLARATION, Node.EXPORT_NAMED, Node.EXPORT_ALL, Node.IMPORT_EXPRESSION]);
const KEY_NODES = new Set([Node.PROPERTY, Node.PROPERTY_DEFINITION, Node.METHOD_DEFINITION]);

function isNamedConstant(node) {
  for (let cur = node.parent; cur; cur = cur.parent) {
    if (cur.type === Node.VARIABLE_DECLARATOR) {
      return cur.parent.kind === CONST_KIND && cur.id.type === Node.IDENTIFIER && CONSTANT_NAME.test(cur.id.name);
    }
    if (FUNCTION_NODES.has(cur.type)) return false;
  }
  return false;
}

function isStructural(node) {
  const p = node.parent;
  if (!p) return false;
  if (SOURCE_NODES.has(p.type) && p.source === node) return true;
  if (p.type === Node.EXPRESSION_STATEMENT && p.directive) return true;
  if (KEY_NODES.has(p.type) && p.key === node && !p.computed) return true;
  if (p.type === Node.BINARY && EQUALITY.test(p.operator)) {
    const other = p.left === node ? p.right : p.left;
    if (other.type === Node.UNARY && other.operator === TYPEOF) return true;
  }
  return false;
}

// Text a person reads has whitespace and something besides it; a separator such as "\n" or " " is a value.
const isText = (s) => WHITESPACE.test(s) && s.trim() !== "";

function numberValue(node) {
  const p = node.parent;
  if (p && p.type === Node.UNARY && p.operator === MINUS && p.argument === node) return -node.value;
  return node.value;
}

function isPlainValue(node) {
  if (node.regex) return false;
  const v = node.value;
  if (v === null || typeof v === TypeOf.BOOLEAN) return true;
  if (typeof v === TypeOf.NUMBER || typeof v === TypeOf.BIGINT) return ALLOWED_NUMBERS.has(Number(numberValue(node)));
  if (typeof v === TypeOf.STRING) return v === "" || isText(v);
  return false;
}

export default {
  meta: {
    type: RULE_TYPE,
    docs: { description: "Values in code are named constants; no magic numbers or hard-coded strings." },
    schema: [],
    messages: {
      [MESSAGE_NAMED_BY_VALUE]: "Constant {{name}} is named after its value: name what the value means.",
      [MESSAGE_ID]: "Hard-coded value {{value}}: name it as an UPPER_CASE const (or a frozen PascalCase enum object) and use the name.",
    },
  },
  create(context) {
    const check = (node, value) => {
      if (isStructural(node) || isNamedConstant(node)) return;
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
        if (isPlainValue(node)) return;
        check(node, node.raw);
      },
      TemplateLiteral(node) {
        const parts = node.quasis.map((q) => q.value.cooked ?? "");
        if (parts.join("") === "" || parts.some(isText)) return;
        check(node, BACKTICK + node.quasis.map((q) => q.value.raw).join(TEMPLATE_GAP) + BACKTICK);
      },
    };
  },
};
