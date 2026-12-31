// Which names Vue's own type check (vue-tsc) compares with a declaration: a misspelt one fails there, so the name may
// stand where it is used. Read from the syntax tree of ESLint, oxlint or Babel. A declaration counts only when every
// name in it can be seen in the same script. What was tried: ../README.md.
export const EMITS_MACRO = "defineEmits";
const TS_LANGS = Object.freeze(new Set(["ts", "tsx"]));
const STRING_NODES = Object.freeze(new Set(["Literal", "StringLiteral"]));
const PROPERTIES = Object.freeze(new Set(["Property", "ObjectProperty", "ObjectMethod"]));
const Kind = Object.freeze({
  ARRAY: "ArrayExpression",
  OBJECT: "ObjectExpression",
  EXPORT: "ExportNamedDeclaration",
  INTERFACE: "TSInterfaceDeclaration",
  ALIAS: "TSTypeAliasDeclaration",
  REFERENCE: "TSTypeReference",
  LITERAL_TYPE: "TSLiteralType",
  UNION: "TSUnionType",
  INTERSECTION: "TSIntersectionType",
  FUNCTION_TYPE: "TSFunctionType",
  TYPE_LITERAL: "TSTypeLiteral",
  CALL_SIGNATURE: "TSCallSignatureDeclaration",
});
const NAMED_MEMBERS = Object.freeze(new Set(["TSPropertySignature", "TSMethodSignature"]));

export const isTypeChecked = (lang) => TS_LANGS.has(lang);
export const isPlainString = (node) => STRING_NODES.has(node?.type) && typeof node.value === "string";

const filledEvery = (list, test) => list.length > 0 && list.every(test);

/** `["clear"]` or `{ clear: null }`, with every name written there. */
export function listsNames(node) {
  if (node?.type === Kind.ARRAY) return filledEvery(node.elements, isPlainString);
  return node?.type === Kind.OBJECT && filledEvery(node.properties, (property) => PROPERTIES.has(property.type) && !property.computed);
}

// The one type of that name in the script; undefined for an imported or global one, or one written in parts.
function typeNamed(name, body) {
  const declarations = body.map((node) => (node.type === Kind.EXPORT ? node.declaration : node));
  const found = declarations.filter((node) => (node?.type === Kind.INTERFACE || node?.type === Kind.ALIAS) && node.id.name === name);
  if (found.length !== 1 || found[0].extends?.length) return undefined;
  return found[0].typeAnnotation ?? { type: Kind.TYPE_LITERAL, members: found[0].body.body };
}

// Applies a test to a type, or to what the name of a type in this script stands for. `seen` ends a type that names itself.
function resolved(type, body, seen, test) {
  if (type?.type !== Kind.REFERENCE) return !!type && test(type, seen);
  const { name } = type.typeName;
  if (!name || seen.includes(name)) return false;
  return resolved(typeNamed(name, body), body, [...seen, name], test);
}

const isNameType = (type, body, seen = []) => resolved(type, body, seen, (found, names) => {
  if (found.type === Kind.UNION) return found.types.every((one) => isNameType(one, body, names));
  return found.type === Kind.LITERAL_TYPE && isPlainString(found.literal);
});

function takesNames(signature, body) {
  const [event] = signature.params ?? signature.parameters;
  return isNameType(event?.typeAnnotation?.typeAnnotation, body);
}

const isEventsType = (type, body, seen = []) => resolved(type, body, seen, (found, names) => {
  if (found.type === Kind.INTERSECTION) return found.types.every((one) => isEventsType(one, body, names));
  if (found.type === Kind.FUNCTION_TYPE) return takesNames(found, body);
  return found.type === Kind.TYPE_LITERAL && filledEvery(found.members, (member) =>
    (member.type === Kind.CALL_SIGNATURE ? takesNames(member, body) : NAMED_MEMBERS.has(member.type) && !member.computed));
});

/** Whether a `defineEmits` call names its events, in a type or a value; `body` is the script it stands in. */
export function declaresEvents(call, body) {
  const [type] = (call.typeArguments ?? call.typeParameters)?.params ?? [];
  return type ? isEventsType(type, body) : listsNames(call.arguments[0]);
}
