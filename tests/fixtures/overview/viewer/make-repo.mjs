// Builds a throwaway repo for the viewer tests: base on main, the change on feat.
// The change has a top, a middle and an end gap, a file with no trailing newline,
// a rename, a first-line change, hostile markup in a file name and a diff line,
// and a file name with a double quote that would break out of an attribute.
// The base commit's subject holds markup: the tour's blame items quote it as the commit that last changed the removed lines.
// usage: node make-repo.mjs <dir>   (the dir must not exist)
import fs from "node:fs";
import { execFileSync } from "node:child_process";
import { join } from "node:path";

const ARGV_DIR = 2;
const SRC_DIR = "src";
const ENCODING = "utf8";
const GIT = "git";
const GIT_DIR_FLAG = "-C";
const QUIET = "-q";
const BRANCH_FLAG = "-b";
const MESSAGE_FLAG = "-m";
const NEWLINE = "\n";
const MAIN = "main";
const FEAT = "feat";
const MID_FILE = "src/mid.js";
const NONL_FILE = "src/nonl.js";
const OLD_NAME_FILE = "src/old-name.js";
const NEW_NAME_FILE = "src/new-name.js";
const ENDS_FILE = "src/ends.js";
const MID_LINES = 200;
const NONL_LINES = 60;
const REN_LINES = 150;
const ENDS_LINES = 100;
const MID_CHANGED_INDEX = 59;
const MID_CUT_INDEX = 99;
const MID_CUT_COUNT = 3;
const MID_INSERT_INDEX = 147;
const NONL_CHANGED_INDEX = 59;
const REN_CHANGED_INDEX = 74;
const GIT_INIT = "init";
const GIT_CONFIG = "config";
const GIT_COMMIT = "commit";
const GIT_CHECKOUT = "checkout";
const CONFIG_EMAIL = "user.email";
const CONFIG_NAME = "user.name";
const CONFIG_RENAMES = "diff.renames";
const CONFIG_TRUE = "true";
const MID_PREFIX = "mid";
const NONL_PREFIX = "nonl";
const REN_PREFIX = "ren";
const ENDS_PREFIX = "ends";
const GIT_ADD_ALL = ["add", "-A"];
const USER_NAME = "t";
const USER_EMAIL = "t@example.com";

const repo = process.argv[ARGV_DIR];
fs.mkdirSync(join(repo, SRC_DIR), { recursive: true });
const git = (...a) => execFileSync(GIT, [GIT_DIR_FLAG, repo, ...a], { encoding: ENCODING });
const w = (p, t) => fs.writeFileSync(join(repo, p), t);
const rd = (p) => fs.readFileSync(join(repo, p), ENCODING);
const L = (n, p) => Array.from({ length: n }, (_, i) => `${p} line ${i + 1}`);

git(GIT_INIT, QUIET, BRANCH_FLAG, MAIN);
git(GIT_CONFIG, CONFIG_EMAIL, USER_EMAIL);
git(GIT_CONFIG, CONFIG_NAME, USER_NAME);
git(GIT_CONFIG, CONFIG_RENAMES, CONFIG_TRUE);
w(MID_FILE, L(MID_LINES, MID_PREFIX).join(NEWLINE) + NEWLINE);
w(NONL_FILE, L(NONL_LINES, NONL_PREFIX).join(NEWLINE));
w(OLD_NAME_FILE, L(REN_LINES, REN_PREFIX).join(NEWLINE) + NEWLINE);
w(ENDS_FILE, L(ENDS_LINES, ENDS_PREFIX).join(NEWLINE) + NEWLINE);
git(...GIT_ADD_ALL);
git(GIT_COMMIT, QUIET, MESSAGE_FLAG, "Start <script>alert(11)</script>");
git(GIT_CHECKOUT, QUIET, BRANCH_FLAG, FEAT);

let a = rd(MID_FILE).split(NEWLINE);
a[MID_CHANGED_INDEX] = "mid CHANGED <img src=x onerror=alert(1)>";
a.splice(MID_CUT_INDEX, MID_CUT_COUNT);
a.splice(MID_INSERT_INDEX, 0, "inserted A", "inserted B");
w(MID_FILE, a.join(NEWLINE));
a = rd(NONL_FILE).split(NEWLINE); a[NONL_CHANGED_INDEX] = "nonl last CHANGED"; w(NONL_FILE, a.join(NEWLINE));
a = rd(OLD_NAME_FILE).split(NEWLINE); a[REN_CHANGED_INDEX] = "ren CHANGED"; w(NEW_NAME_FILE, a.join(NEWLINE)); fs.unlinkSync(join(repo, OLD_NAME_FILE));
a = rd(ENDS_FILE).split(NEWLINE); a[0] = "ends first CHANGED"; a.splice(a.length - 1, 0, "appended at end"); w(ENDS_FILE, a.join(NEWLINE));
w("src/<img src=x onerror=alert(2)>.js", 'export const x = "<img src=x onerror=alert(5)>"\n');
w('src/q" onmouseover="x.js', "export const q = 1;\n");
git(...GIT_ADD_ALL);
git(GIT_COMMIT, QUIET, MESSAGE_FLAG, "Rework the helpers", MESSAGE_FLAG, "Rename old-name to new-name so the helpers read better.");
