// Which profile to suggest to a root that has none, from where it is, its build files and its languages. Never chosen
// silently: the person adds the line.
import { isBuildFile } from "./file-rules.mjs";
import { Language } from "./source.mjs";
import { nameOf, parentOf, RootKind, shown } from "./tree.mjs";

const ENCODING = "utf8";
const PACKAGE = "package.json";
const CONFIG = "agent-kit.json";
const DOC = "kit/docs/structure.md";
const Profile = Object.freeze({
  VUE: "vue", ASTRO: "astro-worker", GO_SERVER: "go-server", GO_COMMAND: "go-command", SWIFT_MACOS: "swift-macos",
  SWIFT_IOS: "swift-ios", SWIFT_SHARED: "swift-shared", ANDROID: "android", WINUI: "winui", GTK4: "gtk4",
  PYTHON: "python", RUST: "rust", JS_SERVICE: "js-service", SCRIPTS: "scripts", ASSETS: "assets",
});
const GO = [Profile.GO_SERVER, Profile.GO_COMMAND];
const BY_FOLDER = new Map([
  ["clients/macos", Profile.SWIFT_MACOS], ["clients/iphone", Profile.SWIFT_IOS], ["clients/ipad", Profile.SWIFT_IOS],
  ["clients/android", Profile.ANDROID], ["clients/windows", Profile.WINUI], ["clients/linux", Profile.GTK4],
  ["packages/apple", Profile.SWIFT_SHARED],
]);
const BY_BUILD = [
  [/^go\.mod$/, GO],
  [/^Package\.swift$/, [Profile.SWIFT_MACOS, Profile.SWIFT_IOS, Profile.SWIFT_SHARED]],
  [/^Cargo\.toml$/, [Profile.RUST]],
  [/^pyproject\.toml$/, [Profile.PYTHON]],
  [/\.csproj$/, [Profile.WINUI]],
  [/^build\.gradle(\.kts)?$/, [Profile.ANDROID]],
];
const BY_DEPENDENCY = [[/"astro"\s*:/, Profile.ASTRO], [/"vue"\s*:/, Profile.VUE]];
const BY_LANGUAGE = new Map([
  [Language.GO, GO], [Language.SWIFT, [Profile.SWIFT_MACOS]], [Language.PYTHON, [Profile.PYTHON]],
  [Language.VUE, [Profile.VUE]], [Language.ASTRO, [Profile.ASTRO]], [Language.RUST, [Profile.RUST]],
  [Language.KOTLIN, [Profile.ANDROID]], [Language.CSHARP, [Profile.WINUI]],
  [Language.SQL, [Profile.ASSETS]], [Language.GRAPHQL, [Profile.ASSETS]], [Language.PROTOBUF, [Profile.ASSETS]],
  [Language.CSS, [Profile.ASSETS]],
]);

function byPackage(snapshot, entry) {
  const text = snapshot.read([entry.sha]).get(entry.sha).toString(ENCODING);
  const found = BY_DEPENDENCY.find(([pattern]) => pattern.test(text));
  return found ? [found[1]] : [Profile.JS_SERVICE, Profile.SCRIPTS];
}

function fitting(root, files, snapshot, tree) {
  if (BY_FOLDER.has(root.path)) return [BY_FOLDER.get(root.path)];
  const builds = snapshot.entries.filter((entry) => isBuildFile(entry.path) && tree.ownerOf(parentOf(entry.path))?.path === root.path)
    .sort((a, b) => a.path.length - b.path.length);
  for (const [pattern, profiles] of BY_BUILD) if (builds.some((entry) => pattern.test(nameOf(entry.path)))) return profiles;
  const manifest = builds.find((entry) => nameOf(entry.path) === PACKAGE);
  if (manifest) return byPackage(snapshot, manifest);
  const counts = new Map();
  for (const file of files) counts.set(file.language, (counts.get(file.language) ?? 0) + 1);
  const [language] = [...counts].sort((a, b) => b[1] - a[1])[0];
  return BY_LANGUAGE.get(language) ?? [Profile.SCRIPTS];
}

export function suggestion(root, files, snapshot, tree) {
  const profiles = fitting(root, files, snapshot, tree);
  const [first] = profiles;
  const which = profiles.length > 1 ? `${profiles.join(" or ")} fit` : `${first} fits`;
  let line = `"profile": "${first}" to parts.${root.name}`;
  if (root.kind === RootKind.FLAT) line = `"layout": {"profile": "${first}"}`;
  else if (root.kind !== RootKind.PART) line = `"profile": "${first}" to the root ${shown(root.path)} in layout.roots`;
  return `${which}; add ${line} in ${CONFIG}. A new type: ${DOC}.`;
}
