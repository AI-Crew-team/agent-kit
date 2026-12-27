// Builds the report: gets the change from GitHub, from local git or from a saved diff, then adds the computed parts.

import { GH, GIT, Kind, REPORT_KIND, SLASH, Status, UserError, parseDiff, readText, run } from "./lib.mjs";
import { loadConfig } from "./config.mjs";
import { classify } from "./classify.mjs";
import { ORDER_RULE, collectFacts, readingOrder } from "./facts.mjs";
import { blameFacts } from "./blame.mjs";
import { collectIntent, issueNumbers } from "./intent.mjs";
import { importMap } from "./imports.mjs";

const SCHEMA_VERSION = 1;
const git = (...args) => run(GIT, args);
const attempt = (action, otherwise = null) => { try { return action(); } catch { return otherwise; } };

// ---------- the text of the files at the head ----------

const FILE_MAX_BYTES = 1_048_576;
const TOTAL_MAX_BYTES = 5_242_880;
const NUL = "\0";

// readText(path) gives the file's text, or null when it cannot be read. A file that does not fit does not stop later, smaller ones.
export function collectHeadText(files, readFile, { fileMax = FILE_MAX_BYTES, totalMax = TOTAL_MAX_BYTES } = {}) {
  const kept = [], headTextSkipped = [];
  let total = 0;
  for (const { path, status, binary, meta } of files) {
    if (meta.kind === Kind.NOISE || status === Status.DELETED || binary) continue;
    const text = readFile(path);
    const bytes = text === null ? 0 : Buffer.byteLength(text);
    const reason = text === null ? "could not be read at head"
      : text.includes(NUL) ? "contains a NUL byte"
      : bytes > fileMax ? `over the ${fileMax}-byte file cap`
      : total + bytes > totalMax ? `past the ${totalMax}-byte report cap` : null;
    if (reason) { headTextSkipped.push({ path, reason }); continue; }
    total += bytes;
    kept.push([path, text]);
  }
  return { headText: Object.fromEntries(kept), headTextSkipped };
}

const CAT_FILE = "cat-file";
const EXISTS = "-e";
const BLOB = "blob";
const IN_COMMIT = ":";
const textAtCommit = (commit) => (path) => attempt(() => git(CAT_FILE, BLOB, commit + IN_COMMIT + path));

const RAW_CONTENT = "Accept: application/vnd.github.raw";
const Api = Object.freeze({ COMMAND: "api", HOST: "--hostname", HEADER: "-H", REPOS: "repos", CONTENTS: "contents", AT: "?ref=" });

function textFromApi(repo, sha) {
  const parts = repo.split(SLASH);
  const [name, owner, server] = parts.reverse();
  const host = server ? [Api.HOST, server] : [];
  return (path) => attempt(() => run(GH, [Api.COMMAND, ...host, Api.HEADER, RAW_CONTENT,
    [Api.REPOS, owner, name, Api.CONTENTS, ...path.split(SLASH).map(encodeURIComponent)].join(SLASH) + Api.AT + sha]));
}

// ---------- the head of a pull request ----------

const ORIGIN = "origin";
const REMOTE_URL = Object.freeze(["remote", "get-url"]);
const FETCH = Object.freeze(["fetch", "-q"]);
const BRANCH = "<branch>";
const BRANCH_REFS = "+refs/heads/<branch>:refs/remotes/origin/<branch>";
const VERIFY = Object.freeze(["rev-parse", "--verify", "-q"]);
const COMMIT_ONLY = "^{commit}";

// A fork's branch can share its name with a local one, so a known sha is never swapped for a branch.
export function pickHeadRef(pr, repo, runGit) {
  const sha = pr.headRefOid || null;
  const branch = pr.headRefName;
  const here = () => attempt(() => { runGit([CAT_FILE, EXISTS, sha]); return true; }, false);
  const local = { ref: sha, sha, api: false };
  if (sha && here()) return local;
  const origin = attempt(() => runGit([...REMOTE_URL, ORIGIN]), "").trim();
  if (!origin || !repo || origin.toLowerCase().includes(repo.toLowerCase())) {
    attempt(() => runGit([...FETCH, ORIGIN, BRANCH_REFS.replaceAll(BRANCH, () => branch)]));
  }
  if (sha) return here() ? local : { ref: null, sha, api: true };
  const ref = [ORIGIN, branch].join(SLASH);
  const found = attempt(() => runGit([...VERIFY, ref + COMMIT_ONLY]).trim());
  return { ref: found ? ref : null, sha: found, api: false };
}

// ---------- sources ----------

