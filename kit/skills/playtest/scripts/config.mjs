// The optional project file .github/pr-review.jsonc, and the globs it holds.

import { existsSync } from "node:fs";
import { SPACE, SLASH, UserError, baseName, readText } from "./lib.mjs";

const DEFAULT_PATH = ".github/pr-review.jsonc";
const SUPPORTED_VERSION = 1;
const DEFAULT_SPEC_FOLDERS = Object.freeze(["docs", "specs", ".scratch", "contracts"]);
const DEFAULT_LAYERS = Object.freeze([
  { name: "Contracts and schema", paths: ["*.sql", "**/migrations/**", "*.graphql", "*.gql", "*.proto", "**/openapi*", "*.d.ts", "**/types/**", "types.*", "schema.*"] },
  { name: "Domain", paths: ["**/domain/**", "**/core/**", "**/models/**", "**/entities/**"] },
  { name: "Services and data", paths: ["**/{lib,api,db,server,payments,repositories,service,services}/**"] },
  { name: "UI and entry points", paths: ["app/**", "**/{components,pages,ui,routes,controllers}/**"] },
  { name: "Configuration and scripts", paths: ["*.config.*", "*.json", "*.jsonc", "*.toml", "*.yml", "*.yaml", "**/{config,scripts,.github,bin}/**"] },
]);

// ---------- JSON with comments ----------

const STRING_COMMENT_OR_COMMA = /("(?:[^"\\]|\\.)*")|\/\/[^\n]*|\/\*[\s\S]*?\*\/|,(?=(?:\s|\/\/[^\n]*|\/\*[\s\S]*?\*\/)*[}\]])/g;

const parseJsonc = (text) => JSON.parse(text.replace(STRING_COMMENT_OR_COMMA, (_, string) => string ?? SPACE));

// ---------- globs ----------

const GLOB_TOKEN = /\*\*\/|\*\*|\*|\?|[{},]|[^*?{},]+/g;
const REGEX_SPECIAL = /[.*+?^${}()|[\]\\/]/g;
const ESCAPED = "\\$&";
const GLOB_PARTS = new Map([["**/", "(?:.*/)?"], ["**", ".*"], ["*", "[^/]*"], ["?", "[^/]"]]);
const Brace = Object.freeze({ OPEN: "{", CLOSE: "}", COMMA: "," });
const Whole = Object.freeze({ START: "^(?:", END: ")$" });
const Group = Object.freeze({ OPEN: "(?:", CLOSE: ")", OR: "|" });

function globPattern(glob) {
  let depth = 0;
  const parts = (glob.match(GLOB_TOKEN) ?? []).map((token) => {
    if (GLOB_PARTS.has(token)) return GLOB_PARTS.get(token);
    if (token === Brace.OPEN) { depth++; return Group.OPEN; }
    if (token === Brace.CLOSE && depth > 0) { depth--; return Group.CLOSE; }
    if (token === Brace.COMMA && depth > 0) return Group.OR;
    return token.replace(REGEX_SPECIAL, ESCAPED);
  });
  if (depth > 0) throw new UserError(`the glob "${glob}" has a { without its }`);
  return new RegExp([Whole.START, ...parts, Whole.END].join(""));
}

// A test for "does this path match one of these globs". A glob without a slash looks at the file name in any folder.
export function matcher(globs) {
  const tests = globs.map((glob) => ({ pattern: globPattern(glob), whole: glob.includes(SLASH) }));
  return (path) => tests.some(({ pattern, whole }) => pattern.test(whole ? path : baseName(path)));
}

// ---------- the file ----------

const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const isTextList = (value) => Array.isArray(value) && value.every((entry) => typeof entry === "string");

export function loadConfig(path = DEFAULT_PATH) {
  const found = existsSync(path);
  let raw = { version: SUPPORTED_VERSION };
  if (found) {
    try { raw = parseJsonc(readText(path, "the config")); } catch (error) { throw new UserError(`${path}: ${error.message}`); }
  }
  const refuse = (what) => { throw new UserError(`${path}: ${what}`); };
  if (!isObject(raw)) refuse("must hold one JSON object");
  if (raw.version !== SUPPORTED_VERSION) refuse(`"version" must be ${SUPPORTED_VERSION}, it is ${JSON.stringify(raw.version)}`);
  const list = (value, name) => { if (value !== undefined && !isTextList(value)) refuse(`"${name}" must be a list of texts`); return value; };
  if (raw.areas !== undefined && !isObject(raw.areas)) refuse('"areas" must be an object of name to globs');
  if (raw.tour !== undefined && !isObject(raw.tour)) refuse('"tour" must be an object');
  const order = raw.tour?.readingOrder;
  if (order !== undefined && !(Array.isArray(order) && order.every((layer) => typeof layer?.name === "string" && isTextList(layer.paths)))) {
    refuse('"tour.readingOrder" must be a list of { name, paths }');
  }
  return {
    path: found ? path : null,
    areas: Object.entries(raw.areas ?? {}).map(([name, globs]) => ({ name, matches: matcher(list(globs, `areas, ${name}`) ?? []) })),
    isTest: matcher(list(raw.tests, "tests list") ?? []),
    isNoise: matcher(list(raw.noise, "noise list") ?? []),
    specFolders: list(raw.tour?.specDirs, "tour.specDirs list") ?? DEFAULT_SPEC_FOLDERS,
    readingOrder: order ?? DEFAULT_LAYERS,
  };
}
