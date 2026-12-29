// The rules about single files and areas: module layers and entries, test places, languages and build files.
import { addCase, belowData, DATA_FOLDERS, TESTS_FOLDER, UNCOUNTED_LEVELS } from "./folder-rules.mjs";
import { finding, key, Rule, some } from "./report.mjs";
import { Language } from "./source.mjs";
import { join, matches, nameOf, parentOf, relativeTo, segmentsOf, SEP, within } from "./tree.mjs";

const ALWAYS_ACCEPTED = new Set([Language.SHELL, Language.HTML]);
const BUILD_FILES = ["go.mod", "Package.swift", "Cargo.toml", "pyproject.toml", "build.gradle", "build.gradle.kts", "package.json", "*.csproj"];
const ANY_PREFIX = "*";
const JOIN = ", ";
const LAYER_REMEDY = "Move it into a layer.";

const matchesName = (name, pattern) => (pattern.startsWith(ANY_PREFIX) ? name.endsWith(pattern.slice(1)) : name === pattern);
export const isBuildFile = (path) => BUILD_FILES.some((pattern) => matchesName(nameOf(path), pattern));

function strictArea(cases, module, area, folders) {
  const layers = module.layers.join(JOIN);
  const beside = [module.entry, ...(module.beside ?? [])];
  const allowed = `an area holds ${layers}, ${beside.join(JOIN)} and ${TESTS_FOLDER}`;
  for (const child of area.children) {
    const name = nameOf(child);
    if (module.layers.includes(name) || name === TESTS_FOLDER) continue;
    addCase(cases, Rule.MODULE_LAYER, child, folders.get(child).all, `a folder ${name} beside the layers`, allowed, LAYER_REMEDY);
  }
  for (const file of area.direct) {
    const name = nameOf(file.path);
    if (beside.includes(name)) continue;
    addCase(cases, Rule.MODULE_LAYER, file.path, [file], `a file ${name} beside the layers`, allowed, LAYER_REMEDY);
  }
  if (!area.direct.some((file) => nameOf(file.path) === module.entry)) {
    addCase(cases, Rule.MODULE_ENTRY, area.path, area.all, `no ${module.entry}`, `every area has its entry ${module.entry}`,
      `Add ${module.entry} and export what other areas use from it.`);
  }
}

function looseArea(cases, module, area, folders) {
  const layers = module.layers;
  if (![...area.children].some((child) => layers.includes(nameOf(child)))) return;
  for (const child of area.children) {
    const name = nameOf(child);
    if (layers.includes(name) || UNCOUNTED_LEVELS.has(name)) continue;
    addCase(cases, Rule.MODULE_LAYER, child, folders.get(child).all, `a folder ${name} beside the layers`,
      `an area with layers holds only ${layers.join(JOIN)} and entry files`, LAYER_REMEDY);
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
  if (rule.outside) return `tests live outside ${rule.outside}`;
  const places = [
    ...(rule.below ?? []).map((folder) => `below ${folder}/`),
    ...(rule.rootBelow ?? []).map((folder) => `in ${folder}/ at the root`),
    ...(rule.belowEndsWith ?? []).map((end) => `below a folder ending in ${end}`),
  ];
  return `tests live ${places.join(" or ")}`;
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
    addCase(cases, Rule.TEST_PLACE, folder, found, `${found.length} test files out of place (${some(found.map((f) => nameOf(f.path)))})`,
      describe(rule), "Move them to the test folder of this profile.");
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
      return finding(Rule.UNSUPPORTED, folder, `${count} ${language} files`,
        `the ${profile.name} profile covers ${profile.languages.join(JOIN)}`,
        "Register the folder in layout.roots with a profile that covers it, or extend the profile (kit/docs/structure.md).");
    });
  });
}

export function buildFindings(tracked, tree, profiles) {
  return tracked.filter((path) => isBuildFile(path) && !belowData(parentOf(path))).flatMap((path) => {
    const root = tree.ownerOf(parentOf(path));
    const profile = root && profiles.get(root.profile);
    if (!profile || profile.builds.some((pattern) => matchesName(nameOf(path), pattern))) return [];
    const accepted = profile.builds.length ? `only ${profile.builds.join(JOIN)}` : "no build file";
    return [finding(Rule.UNOWNED_BUILD, join(path), `a build file in the ${profile.name} root`,
      `that profile accepts ${accepted}`, "Register this folder with the profile of the app it builds.")];
  });
}
