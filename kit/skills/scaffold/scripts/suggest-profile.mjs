// For scaffold.sh: the roots of a project that hold source and name no structure profile, with the profiles that fit each.
//   node suggest-profile.mjs DIR SETTINGS_FILE
// DIR is the top of the git work tree; files are read from its index. Prints a JSON list of
// {"part": NAME or "" for a flat project, "profiles": [..], "short": [{"profile": NAME, "lacks": [LANGUAGE..]}]}. Exit 2 when it cannot tell.
import { openRepository } from "../../../templates/project/structure/lib/git.mjs";
import { loadProfiles } from "../../../templates/project/structure/lib/profiles.mjs";
import { loadSettings } from "../../../templates/project/structure/lib/settings.mjs";
import { classify } from "../../../templates/project/structure/lib/source.mjs";
import { candidates, shortfalls } from "../../../templates/project/structure/lib/suggest.mjs";
import { ownership, parentOf } from "../../../templates/project/structure/lib/tree.mjs";

const EXIT_CANNOT = 2;
const ARGS_START = 2;
const NEWLINE = "\n";

function unprofiled(directory, config) {
  const repository = openRepository(directory);
  const settings = loadSettings({ config }, repository.directory);
  const snapshot = repository.index();
  const tree = ownership(settings);
  const profiles = loadProfiles();
  const roots = new Map();
  for (const file of classify(snapshot, settings.exclude).sources) {
    const root = tree.ownerOf(parentOf(file.path));
    if (!root || root.profile) continue;
    if (!roots.has(root)) roots.set(root, []);
    roots.get(root).push(file);
  }
  return [...roots].map(([root, files]) => {
    const fits = shortfalls(root, files, snapshot, tree, profiles);
    return { part: root.name ?? "", profiles: candidates(fits), short: fits.filter((fit) => fit.lacks.length > 0) };
  });
}

try {
  const [directory, config] = process.argv.slice(ARGS_START);
  process.stdout.write(JSON.stringify(unprofiled(directory, config)) + NEWLINE);
} catch (error) {
  process.stderr.write(error.message + NEWLINE);
  process.exitCode = EXIT_CANNOT;
}
