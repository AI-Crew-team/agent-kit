// The emit functions a template may call with the plain name of an event, read from the script of the component.
import { declaresEvents, EMITS_MACRO, isTypeChecked, listsNames } from "./declared-names.mjs";

const SCRIPT_OPTIONS = Object.freeze({ sourceType: "module", plugins: ["typescript"] });
const TSX_OPTIONS = Object.freeze({ sourceType: "module", plugins: ["typescript", "jsx"] });
const TSX = "tsx";
const MODEL_MACRO = "defineModel";
const COMPONENT_FUNCTION = "defineComponent";
const EMITS_OPTION = "emits";
const INSTANCE_EMIT = "$emit";
const CONST_KIND = "const";
const NO_NAMES = Object.freeze([]);
const Js = Object.freeze({
  CALL: "CallExpression",
  EXPORT_DEFAULT: "ExportDefaultDeclaration",
  EXPRESSION_STATEMENT: "ExpressionStatement",
  IDENTIFIER: "Identifier",
  IMPORT: "ImportDeclaration",
  OBJECT: "ObjectExpression",
  VARIABLE: "VariableDeclaration",
});

const calledName = (node) => (node?.type === Js.CALL && node.callee.type === Js.IDENTIFIER ? node.callee.name : undefined);

const importedNames = (body) =>
  body.filter((node) => node.type === Js.IMPORT).flatMap((node) => node.specifiers.map((one) => one.local.name));

// The calls that are statements or fill a variable at the top of the script; `name` is the constant that holds the result.
const topCalls = (body) => body.flatMap((node) => {
  if (node.type === Js.EXPRESSION_STATEMENT) return [{ call: node.expression }];
  if (node.type !== Js.VARIABLE) return [];
  return node.declarations.map((one) => ({ call: one.init, name: node.kind === CONST_KIND ? one.id.name : undefined }));
});

function setupEmits(body) {
  const imported = new Set(importedNames(body));
  const calls = topCalls(body).filter(({ call }) => !imported.has(calledName(call)));
  const events = calls.filter(({ call }) => calledName(call) === EMITS_MACRO);
  const declared = events.filter(({ call }) => declaresEvents(call, body));
  const names = declared.flatMap(({ name }) => name ?? []);
  // `$emit` takes the events and the models of the component; without any it takes every name
  const some = declared.length > 0 || calls.some(({ call }) => calledName(call) === MODEL_MACRO);
  return some && declared.length === events.length ? [...names, INSTANCE_EMIT] : names;
}

// The `emits` of `export default { }` or `export default defineComponent({ })`.
function optionEmits(body) {
  const exported = body.find((node) => node.type === Js.EXPORT_DEFAULT)?.declaration;
  const options = calledName(exported) === COMPONENT_FUNCTION ? exported.arguments[0] : exported;
  if (options?.type !== Js.OBJECT) return NO_NAMES;
  const emits = options.properties.find((property) => property.key?.name === EMITS_OPTION && !property.computed);
  return listsNames(emits?.value) ? [INSTANCE_EMIT] : NO_NAMES;
}

/** The functions whose first argument, the name of an event, vue-tsc compares with the component's declaration. */
export function checkedEmits(compiler, { script, scriptSetup }) {
  const block = scriptSetup ?? script;
  if (!block || !isTypeChecked(block.lang)) return new Set();
  let body;
  try {
    ({ body } = compiler.babelParse(block.content, block.lang === TSX ? TSX_OPTIONS : SCRIPT_OPTIONS).program);
  } catch {
    // the linter reports a script that does not parse; here it lets nothing through
    return new Set();
  }
  return new Set(scriptSetup ? setupEmits(body) : optionEmits(body));
}
