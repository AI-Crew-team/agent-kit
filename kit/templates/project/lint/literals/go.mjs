// Runs literals.go with the project's own go. Anything short of a report of every file is CannotRun.
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { answers, CannotRun, fill, Need, spawnReason } from "../settings.mjs";
import { shippedByKit } from "./shipped.mjs";

const SCANNER = fileURLToPath(new URL("./literals.go", import.meta.url));
// only the kit's own repository holds this; the project checks tell it by the same file (project-checks/code/lib/wired.sh)
const KIT_REPO_MARKER = "kit/project-checks/comment-limit.sh";
const GO = "go";
const ASK_ROOT = Object.freeze(["env", "GOROOT"]);
const ASK_VERSION = Object.freeze(["version"]);
// the go that is installed, whatever toolchain the project's go.mod asks for
const LOCAL_TOOLCHAIN = Object.freeze({ GOTOOLCHAIN: "local" });
const BINARY_DIR = "bin";
const RUN = "run";
const NO_TEXT = "--no-text";
const NUL = "\0";
const ENCODING = "utf8";
const TEMP_PREFIX = "code-checks-go-";
const EXIT_OK = 0;
const SHOWN_CHARS = 2000;
const BUFFER = 1024 * 1024 * 1024;
// only the standard library is used, so the project's module, vendor folder and build target must not count
const RUN_ENV = Object.freeze({ GO111MODULE: "off", GOFLAGS: "", GOWORK: "off", GOOS: "", GOARCH: "", CGO_ENABLED: "0" });
const MESSAGES = Object.freeze({
  NO_GO: "cannot run go, which the {count} Go file(s) need: {reason}",
  FAILED: "the scan of the Go files failed: {reason}",
});

function run(command, args, options) {
  return spawnSync(command, args, { encoding: ENCODING, maxBuffer: BUFFER, ...options });
}

const reasonOf = (result) => spawnReason(result, SHOWN_CHARS);

/** The findings in the Go files (paths relative to root): { file, line, key, message }. */
export function scanGo(root, files, { text }) {
  // the kit's Go file in a copy of its folder is not the project's code, so it alone starts no go; in the kit's repository
  // it is source like any other
  const kitRepository = existsSync(join(root, KIT_REPO_MARKER));
  const own = kitRepository ? files : files.filter((file) => !shippedByKit(resolve(root, file), root));
  if (!own.length) return [];
  // asked in the project, so that a version manager or a toolchain line picks the project's go
  const asked = run(GO, ASK_ROOT, { cwd: root });
  if (asked.status !== EXIT_OK) {
    const there = answers(GO, ASK_VERSION, { cwd: root, env: { ...process.env, ...LOCAL_TOOLCHAIN } });
    throw new CannotRun(fill(MESSAGES.NO_GO, { count: own.length, reason: reasonOf(asked) }), there ? undefined : Need.GO);
  }
  const go = join(asked.stdout.trim(), BINARY_DIR, GO);
  const temp = mkdtempSync(join(tmpdir(), TEMP_PREFIX));
  try {
    const result = run(go, [RUN, SCANNER, ...(text ? [] : [NO_TEXT])], {
      cwd: temp,
      env: { ...process.env, ...RUN_ENV },
      input: [root, ...own].join(NUL),
    });
    if (result.status !== EXIT_OK) throw new CannotRun(fill(MESSAGES.FAILED, { reason: reasonOf(result) }));
    try {
      return JSON.parse(result.stdout);
    } catch (error) {
      throw new CannotRun(fill(MESSAGES.FAILED, { reason: error.message }));
    }
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}
