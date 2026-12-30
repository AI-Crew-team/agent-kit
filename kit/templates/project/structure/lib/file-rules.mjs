// The rules about single files and areas: module layers and entries, test places, languages and build files.
import { addCase, belowData, DATA_FOLDERS, TESTS_FOLDER, UNCOUNTED_LEVELS } from "./folder-rules.mjs";
import { finding, key, Rule, some } from "./report.mjs";
import { Language } from "./source.mjs";
import { join, matches, nameOf, parentOf, relativeTo, segmentsOf, SEP, within } from "./tree.mjs";
import { CHOICE_JOIN, LIST_JOIN, PACKAGE_FILE, RULES_DOC } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

export const ALWAYS_ACCEPTED = new Set([Language.SHELL, Language.HTML]);
const BUILD_FILES = ["go.mod", "Package.swift", "Cargo.toml", "pyproject.toml", "build.gradle", "build.gradle.kts", PACKAGE_FILE, "*.csproj"];
const ANY_PREFIX = "*";
const Message = Object.freeze({
  LAYER_REMEDY: "Move it into a layer.",
  AREA_HOLDS: "an area holds {layers}, {beside} and {tests}",
  FOLDER_BESIDE: "a folder {name} beside the layers",
  FILE_BESIDE: "a file {name} beside the layers",
  NO_ENTRY: "no {entry}",
  EVERY_ENTRY: "every area has its entry {entry}",
  ADD_ENTRY: "Add {entry} and export what other areas use from it.",
  LAYERS_ONLY: "an area with layers holds only {layers} and entry files",
  OUTSIDE: "tests live outside {folder}",
  BELOW: "below {folder}/",
  AT_ROOT: "in {folder}/ at the root",
  ENDING: "below a folder ending in {end}",
  TESTS_LIVE: "tests live {places}",
  MISPLACED: "{count} test files out of place ({names})",
  MOVE_TESTS: "Move them to the test folder of this profile.",
  UNSUPPORTED: "{count} {language} files",
  COVERS: "the {profile} profile covers {languages}",
  COVER_REMEDY: "Register the folder in layout.roots with a profile that covers it, or extend the profile ({doc}).",
  ONLY: "only {builds}",
  NO_BUILD: "no build file",
  UNOWNED_BUILD: "a build file in the {profile} root",
  ACCEPTS: "that profile accepts {accepted}",
  OWN_PROFILE: "Register this folder with the profile of the app it builds.",
});

const matchesName = (name, pattern) => (pattern.startsWith(ANY_PREFIX) ? name.endsWith(pattern.slice(1)) : name === pattern);
export const isBuildFile = (path) => BUILD_FILES.some((pattern) => matchesName(nameOf(path), pattern));

function strictArea(cases, module, area, folders) {
  const layers = module.layers.join(LIST_JOIN);
  const beside = [module.entry, ...(module.beside ?? [])];
  const allowed = fill(Message.AREA_HOLDS, { layers, beside: beside.join(LIST_JOIN), tests: TESTS_FOLDER });
  for (const child of area.children) {
    const name = nameOf(child);
    if (module.layers.includes(name) || name === TESTS_FOLDER) continue;
    addCase(cases, Rule.MODULE_LAYER, child, folders.get(child).all, fill(Message.FOLDER_BESIDE, { name }), allowed, Message.LAYER_REMEDY);
  }
  for (const file of area.direct) {
    const name = nameOf(file.path);
    if (beside.includes(name)) continue;
    addCase(cases, Rule.MODULE_LAYER, file.path, [file], fill(Message.FILE_BESIDE, { name }), allowed, Message.LAYER_REMEDY);
  }
  if (!area.direct.some((file) => nameOf(file.path) === module.entry)) {
    const values = { entry: module.entry };
    addCase(cases, Rule.MODULE_ENTRY, area.path, area.all, fill(Message.NO_ENTRY, values), fill(Message.EVERY_ENTRY, values),
      fill(Message.ADD_ENTRY, values));
  }
}

function looseArea(cases, module, area, folders) {
  const layers = module.layers;
  if (![...area.children].some((child) => layers.includes(nameOf(child)))) return;
  for (const child of area.children) {
    const name = nameOf(child);
    if (layers.includes(name) || UNCOUNTED_LEVELS.has(name)) continue;
    addCase(cases, Rule.MODULE_LAYER, child, folders.get(child).all, fill(Message.FOLDER_BESIDE, { name }),
      fill(Message.LAYERS_ONLY, { layers: layers.join(LIST_JOIN) }), Message.LAYER_REMEDY);
  }
}