const PR_FIELDS = ["number", "title", "body", "author", "url", "baseRefName", "headRefName", "headRefOid", "createdAt", "isDraft", "closingIssuesReferences", "commits"].join();
const ISSUE_FIELDS = "title,body";
const Gh = Object.freeze({ REPO: "--repo", JSON: "--json", PR_VIEW: ["pr", "view"], PR_DIFF: ["pr", "diff"], ISSUE_VIEW: ["issue", "view"] });
const REPO_NAME = /^(?:[\w.-]+\/)?[\w.-]+\/[\w.-]+$/;
const REPO_IN_URL = /^https?:\/\/[^/]+\/([^/]+\/[^/]+)\/pull\//;
const MAX_ISSUES = 10;

function fromPullRequest(number, options) {
  if (options.repo && !REPO_NAME.test(options.repo)) throw new UserError(`--repo wants owner/name, got "${options.repo}"`);
  const inRepo = options.repo ? [Gh.REPO, options.repo] : [];
  const pr = JSON.parse(run(GH, [...Gh.PR_VIEW, number, ...inRepo, Gh.JSON, PR_FIELDS]));
  const diff = run(GH, [...Gh.PR_DIFF, number, ...inRepo]);
  const repo = options.repo ?? REPO_IN_URL.exec(pr.url ?? "")?.[1] ?? null;
  const commits = (pr.commits ?? []).map((commit) => ({ subject: commit.messageHeadline ?? "", body: commit.messageBody ?? "" }));
  const numbers = [...new Set([...(pr.closingIssuesReferences ?? []).map((issue) => issue.number), ...issueNumbers(commits)])].slice(0, MAX_ISSUES);
  const issues = numbers.flatMap((issue) => attempt(() => [{ number: issue, ...JSON.parse(run(GH, [...Gh.ISSUE_VIEW, String(issue), ...inRepo, Gh.JSON, ISSUE_FIELDS])) }], []));
  const head = pickHeadRef(pr, repo, (args) => run(GIT, args));
  return {
    repo, diff, commits, issues,
    readHead: head.ref ? textAtCommit(head.sha) : head.api && repo ? textFromApi(repo, head.sha) : () => null,
    title: pr.title ?? "", body: pr.body ?? "", headName: pr.headRefName ?? "", resultName: String(pr.number ?? number),
    pr: {
      number: pr.number ?? Number(number), title: pr.title ?? "", url: pr.url ?? null, author: pr.author?.login ?? null, draft: Boolean(pr.isDraft),
      base: pr.baseRefName ?? null, head: pr.headRefName ?? null, headSha: head.sha, createdAt: pr.createdAt ?? null,
    },
  };
}

const RANGE = /^([^\s-](?:(?!\.\.)\S)*?)(\.{2,3})([^\s.-](?:(?!\.\.)\S)*)$/;
const FROM_MERGE_BASE = "...";
const RANGE_DIFF = Object.freeze([
  "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false", "-c", "diff.relative=false",
  "diff", "--no-color", "--no-ext-diff", "--no-textconv", "--find-renames", "--src-prefix=a/", "--dst-prefix=b/",
]);
const PATHS_FOLLOW = "--";
const MERGE_BASE = "merge-base";
const LOG = Object.freeze(["log", "--reverse", "--no-merges", "--format=%s%x00%b%x01"]);
const CURRENT_BRANCH = Object.freeze(["rev-parse", "--abbrev-ref", "HEAD"]);
const TWO_DOTS = "..";
const COMMIT_END = "\u0001";
const HEAD = "HEAD";

function commitOf(ref) {
  try { return git(...VERIFY, ref + COMMIT_ONLY).trim(); } catch { throw new UserError(`not a commit in this repo: ${ref}`); }
}

function fromRange(range, options) {
  const match = RANGE.exec(range);
  if (!match) throw new UserError(`--git wants A...B or A..B with two names, got "${range}"`);
  const [, baseRef, dots, headRef] = match;
  const [base, head] = [commitOf(baseRef), commitOf(headRef)];
  const oldSide = dots === FROM_MERGE_BASE ? attempt(() => git(MERGE_BASE, base, head).trim()) : base;
  if (!oldSide) throw new UserError(`${baseRef} and ${headRef} share no commit: use two dots`);
  const commits = git(...LOG, base + TWO_DOTS + head, PATHS_FOLLOW).split(COMMIT_END).map((entry) => entry.trim()).filter(Boolean)
    .map((entry) => { const [subject, body] = entry.split(NUL); return { subject, body: (body ?? "").trim() }; });
  const branch = headRef === HEAD ? attempt(() => git(...CURRENT_BRANCH).trim(), headRef) : headRef;
  return {
    ...localSource(options, headRef, commits, branch), diff: git(...RANGE_DIFF, oldSide, head, PATHS_FOLLOW), readHead: textAtCommit(head), blameAt: oldSide,
    base: baseRef, headSha: head,
  };
}

