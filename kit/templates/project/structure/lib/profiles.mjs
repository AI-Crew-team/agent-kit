// One JSON file per profile beside the program, data only. A profile with an unknown or a missing field is refused.
import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { Broken } from "./settings.mjs";
import { segmentsOf } from "./tree.mjs";

const FOLDER = fileURLToPath(new URL("../profiles/", import.meta.url));
const SUFFIX = ".json";
const ENCODING = "utf8";
const FIELDS = [
  "name", "status", "summary", "languages", "builds", "modules", "familyRoots", "routes", "fixed", "tests", "goCounts", "uncounted",
];
export const UNPROVEN = "unproven";

function compile(profile) {
  return {
    ...profile,
    modules: profile.modules.map((module) => ({ ...module, pattern: segmentsOf(module.path) })),
    familyRoots: profile.familyRoots.map(segmentsOf),
    fixed: profile.fixed.map((entry) => ({ ...entry, pattern: segmentsOf(entry.path) })),
    tests: profile.tests.map((rule) => ({ ...rule, files: new RegExp(rule.files) })),
  };
}

function load(file) {
  const where = `${FOLDER}${file}`;
  let profile;
  try {
    profile = JSON.parse(readFileSync(where, ENCODING));
  } catch (error) {
    throw new Broken(`${where} cannot be read: ${error.message}`);
  }
  for (const key of Object.keys(profile)) if (!FIELDS.includes(key)) throw new Broken(`${where} has an unknown field: ${key}.`);
  for (const key of FIELDS) if (!Object.hasOwn(profile, key)) throw new Broken(`${where} lacks the field ${key}.`);
  if (`${profile.name}${SUFFIX}` !== file) throw new Broken(`${where} must be named after its profile, ${profile.name}.`);
  try {
    return compile(profile);
  } catch (error) {
    throw new Broken(`${where} has a field of the wrong shape: ${error.message}`);
  }
}

export function loadProfiles() {
  const files = readdirSync(FOLDER).filter((file) => file.endsWith(SUFFIX)).sort();
  return new Map(files.map(load).map((profile) => [profile.name, profile]));
}