export function moduleCases(folders, tree, profiles, cases) {
  for (const area of folders.values()) {
    const root = tree.ownerOf(area.path);
    const profile = root && profiles.get(root.profile);
    if (!profile) continue;
    const inner = segmentsOf(relativeTo(area.path, root.path));
    if (!inner.length || inner.some((segment) => DATA_FOLDERS.has(segment))) continue;
    for (const module of profile.modules) {
      if (!matches(module.pattern, inner) || module.except.includes(inner.at(-1))) continue;
      if (inner.slice(0, -1).some((segment) => module.layers.includes(segment)) || module.layers.includes(inner.at(-1))) continue;
      if (module.strict) strictArea(cases, module, area, folders);
      else looseArea(cases, module, area, folders);
    }
  }
}

function placed(file, rule) {
  const folders = segmentsOf(file.folder);
  if (rule.outside) return !(SEP + file.folder + SEP).includes(SEP + rule.outside + SEP);
  const inner = segmentsOf(relativeTo(file.folder, file.root.path));
  return folders.some((folder) => rule.below?.includes(folder) || rule.belowEndsWith?.some((end) => folder.endsWith(end)))
    || Boolean(rule.rootBelow?.includes(inner[0]));
}

const describe = (rule) => {
  if (rule.outside) return fill(Message.OUTSIDE, { folder: rule.outside });
  const places = [
    ...(rule.below ?? []).map((folder) => fill(Message.BELOW, { folder })),
    ...(rule.rootBelow ?? []).map((folder) => fill(Message.AT_ROOT, { folder })),
    ...(rule.belowEndsWith ?? []).map((end) => fill(Message.ENDING, { end })),
  ];
  return fill(Message.TESTS_LIVE, { places: places.join(CHOICE_JOIN) });
};

export function testCases(files, cases) {
  const misplaced = new Map();
  for (const file of files) {
    const rule = file.profile.tests.find((test) => test.files.test(nameOf(file.path)));
    if (!rule || placed(file, rule)) continue;
    if (!misplaced.has(file.folder)) misplaced.set(file.folder, { rule, found: [] });
    misplaced.get(file.folder).found.push(file);
  }
  for (const [folder, { rule, found }] of misplaced) {
    const observed = fill(Message.MISPLACED, { count: found.length, names: some(found.map((f) => nameOf(f.path))) });
    addCase(cases, Rule.TEST_PLACE, folder, found, observed, describe(rule), Message.MOVE_TESTS);
  }
}

// one finding per top-most folder and language
export function languageFindings(files) {
  const found = new Map();
  for (const file of files) {
    if (ALWAYS_ACCEPTED.has(file.language) || file.profile.languages.includes(file.language)) continue;
    if (belowData(file.folder) || isBuildFile(file.path)) continue;
    const id = key(file.root.path, file.language);
    if (!found.has(id)) found.set(id, { file, folders: new Map() });
    const { folders } = found.get(id);
    folders.set(file.folder, [...(folders.get(file.folder) ?? []), file]);
  }
  return [...found.values()].flatMap(({ file: { language, profile }, folders }) => {
    const top = [...folders.keys()].filter((folder) => ![...folders.keys()].some((other) => other !== folder && within(folder, other)));
    return top.map((folder) => {
      const count = [...folders].filter(([path]) => within(path, folder)).reduce((sum, [, list]) => sum + list.length, 0);
      return finding(Rule.UNSUPPORTED, folder, fill(Message.UNSUPPORTED, { count, language }),
        fill(Message.COVERS, { profile: profile.name, languages: profile.languages.join(LIST_JOIN) }),
        fill(Message.COVER_REMEDY, { doc: RULES_DOC }));
    });
  });
}

export function buildFindings(tracked, tree, profiles) {
  return tracked.filter((path) => isBuildFile(path) && !belowData(parentOf(path))).flatMap((path) => {
    const root = tree.ownerOf(parentOf(path));
    const profile = root && profiles.get(root.profile);
    if (!profile || profile.builds.some((pattern) => matchesName(nameOf(path), pattern))) return [];
    const accepted = profile.builds.length ? fill(Message.ONLY, { builds: profile.builds.join(LIST_JOIN) }) : Message.NO_BUILD;
    return [finding(Rule.UNOWNED_BUILD, join(path), fill(Message.UNOWNED_BUILD, { profile: profile.name }),
      fill(Message.ACCEPTS, { accepted }), Message.OWN_PROFILE)];
  });
}
