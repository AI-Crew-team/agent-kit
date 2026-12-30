// Which profile to suggest to a root that has none, from where it is, its build files and its languages. Never chosen
// silently: the person adds the line.
import { ALWAYS_ACCEPTED, isBuildFile } from "./file-rules.mjs";
import { belowData } from "./folder-rules.mjs";
import { Language } from "./source.mjs";
import { nameOf, parentOf, RootKind, shown } from "./tree.mjs";
import { CHOICE_JOIN, ENCODING, LIST_JOIN, PACKAGE_FILE, ProfileName, RULES_DOC, SETTINGS_FILE } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const Message = Object.freeze({
  FIT: "{profiles} fit",
  FITS: "{profile} fits",
  NONE: "no profile covers {languages}; add one as {doc} says, or register the folders apart in layout.roots.",
  TO_PART: '"profile": "{profile}" to parts.{name}',
  TO_LAYOUT: '"layout": {"profile": "{profile}"}',
  TO_ROOT: '"profile": "{profile}" to the root {path} in layout.roots',
  SUGGESTION: "{which}; add {line} in {file}. A new type: {doc}.",
});
const GO = [ProfileName.GO_SERVER, ProfileName.GO_COMMAND];
const BY_FOLDER = new Map([
  ["clients/macos", ProfileName.SWIFT_MACOS], ["clients/iphone", ProfileName.SWIFT_IOS], ["clients/ipad", ProfileName.SWIFT_IOS],
  ["clients/android", ProfileName.ANDROID], ["clients/windows", ProfileName.WINUI], ["clients/linux", ProfileName.GTK4],
  ["packages/apple", ProfileName.SWIFT_SHARED],
]);
const BY_BUILD = [
  [/^go\.mod$/, GO],
  [/^Package\.swift$/, [ProfileName.SWIFT_MACOS, ProfileName.SWIFT_IOS, ProfileName.SWIFT_SHARED]],
  [/^Cargo\.toml$/, [ProfileName.RUST]],
  [/^pyproject\.toml$/, [ProfileName.PYTHON]],
  [/\.csproj$/, [ProfileName.WINUI]],
  [/^build\.gradle(\.kts)?$/, [ProfileName.ANDROID]],
];
const BY_DEPENDENCY = [[/"astro"\s*:/, ProfileName.ASTRO], [/"vue"\s*:/, ProfileName.VUE]];
const BY_LANGUAGE = new Map([
  [Language.GO, GO], [Language.SWIFT, [ProfileName.SWIFT_MACOS]], [Language.PYTHON, [ProfileName.PYTHON]],
  [Language.VUE, [ProfileName.VUE]], [Language.ASTRO, [ProfileName.ASTRO]], [Language.RUST, [ProfileName.RUST]],
  [Language.KOTLIN, [ProfileName.ANDROID]], [Language.CSHARP, [ProfileName.WINUI]],
  [Language.SQL, [ProfileName.ASSETS]], [Language.GRAPHQL, [ProfileName.ASSETS]], [Language.PROTOBUF, [ProfileName.ASSETS]],
  [Language.CSS, [ProfileName.ASSETS]],
]);

function byPackage(snapshot, entry) {
  const text = snapshot.read([entry.sha]).get(entry.sha).toString(ENCODING);
  const found = BY_DEPENDENCY.find(([pattern]) => pattern.test(text));
  return found ? [found[1]] : [ProfileName.JS_SERVICE, ProfileName.SCRIPTS];
}

function fitting(root, files, snapshot, tree) {
  if (BY_FOLDER.has(root.path)) return [BY_FOLDER.get(root.path)];
  const builds = snapshot.entries.filter((entry) => isBuildFile(entry.path) && tree.ownerOf(parentOf(entry.path))?.path === root.path)
    .sort((a, b) => a.path.length - b.path.length);
  for (const [pattern, profiles] of BY_BUILD) if (builds.some((entry) => pattern.test(nameOf(entry.path)))) return profiles;
  const manifest = builds.find((entry) => nameOf(entry.path) === PACKAGE_FILE);
  if (manifest) return byPackage(snapshot, manifest);
  const counts = new Map();
  for (const file of files) counts.set(file.language, (counts.get(file.language) ?? 0) + 1);
  const [language] = [...counts].sort((a, b) => b[1] - a[1])[0];
  return BY_LANGUAGE.get(language) ?? [ProfileName.SCRIPTS];
}

// the languages a profile has to cover for these files
export function neededLanguages(files) {
  const counted = files.filter((file) => !ALWAYS_ACCEPTED.has(file.language) && !belowData(parentOf(file.path)) && !isBuildFile(file.path));
  return [...new Set(counted.map((file) => file.language))].sort();
}

// the profiles that fit the place and the build files of a root, and cover every language found in it
export function candidates(root, files, snapshot, tree, profiles) {
  const needed = neededLanguages(files);
  return fitting(root, files, snapshot, tree).filter((name) => needed.every((language) => profiles.get(name).languages.includes(language)));
}

export function suggestion(root, files, snapshot, tree, known) {
  const profiles = candidates(root, files, snapshot, tree, known);
  const [first] = profiles;
  if (!first) return fill(Message.NONE, { languages: neededLanguages(files).join(LIST_JOIN), doc: RULES_DOC });
  const which = profiles.length > 1
    ? fill(Message.FIT, { profiles: profiles.join(CHOICE_JOIN) })
    : fill(Message.FITS, { profile: first });
  let line = fill(Message.TO_PART, { profile: first, name: root.name });
  if (root.kind === RootKind.FLAT) line = fill(Message.TO_LAYOUT, { profile: first });
  else if (root.kind !== RootKind.PART) line = fill(Message.TO_ROOT, { profile: first, path: shown(root.path) });
  return fill(Message.SUGGESTION, { which, line, file: SETTINGS_FILE, doc: RULES_DOC });
}
