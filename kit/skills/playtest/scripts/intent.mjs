// Collects the words the author wrote about the change, strongest source first.

import { readdirSync } from "node:fs";
import { isAbsolute, join, relative } from "node:path";
import { DOT, Intent, MAX_SOURCE_CHARS, NEWLINE, baseName, readText } from "./lib.mjs";
import { matcher } from "./config.mjs";

const Source = Object.freeze({ SPEC: "spec", DESCRIPTION: "description", ISSUE: "issue", COMMITS: "commits", TITLE: "title" });
const STRONG = new Set([Source.DESCRIPTION, Source.ISSUE, Source.COMMITS]);
const PARAGRAPH = "\n\n";

const CONVENTIONAL_PREFIX = /^\w+(?:\([^)]*\))?!?:\s*/;
const WORDS = /[\p{L}\p{N}_-]+/gu;
const EMPTY_WORDS = new Set([
  "wip", "fix", "fixes", "fixed", "update", "updates", "updated", "change", "changes", "changed", "misc", "tmp", "temp", "minor", "cleanup",
  "clean", "up", "tweak", "tweaks", "tweaked", "test", "tests", "testing", "draft", "drafts", "stuff", "more", "some", "and", "the", "a",
]);
const MIN_WORDS = 2;

export function saysSomething(title) {
  const words = title.replace(CONVENTIONAL_PREFIX, "").toLowerCase().match(WORDS) ?? [];
  return words.filter((word) => !EMPTY_WORDS.has(word)).length >= MIN_WORDS;
}

const ISSUE_NUMBER = /(?:^|[\s(])#(\d+)/g;
export const issueNumbers = (commits) => [...new Set(commits.flatMap(({ subject, body }) =>
  [...`${subject}${NEWLINE}${body}`.matchAll(ISSUE_NUMBER)].map(([, number]) => Number(number))))];

// ---------- the spec ----------

const MARKDOWN = Object.freeze(["*.{md,mdx}"]);
const isMarkdown = matcher(MARKDOWN);
const MIN_NAME_CHARS = 4;
const MAX_SPECS = 3;

function filesUnder(folder) {
  try {
    return readdirSync(folder, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))
      .flatMap((entry) => (entry.isDirectory() ? filesUnder(join(folder, entry.name)) : entry.isFile() ? [join(folder, entry.name)] : []));
  } catch { return []; }
}

const findSpecs = (folders, name) => (name.length < MIN_NAME_CHARS ? [] : folders.flatMap(filesUnder)
  .filter((path) => isMarkdown(path) && baseName(path).toLowerCase().includes(name)).slice(0, MAX_SPECS));

// The report goes to other people: a path outside the project is shown by its name alone.
function shownPath(path) {
  const inside = relative(process.cwd(), path);
  return inside.startsWith(DOT + DOT) || isAbsolute(inside) ? baseName(path) : inside;
}

// ---------- all sources ----------

export function collectIntent({ title, body, issues, commits, spec, shortName, specFolders }) {
  const specs = (spec ? [spec] : findSpecs(specFolders, shortName))
    .map((path) => ({ type: Source.SPEC, source: shownPath(path), text: readText(path, "the spec") }));
  const messages = commits.map(({ subject, body: text }) => ({ subject: subject.trim(), text: text.trim() })).filter((commit) => commit.text || commit.subject !== title.trim());
  const telling = commits.some((commit) => commit.body.trim() || saysSomething(commit.subject));
  const sources = [
    ...specs,
    { type: Source.DESCRIPTION, source: "description of the change", text: body },
    ...issues.map((issue) => ({ type: Source.ISSUE, source: `issue #${issue.number}`, text: [issue.title, issue.body].filter(Boolean).join(PARAGRAPH) })),
    { type: Source.COMMITS, source: "commit messages", text: telling ? messages.map((commit) => [commit.subject, commit.text].filter(Boolean).join(PARAGRAPH)).join(PARAGRAPH) : "" },
    { type: Source.TITLE, source: "title of the change", text: title },
  ].map((source) => ({ ...source, text: source.text.trim().slice(0, MAX_SOURCE_CHARS) })).filter((source) => source.text);

  const has = (test) => sources.some(({ type }) => test(type));
  const status = has((type) => type === Source.SPEC) ? Intent.SPEC : has((type) => STRONG.has(type)) ? Intent.DESCRIBED : saysSomething(title) ? Intent.TITLE : Intent.UNKNOWN;
  return { status, sources };
}
