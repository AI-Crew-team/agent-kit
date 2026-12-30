// Paths, path patterns, and which root owns a folder: parts, layout.roots, the flat repository, the folders with a fixed
// meaning directly under one of those, and the top files of a repository with parts. The deepest root wins.
import { HERE, ProfileName } from "./shared/names.mjs";

export const SEP = "/";
export const TOP = "";
const ANY_DEEP = "**";
const ANY_ONE = "*";
const DOT = ".";

export const FIXED_ROOTS = Object.freeze({ scripts: ProfileName.SCRIPTS, docs: ProfileName.ASSETS, contracts: ProfileName.ASSETS });
const DOT_FOLDER_PROFILE = ProfileName.SCRIPTS;
const TOP_PROFILE = ProfileName.SCRIPTS;
export const RootKind = Object.freeze({ PART: "part", ROOT: "root", FLAT: "flat", FIXED: "fixed", TOP: "top" });

export const shown = (path) => path || HERE;
export const segmentsOf = (path) => (path ? path.split(SEP) : []);
export const join = (...paths) => paths.filter(Boolean).join(SEP);
export const parentOf = (path) => path.slice(0, Math.max(path.lastIndexOf(SEP), 0));
export const nameOf = (path) => path.slice(path.lastIndexOf(SEP) + 1);
export const within = (path, folder) => folder === TOP || path === folder || path.startsWith(folder + SEP);
export const relativeTo = (path, folder) => (folder === TOP ? path : path.slice(folder.length + 1));

// pattern segments against path segments; "*" is one folder, "**" any number of them
export function matches(pattern, segments) {
  if (!pattern.length) return !segments.length;
  const [first, ...rest] = pattern;
  if (first === ANY_DEEP) return segments.some((_, at) => matches(rest, segments.slice(at))) || matches(rest, []);
  if (!segments.length || (first !== ANY_ONE && first !== segments[0])) return false;
  return matches(rest, segments.slice(1));
}

export const matchesPath = (pattern, path) => matches(segmentsOf(pattern), segmentsOf(path));

export function ownership(settings) {
  const registered = new Map();
  for (const part of settings.parts) registered.set(part.path, { ...part, kind: RootKind.PART });
  for (const root of settings.roots) registered.set(root.path, { ...root, kind: RootKind.ROOT });
  const partPaths = new Set(settings.parts.map((part) => part.path));
  const hasParts = partPaths.size > 0;
  const fallback = hasParts
    ? { path: TOP, profile: TOP_PROFILE, kind: RootKind.TOP }
    : { path: TOP, profile: settings.profile, kind: RootKind.FLAT };
  const cache = new Map();

  const fixedAt = (path) => {
    const parent = parentOf(path);
    if (!path || (parent !== TOP && !partPaths.has(parent))) return null;
    const name = nameOf(path);
    const profile = name.startsWith(DOT) ? DOT_FOLDER_PROFILE : Object.hasOwn(FIXED_ROOTS, name) ? FIXED_ROOTS[name] : null;
    return profile && { path, profile, kind: RootKind.FIXED };
  };

  const find = (folder) => {
    for (let path = folder; ; path = parentOf(path)) {
      const root = registered.get(path) ?? fixedAt(path);
      if (root) return root;
      if (path === TOP) break;
    }
    return !hasParts || folder === TOP ? fallback : null;
  };

  return {
    registered: [...registered.values()],
    flat: hasParts || registered.has(TOP) ? null : fallback,
    ownerOf(folder) {
      if (!cache.has(folder)) cache.set(folder, find(folder));
      return cache.get(folder);
    },
    // the highest folder above an unowned one that holds no root
    highestUnowned(folder) {
      const segments = segmentsOf(folder);
      const roots = [...registered.keys()];
      for (let length = 1; length < segments.length; length++) {
        const path = segments.slice(0, length).join(SEP);
        if (!roots.some((root) => within(root, path))) return path;
      }
      return folder;
    },
  };
}
