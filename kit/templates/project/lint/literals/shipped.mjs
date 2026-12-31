// The script files the kit ships in its two check folders, by their path inside the folder. Without a linter the literals
// check may pass over exactly these, in a copy of a folder, and no other file there. A test compares both lists with the
// template folders.
import { existsSync } from "node:fs";
import { dirname, join, relative, sep } from "node:path";

const SLASH = "/";

// A folder is a copy when it holds all of `markers`. The first kind that fits decides.
const COPIES = Object.freeze([
  Object.freeze({
    markers: Object.freeze(["code-checks.mjs", "literals/linters.mjs"]),
    files: Object.freeze(new Set([
      "baseline.mjs",
      "code-checks.mjs",
      "eslint/comment-limit.js",
      "files.mjs",
      "literals/go.mjs",
      "literals/literals.go",
      "literals/linters.mjs",
      "literals/named.mjs",
      "literals/no-literal-values.js",
      "literals/plugin.js",
      "literals/shipped.mjs",
      "literals/swift-lexer.mjs",
      "literals/swift.mjs",
      "settings.mjs",
      "vue/checked-emits.mjs",
      "vue/declared-names.mjs",
      "vue/template-check.mjs",
    ])),
  }),
  Object.freeze({
    markers: Object.freeze(["check-structure.mjs", "lib/source.mjs"]),
    files: Object.freeze(new Set([
      "check-structure.mjs",
      "lib/analyse.mjs",
      "lib/baseline.mjs",
      "lib/file-rules.mjs",
      "lib/folder-rules.mjs",
      "lib/git.mjs",
      "lib/history.mjs",
      "lib/profiles.mjs",
      "lib/report.mjs",
      "lib/settings.mjs",
      "lib/shared/names.mjs",
      "lib/shared/text.mjs",
      "lib/source.mjs",
      "lib/suggest.mjs",
      "lib/tree.mjs",
    ])),
  }),
]);

/** Whether `file` is one the kit ships, inside a copy of a check folder somewhere below `root`. Both are absolute. */
export function shippedByKit(file, root) {
  for (let folder = dirname(file); folder !== root && folder !== dirname(folder); folder = dirname(folder)) {
    const copy = COPIES.find(({ markers }) => markers.every((marker) => existsSync(join(folder, marker))));
    if (copy) return copy.files.has(relative(folder, file).split(sep).join(SLASH));
  }
  return false;
}
