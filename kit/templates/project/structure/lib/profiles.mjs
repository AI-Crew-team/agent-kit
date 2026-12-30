// One JSON file per profile beside the program, data only. A profile with an unknown or a missing field is refused.
import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { Broken } from "./settings.mjs";
import { segmentsOf } from "./tree.mjs";
import { ENCODING } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const FOLDER = fileURLToPath(new URL("../profiles/", import.meta.url));
const SUFFIX = ".json";
const FIELDS = [
  "name", "status", "summary", "languages", "builds", "modules", "familyRoots", "routes", "fixed", "tests", "goCounts", "uncounted",
];
export const UNPROVEN = "unproven";
const Message = Object.freeze({
  PLACE: "{folder}{file}",
  UNREADABLE: "{where} cannot be read: {error}",
  UNKNOWN_FIELD: "{where} has an unknown field: {key}.",
  LACKS_FIELD: "{where} lacks the field {key}.",
  FILE_NAME: "{name}{suffix}",
  MISNAMED: "{where} must be named after its profile, {name}.",
  WRONG_SHAPE: "{where} has a field of the wrong shape: {error}",
});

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
  const where = fill(Message.PLACE, { folder: FOLDER, file });
  let profile;
  try {
    profile = JSON.parse(readFileSync(where, ENCODING));
  } catch (error) {
    throw new Broken(fill(Message.UNREADABLE, { where, error: error.message }));
  }
  for (const key of Object.keys(profile)) if (!FIELDS.includes(key)) throw new Broken(fill(Message.UNKNOWN_FIELD, { where, key }));
  for (const key of FIELDS) if (!Object.hasOwn(profile, key)) throw new Broken(fill(Message.LACKS_FIELD, { where, key }));
  if (fill(Message.FILE_NAME, { name: profile.name, suffix: SUFFIX }) !== file) throw new Broken(fill(Message.MISNAMED, { where, name: profile.name }));
  try {
    return compile(profile);
  } catch (error) {
    throw new Broken(fill(Message.WRONG_SHAPE, { where, error: error.message }));
  }
}

export function loadProfiles() {
  const files = readdirSync(FOLDER).filter((file) => file.endsWith(SUFFIX)).sort();
  return new Map(files.map(load).map((profile) => [profile.name, profile]));
}
