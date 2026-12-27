// A picture of which changed files import which. Read from the text of the files, not from a build.

import { posix } from "node:path";
import { DOT, Kind, NEWLINE, SLASH, SPACE, Status, folderOf } from "./lib.mjs";
import { layerOf, shownText } from "./facts.mjs";
import { matcher } from "./config.mjs";

const MIN_NODES = 3;
const MAX_NODES = 16;
const TEST_LAYER = "Tests";

const SCRIPT_FILES = Object.freeze(["*.{js,jsx,mjs,cjs,ts,tsx,mts,cts,vue,svelte}"]);
const PYTHON_FILES = Object.freeze(["*.py"]);
const isScript = matcher(SCRIPT_FILES);
const isPython = matcher(PYTHON_FILES);
const SCRIPT_IMPORTS = /(?:\bfrom\s*|\bimport\s*\(?\s*|\brequire\s*\(\s*)["']([^"'\n]+)["']/g;
const PYTHON_IMPORTS = /^[ \t]*(?:from[ \t]+(\.*[\w.]*)[ \t]+import[ \t]+\(?([\w \t,]+)|import[ \t]+([\w., \t]+))/gm;
const COMMA = ",";
const LEADING_DOTS = /^\.*/;
const DOTS = /\./g;

const SCRIPT_ENDS = Object.freeze(["", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".mts", ".cts", ".vue", ".svelte", ".d.ts",
  "/index.ts", "/index.tsx", "/index.js", "/index.jsx", "/index.mjs", "/index.vue"]);
const COMPILED_END = /\.([mc]?)js(x?)$/;
const SOURCE_END = ".$1ts$2";
const PYTHON_ENDS = Object.freeze([".py", "/__init__.py"]);
const ROOT_ALIAS = /^[@~]\//;
const ROOTS = Object.freeze(["", "src/"]);

function scriptTargets(path, text) {
  return [...text.matchAll(SCRIPT_IMPORTS)].map(([, name]) => {
    const bases = name.startsWith(DOT) ? [posix.join(folderOf(path), name)] : ROOTS.map((root) => root + name.replace(ROOT_ALIAS, ""));
    return bases.flatMap((base) => [base, base.replace(COMPILED_END, SOURCE_END)]).flatMap((base) => SCRIPT_ENDS.map((end) => base + end));
  });
}

function pythonTargets(path, text) {
  const places = (module) => {
    const dots = LEADING_DOTS.exec(module)[0].length;
    const inner = module.slice(dots).replace(DOTS, SLASH);
    if (!dots) return [...ROOTS, folderOf(path) + SLASH].map((root) => root + inner);
    let folder = folderOf(path);
    for (let up = 1; up < dots; up++) folder = folderOf(folder);
    return [posix.join(folder, inner)];
  };
  const withEnds = (bases) => bases.flatMap((base) => PYTHON_ENDS.map((end) => base + end));
  const firstWord = (part) => part.trim().split(SPACE)[0];
  return [...text.matchAll(PYTHON_IMPORTS)].flatMap(([, from, names, modules]) => {
    if (modules) return modules.split(COMMA).map((module) => withEnds(places(firstWord(module))));
    const inside = names.split(COMMA).map(firstWord).filter(Boolean).map((name) => withEnds(places(from).map((base) => posix.join(base, name))));
    return [...inside, withEnds(places(from))];
  });
}

const targetsOf = (path, text) => (isScript(path) ? scriptTargets(path, text) : isPython(path) ? pythonTargets(path, text) : []);

export function importMap(files, headText, layers) {
  let nodes = files.filter((file) => file.kind !== Kind.NOISE && file.status !== Status.DELETED);
  if (nodes.length > MAX_NODES) nodes = nodes.filter((file) => file.kind !== Kind.TEST);
  if (nodes.length < MIN_NODES || nodes.length > MAX_NODES) return null;
  const known = new Map(nodes.map((file) => [file.path, file]));
  const edges = nodes.flatMap((file) => {
    const text = headText && Object.hasOwn(headText, file.path) ? headText[file.path] : shownText(file).join(NEWLINE);
    const found = targetsOf(file.path, text).map((candidates) => candidates.find((path) => known.has(path))).filter((path) => path && path !== file.path);
    return [...new Set(found)].map((to) => ({ from: file.path, to }));
  });
  const isTest = (path) => known.get(path).kind === Kind.TEST;
  if (!edges.some(({ from, to }) => !isTest(from) && !isTest(to))) return null;
  return { nodes: nodes.map(({ path }) => ({ path, layer: isTest(path) ? TEST_LAYER : layerOf(path, layers).name })), edges };
}