const fromSavedDiff = (options) => ({ ...localSource(options, options.branch ?? "", []), diff: readText(options[Option.DIFF_FILE], "the diff"), readHead: null, base: null, headSha: null });

const Option = Object.freeze({ DIFF_FILE: "diff-file", BODY_FILE: "body-file" });
const NO_TITLE = "Untitled change";
const LOCAL_NAME = "local";
const shortName = (head) => head.slice(head.lastIndexOf(SLASH) + 1).toLowerCase();
const RESULT_NAME = /^\w[\w.-]*$/;
// Letters and digits of any script: two branches with Cyrillic names must not share one result file.
const NOT_IN_NAMES = /[^\p{L}\p{M}\p{N}_.-]+|\.{2,}/gu;
const NAME_JOINT = "-";
const EDGE_MARKS = /^[^\p{L}\p{N}_]+|[^\p{L}\p{M}\p{N}_]+$/gu;
const ONE_SPELLING = "NFC";

function localSource(options, headName, commits, branch = headName) {
  const { number } = options;
  if (number !== undefined && (!RESULT_NAME.test(number) || number.includes(TWO_DOTS))) throw new UserError(`--number may hold letters, digits, dots and dashes, got "${number}"`);
  return {
    repo: null, commits, issues: [], headName: headName || null, specName: shortName(branch),
    title: options.title ?? commits.at(-1)?.subject ?? "", body: options[Option.BODY_FILE] ? readText(options[Option.BODY_FILE], "the description") : "",
    resultName: number ?? (shortName(headName).normalize(ONE_SPELLING).replace(NOT_IN_NAMES, NAME_JOINT).replace(EDGE_MARKS, "") || LOCAL_NAME),
  };
}

const describeLocal = (source) => ({
  number: source.resultName, title: source.title || NO_TITLE, url: null, author: null, draft: false, base: source.base, head: source.headName, headSha: source.headSha, createdAt: null,
});

// ---------- the report ----------

const PR_NUMBER = /^\d+$/;

export function buildReport(pullRequest, options) {
  const config = loadConfig(options.config);
  const source = options.git !== undefined ? fromRange(options.git, options)
    : options[Option.DIFF_FILE] !== undefined ? fromSavedDiff(options)
    : PR_NUMBER.test(pullRequest) ? fromPullRequest(pullRequest, options)
    : refusePullRequest(pullRequest);
  const parsed = parseDiff(source.diff);
  if (parsed.length === 0) throw new UserError(source.diff.trim() ? "no change found: the text is not a git diff" : "the diff is empty: there is nothing to show");

  const files = classify(parsed, config);
  const { headText, headTextSkipped } = source.readHead
    ? collectHeadText(files.map((file) => ({ ...file, meta: { kind: file.kind } })), source.readHead) : { headText: null, headTextSkipped: [] };
  const facts = collectFacts(files, headText);
  const order = readingOrder(files, facts, config.readingOrder);
  if (source.blameAt) facts.push(...blameFacts(files, order, source.blameAt));
  const intent = collectIntent({ ...source, spec: options.spec, shortName: source.specName ?? shortName(source.headName), specFolders: config.specFolders });
  const sum = (countOf) => files.reduce((total, file) => total + countOf(file), 0);

  return {
    kind: REPORT_KIND, schemaVersion: SCHEMA_VERSION, generatedAt: new Date().toISOString(), repo: source.repo,
    config: { path: config.path, ...(config.path ? {} : { note: "no config file: built-in defaults" }), readingOrder: config.readingOrder },
    pr: { ...(source.pr ?? describeLocal(source)), additions: sum((file) => file.additions), deletions: sum((file) => file.deletions), filesChanged: files.length },
    intent, attention: null, whatItDoes: null, plain: null, explains: [], unexplained: [], unmatched: [], claims: [], fileNotes: {},
    files, items: facts, order, orderRule: ORDER_RULE,
    changeMap: attempt(() => importMap(files, headText, config.readingOrder)), headText, headTextSkipped,
  };
}

function refusePullRequest(name) { throw new UserError(`the pull request must be a number, got "${name}"`); }

export function countReading(report) {
  const lines = (files) => files.reduce((total, file) => total + file.additions + file.deletions, 0);
  const noise = report.files.filter((file) => file.kind === Kind.NOISE);
  return { noiseFiles: noise.length, noiseLines: lines(noise), readLines: lines(report.files) - lines(noise) };
}
