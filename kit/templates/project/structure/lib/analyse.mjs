// One tree (the index, or the commit at the base) against today's settings: the cases a baseline may hold, the findings
// it may not, warnings and notes.
import { buildFindings, languageFindings, moduleCases, testCases } from "./file-rules.mjs";
import { depthCases, folderTree, laidOutNotes, nameCases, sizeCases } from "./folder-rules.mjs";
import { UNPROVEN } from "./profiles.mjs";
import { finding, Rule, some } from "./report.mjs";
import { classify } from "./source.mjs";
import { nameOf, ownership, parentOf, within } from "./tree.mjs";
import { Setting } from "./settings.mjs";
import { suggestion } from "./suggest.mjs";
import { LIST_JOIN, RULES_DOC } from "./shared/names.mjs";
import { fill } from "./shared/text.mjs";

const Message = Object.freeze({
  SOURCE_COUNT: "{count} source files",
  UNOWNED: "{count} outside every root",
  UNOWNED_ALLOWED: "every source file belongs to a part or to layout.roots",
  UNOWNED_REMEDY: "Register the folder, move the files, or exclude them.",
  UNKNOWN_PROFILE: "no profile is named {name}",
  PROFILES: "the profiles are {names}",
  PROFILES_REMEDY: "Use one of them, or add one as {doc} says.",
  NO_PROFILE: "{count} and no profile",
  NO_PROFILE_ALLOWED: "every root with source names its profile",
  STALE_SETTING: "an entry of {where} that matches no tracked file",
  SETTING_ALLOWED: "every entry matches something",
  SETTING_REMEDY: "Remove it, or fix its path.",
  HIDDEN: "the exclusion hides {count} programs ({names})",
  HIDDEN_ALLOWED: "only a vendored exclusion may hold programs",
  HIDDEN_REMEDY: "Narrow the exclusion, or register the folder with a profile.",
  UNCLASSIFIED: "warning: unclassified {path}: executable, with no extension and no shebang line.",
  UNPROVEN: "profile {name} is unproven: its folder rules hold in full, but the import check has not run on a real app.",
});
const group = (map, id, value) => map.set(id, [...(map.get(id) ?? []), value]);
const sourceCount = (files) => fill(Message.SOURCE_COUNT, { count: files.length });

function unownedFindings(unowned) {
  return [...unowned].map(([folder, files]) => finding(Rule.UNOWNED, folder, fill(Message.UNOWNED, { count: sourceCount(files) }),
    Message.UNOWNED_ALLOWED, Message.UNOWNED_REMEDY));
}

function rootFindings(tree, profiles, unprofiled, snapshot) {
  const roots = tree.flat ? [...tree.registered, tree.flat] : tree.registered;
  const findings = [];
  for (const root of roots) {
    if (root.profile && !profiles.has(root.profile)) {
      findings.push(finding(Rule.UNKNOWN_PROFILE, root.path, fill(Message.UNKNOWN_PROFILE, { name: root.profile }),
        fill(Message.PROFILES, { names: [...profiles.keys()].join(LIST_JOIN) }), fill(Message.PROFILES_REMEDY, { doc: RULES_DOC })));
    } else if (!root.profile && unprofiled.has(root.path)) {
      findings.push(finding(Rule.NO_PROFILE, root.path, fill(Message.NO_PROFILE, { count: sourceCount(unprofiled.get(root.path)) }),
        Message.NO_PROFILE_ALLOWED, suggestion(root, unprofiled.get(root.path), snapshot, tree, profiles)));
    }
  }
  return findings;
}

function settingFindings(settings, snapshot, hidden) {
  const stale = [[Setting.ROOTS, settings.roots], [Setting.EXCLUDE, settings.exclude]].flatMap(([where, list]) =>
    list.filter((entry) => !snapshot.entries.some((tracked) => within(tracked.path, entry.path)))
      .map((entry) => finding(Rule.STALE_SETTING, entry.path, fill(Message.STALE_SETTING, { where }),
        Message.SETTING_ALLOWED, Message.SETTING_REMEDY)));
  const programs = [...hidden].map(([path, files]) => finding(Rule.HIDES_PROGRAM, path,
    fill(Message.HIDDEN, { count: files.length, names: some(files.map(nameOf)) }),
    Message.HIDDEN_ALLOWED, Message.HIDDEN_REMEDY));
  return [...stale, ...programs];
}

export function analyse(snapshot, settings, profiles) {
  const tree = ownership(settings);
  const source = classify(snapshot, settings.exclude);
  const files = [];
  const unowned = new Map();
  const unprofiled = new Map();
  for (const file of source.sources) {
    const folder = parentOf(file.path);
    const root = tree.ownerOf(folder);
    if (!root) group(unowned, tree.highestUnowned(folder), file);
    else if (!profiles.has(root.profile)) group(unprofiled, root.path, file);
    else files.push({ ...file, folder, root, profile: profiles.get(root.profile) });
  }
  const folders = folderTree(files);
  const cases = new Map();
  sizeCases(folders, cases);
  nameCases(folders, tree, profiles, cases);
  const families = depthCases(folders, tree, profiles, cases);
  moduleCases(folders, tree, profiles, cases);
  testCases(files, cases);
  const unclassified = source.unclassified.map((path) => fill(Message.UNCLASSIFIED, { path }));
  const unproven = [...new Set(files.map((file) => file.profile))].filter((profile) => profile.status === UNPROVEN);
  return {
    cases,
    findings: [
      ...unownedFindings(unowned),
      ...rootFindings(tree, profiles, unprofiled, snapshot),
      ...languageFindings(files),
      ...buildFindings(source.kept, tree, profiles),
      ...settingFindings(settings, snapshot, source.hidden),
    ],
    warnings: [...families, ...unclassified].sort(),
    families: families.length,
    notes: [
      ...unproven.map((profile) => profile.name).sort().map((name) => fill(Message.UNPROVEN, { name })),
      ...laidOutNotes(folders),
    ],
    sources: new Set(source.sources.map((file) => file.path)),
    isGoFolder: (folder) => Boolean(profiles.get(tree.ownerOf(folder)?.profile)?.goCounts),
  };
}

