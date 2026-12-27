// The rules for the notes a model writes. Every rule adds to one list of problems, so a single run shows all of them.

import { Change, DOT, Intent, Kind, MAX_SOURCE_CHARS, NEWLINE, SPACE, Severity, Side, linesOf } from "./lib.mjs";
import { pairTests } from "./classify.mjs";
import { diagramKinds, diagramProblem } from "./diagrams.mjs";

const Limit = Object.freeze({
  SUMMARY: 500, IDEA_TITLE: 60, IDEA_TEXT: 240, WHAT: 600, HAPPENED: 240, LEVEL_WHY: 320, CLAIM: 400, ITEM_TITLE: 140, ITEM_WHY: 500,
  FILE_NOTE: 700, WHY: 400, POINT: 240, CHAPTER_TITLE: 80, CHAPTER_TEXT: 240, DIAGRAM_TITLE: 80, DIAGRAM_CAPTION: 240, SHAPE_TITLE: 80,
});
const Most = Object.freeze({ IDEAS: 4, ITEMS: 8, POINTS: 6, CHAPTERS: 6, DIAGRAMS: 2, SHAPES: 3, SHAPE_LINES: 30 });
const FEWEST_IDEAS = 2;
const FEWEST_QUOTE_CHARS = 4;
const FEWEST_CODE_CHARS = 3;
const LONG_NOTE_CHARS = 160;
const LEVELS = Object.freeze(["critical", Severity.HIGH, Severity.MEDIUM, Severity.LOW]);
const SHAPE_KINDS = Object.freeze(["call-tree", "schema", "types", "pseudocode", "component-tree", "file-tree", "contract"]);
const PLAIN_TEXT = "text";
const LIST_LINE = /^\s*- /m;
const SPACES = /\s+/g;
const FIELDS = Object.freeze({
  notes: ["attention", "whatItDoes", "plain", "why", "points", "shape", "chapters", "diagrams", "changeMap", "explains", "claims", "items", "fileNotes"],
  attention: ["level", "whatHappened", "why", "file", "line", "code", "side"],
  plain: ["summary", "ideas"], idea: ["title", "text"], explains: ["quote", "files"],
  claim: ["quote", "file", "line", "code", "side", "note"], item: ["severity", "file", "line", "code", "side", "title", "why"],
  chapter: ["title", "description", "files"], shape: ["title", "kind", "lang", "code"], diagram: ["title", "kind", "mermaid", "caption"],
});

const Place = Object.freeze({
  NOTES: "notes", ATTENTION: "attention", PLAIN: "plain", WHAT: "whatItDoes", WHY: "why", POINTS: "points", SHAPE: "shape", CHAPTERS: "chapters",
  DIAGRAMS: "diagrams", MAP: "changeMap", EXPLAINS: "explains", CLAIMS: "claims", ITEMS: "items", FILE_NOTES: "fileNotes",
});
const Key = Object.freeze({
  FILE: "file", SIDE: "side", LINE: "line", CODE: "code", LEVEL: "level", WHATHAPPENED: "whatHappened", WHY: "why", SUMMARY: "summary", IDEAS: "ideas",
  TITLE: "title", TEXT: "text", QUOTE: "quote", FILES: "files", NOTE: "note", SEVERITY: "severity", DESCRIPTION: "description", KIND: "kind",
  CAPTION: "caption", MERMAID: "mermaid", LANG: "lang",
});
const Fault = Object.freeze({ MISSING: "missing", EMPTY: "empty" });
const sub = (place, name) => [place, name].join(DOT);
const nth = (place, at) => place + Bracket.OPEN + at + Bracket.CLOSE;
const Bracket = Object.freeze({ OPEN: "[", CLOSE: "]" });

// ---------- words a note may not use ----------

const WORD_EDGE = "\\b";
const VERDICT = new RegExp([
  "lgtm", "approved?", "approves", "exploitable", "ship it", "good to go", "no issues", "is secure", "verified safe", "ready to merge",
  "safe to (?:merge|ignore)", "nothing to (?:review|worry)", "no need to review", "looks (?:good|safe|fine|correct|harmless)",
  "(?:is|are|seems?) (?:safe|harmless)",
].map((phrase) => WORD_EDGE + phrase + WORD_EDGE).join("|"), "i");

const PRODUCT = new Set([
  "iPhone", "iPad", "iPadOS", "iCloud", "iMac", "iTunes", "iMessage", "eBay", "JavaScript", "TypeScript", "CoffeeScript", "GitHub", "GitLab",
  "PlayStation", "YouTube", "PayPal", "LinkedIn", "WhatsApp", "WordPress", "PowerPoint", "OneDrive", "SharePoint", "FaceTime", "AirPods",
  "AirDrop", "MacBook", "DevOps", "McDonald", "SoundCloud", "DuckDuckGo", "BlackBerry",
]);
const BACKTICK = "`";
const WORD = /[\w$@./()-]+/g;
const EDGE_MARKS = /^[.(-]+|(?:[.-]|\((?!\)))+$|(?<!\()\)+$/g;
const PLURAL = /s$/;
const PARTS = /[-/.()]+/;
const FRAMEWORK = /^[A-Z][A-Za-z]*\.js$/;
const CODE_NAMES = Object.freeze([
  /\/.*\.[A-Za-z]\w*$/, /^\.?[\w@-][\w.@-]*\.(?:[cm]?[jt]sx?|py|go|rs|rb|java|kt|swift|cs|cpp|php|sql|json|ya?ml|toml|md|sh|s?css|html|vue|svelte|lock)$/,
  /\w_\w/, /\w\(\)/,
]);
const CAMEL = /^[a-z]\w*?[A-Z][a-z]/;
const PASCAL = /^(?:[A-Z][a-z0-9]+){2,}/;
const FEWEST_CAMEL_CHARS = 6;

const isJoined = (part) => !PRODUCT.has(part) && !PRODUCT.has(part.replace(PLURAL, "")) && ((part.length >= FEWEST_CAMEL_CHARS && CAMEL.test(part)) || PASCAL.test(part));

// The first code name in a text meant for a person who does not program, or null.
function codeName(text) {
  if (text.includes(BACKTICK)) return BACKTICK;
  for (const match of text.match(WORD) ?? []) {
    const word = match.replace(EDGE_MARKS, "");
    if (FRAMEWORK.test(word)) continue;
    if (CODE_NAMES.some((form) => form.test(word)) || word.split(PARTS).some(isJoined)) return word;
  }
  return null;
}

// ---------- the checker ----------

const LINK = /\[([^\]\n]+)\]\(((?:[^()\n]|\([^()\n]*\))+)\)/g;
const LINE_TAIL = /^(.*):(\d+)$/s;
const flat = (text) => text.replace(SPACES, SPACE).trim();
const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const isLine = (value) => Number.isInteger(value) && value > 0;

export function checkNotes(notes, report) {
  const problems = [], warnings = [];
  const wrong = (place, what) => { problems.push(`${place}: ${what}`); return null; };
  const warn = (place, what) => warnings.push(`warn: ${place}: ${what}`);

  const files = new Map(report.files.map((file) => [file.path, file]));
  const pairs = pairTests(report.files);
  const readable = report.files.filter((file) => file.kind !== Kind.NOISE);
  const visible = new Map();   // path -> { old, new }: line number to text
  const linesAt = (path, side) => {
    if (!visible.has(path)) {
      const lines = linesOf(files.get(path));
      visible.set(path, {
        [Side.OLD]: new Map(lines.filter((line) => line.t !== Change.ADD).map((line) => [line.o, line.s])),
        [Side.NEW]: new Map(lines.filter((line) => line.t !== Change.DEL).map((line) => [line.n, line.s])),
      });
    }
    return visible.get(path)[side];
  };

  // ----- one value -----
  function object(place, value, fields) {
    if (!isObject(value)) return wrong(place, "must be an object");
    for (const name of Object.keys(value)) if (!fields.includes(name)) warn(place, `unknown field "${name}", it is not used`);
    return value;
  }
  function list(place, value, most = Infinity) {
    if (value === undefined || value === null) return [];
    if (!Array.isArray(value)) return wrong(place, "must be a list") ?? [];
    if (value.length > most) wrong(place, `${value.length} entries, at most ${most}`);
    return value;
  }
  const objects = (place, value, fields, most) => list(place, value, most)
    .map((entry, at) => ({ at: nth(place, at), entry: object(nth(place, at), entry, fields) })).filter(({ entry }) => entry);
  function words(place, value, most, { optional = false } = {}) {
    if (value === undefined || value === null) return optional ? null : wrong(place, Fault.MISSING);
    if (typeof value !== "string") return wrong(place, "must be a text");
    if (!value.trim()) return optional ? null : wrong(place, Fault.EMPTY);
    if (value.length > most) wrong(place, `${value.length} characters, at most ${most}`);
    const verdict = VERDICT.exec(value);
    if (verdict) wrong(place, `contains "${verdict[0]}": describe the change, give no verdict on it`);
    return value;
  }
  function plainWords(place, value, most) {
    const text = words(place, value, most);
    const name = text && codeName(text);
    if (name) wrong(place, `contains "${name}": use plain words, no code names`);
    return text;
  }
  function choice(place, value, allowed) {
    return allowed.includes(value) ? value : wrong(place, `must be one of ${allowed.join(", ")}`);
  }
  function path(place, value) {
    if (typeof value !== "string" || !value) return wrong(place, "must name a changed file");
    return files.has(value) ? value : wrong(place, `"${value}" is not in the diff`);
  }

  const authorTexts = report.intent.sources.map((source) => flat(source.text));
  const wasCut = report.intent.sources.some((source) => source.text.length >= MAX_SOURCE_CHARS);
  function quote(place, value, most = Infinity) {
    if (typeof value !== "string") return wrong(place, "missing: give the author's exact words");
    const text = flat(value);
    if (text.length < FEWEST_QUOTE_CHARS) return wrong(place, `too short, at least ${FEWEST_QUOTE_CHARS} characters`);
    if (value.length > most) wrong(place, `${value.length} characters, at most ${most}`);
    if (authorTexts.some((source) => source.includes(text))) return value;
    return wrong(place, `the author did not write "${text}"${wasCut ? ` (a source was cut at ${MAX_SOURCE_CHARS} characters, words after the cut cannot be quoted)` : ""}`);
  }

  // A place in the diff. The code fragment proves that the writer looked at that very line.
  function pointer(place, { file, line, side = Side.NEW, code }) {
    const where = path(sub(place, Key.FILE), file);
    const onSide = choice(sub(place, Key.SIDE), side, Object.values(Side));
    if (!isLine(line)) wrong(sub(place, Key.LINE), "must be a line number");
    const isFragment = typeof code === "string" && flat(code).length >= FEWEST_CODE_CHARS;
    if (!isFragment) wrong(sub(place, Key.CODE), `must be a part of that line, at least ${FEWEST_CODE_CHARS} characters`);
    if (!where || !onSide || !isLine(line)) return null;
    const text = linesAt(where, onSide).get(line);
    if (text === undefined) return wrong(sub(place, Key.LINE), `line ${line} on the ${onSide} side of ${where} is not shown in the diff`);
    if (isFragment && !flat(text).includes(flat(code))) return wrong(sub(place, Key.CODE), `line ${line} of ${where} is \`${text.trim()}\``);
    return { file: where, line, side: onSide };
  }

  // ----- fields -----
  function attention(value) {
    if (value === undefined || value === null) return null;
    const place = Place.ATTENTION;
    const entry = object(place, value, FIELDS.attention);
    if (!entry) return null;
    const level = choice(sub(place, Key.LEVEL), entry.level, LEVELS);
    const happened = words(sub(place, Key.WHATHAPPENED), entry.whatHappened, Limit.HAPPENED), why = words(sub(place, Key.WHY), entry.why, Limit.LEVEL_WHY);
    const none = { file: null, line: null, side: null };
    const at = level === Severity.LOW && entry.file == null ? none : pointer(place, entry) ?? none;
    return { level, whatHappened: happened, why, ...at, code: entry.code ?? null };
  }

  function plain(value) {
    if (value === undefined || value === null) { warn(Place.PLAIN, "missing, so the page has no wording for people who do not program"); return null; }
    const place = Place.PLAIN;
    const entry = object(place, value, FIELDS.plain);
    if (!entry) return null;
    const summary = plainWords(sub(place, Key.SUMMARY), entry.summary, Limit.SUMMARY);
    const ideas = objects(sub(place, Key.IDEAS), entry.ideas, FIELDS.idea)
      .map(({ at, entry: idea }) => ({ title: plainWords(sub(at, Key.TITLE), idea.title, Limit.IDEA_TITLE), text: plainWords(sub(at, Key.TEXT), idea.text, Limit.IDEA_TEXT) }));
    const count = Array.isArray(entry.ideas) ? entry.ideas.length : 0;
    if (count < FEWEST_IDEAS || count > Most.IDEAS) wrong(sub(place, Key.IDEAS), `${count} ideas, give ${FEWEST_IDEAS} to ${Most.IDEAS}`);
    return { summary, ideas };
  }

  function explains(value) {
    const entries = objects(Place.EXPLAINS, value, FIELDS.explains).map(({ at, entry }) => {
      const said = quote(sub(at, Key.QUOTE), entry.quote);
      if (!Array.isArray(entry.files)) wrong(sub(at, Key.FILES), "missing: give a list of changed files, empty when the diff does not show it");
      return { quote: said, files: list(sub(at, Key.FILES), entry.files).map((file, index) => path(nth(sub(at, Key.FILES), index), file)).filter(Boolean) };
    });
    if (!entries.length && report.intent.status !== Intent.UNKNOWN && readable.length) wrong(Place.EXPLAINS, "missing: tie the author's words to the files they explain");
    return entries;
  }

  function claims(value) {
    const entries = objects(Place.CLAIMS, value, FIELDS.claim);
    if (entries.length && report.intent.status === Intent.UNKNOWN) wrong(Place.CLAIMS, "the author stated no intent, so there is no claim to check");
    return entries.map(({ at, entry }) => {
      const claim = { quote: quote(sub(at, Key.QUOTE), entry.quote), note: words(sub(at, Key.NOTE), entry.note, Limit.CLAIM, { optional: true }) };
      if (entry.file == null) {
        if (entry.line != null) wrong(sub(at, Key.FILE), "missing, but a line is given");
        return claim;
      }
      if (entry.line == null) return { ...claim, file: path(sub(at, Key.FILE), entry.file) };
      return { ...claim, ...pointer(at, entry), code: entry.code };
    });
  }

  const pointers = (value) => objects(Place.ITEMS, value, FIELDS.item, Most.ITEMS).map(({ at, entry }) => ({
    severity: choice(sub(at, Key.SEVERITY), entry.severity, Object.values(Severity)),
    ...pointer(at, entry), text: words(sub(at, Key.TITLE), entry.title, Limit.ITEM_TITLE), why: words(sub(at, Key.WHY), entry.why, Limit.ITEM_WHY),
  }));

  function fileNotes(value) {
    if (value === undefined || value === null) return {};
    if (!isObject(value)) return wrong(Place.FILE_NOTES, "must be an object of path to text") ?? {};
    return Object.fromEntries(Object.entries(value).map(([file, text]) => {
      const place = `fileNotes, ${file}`;
      path(place, file);
      if (words(place, text, Limit.FILE_NOTE) && text.length > LONG_NOTE_CHARS && !LIST_LINE.test(text)) warn(place, "a long text without a list: put the details in lines that start with a dash");
      return [file, text];
    }));
  }

  function points(value) {
    return list(Place.POINTS, value, Most.POINTS).map((entry, index) => {
      const place = nth(Place.POINTS, index);
      const text = words(place, entry, Limit.POINT);
      for (const [, , target] of (text ?? "").matchAll(LINK)) {
        if (files.has(target)) continue;
        const [, file, line] = LINE_TAIL.exec(target) ?? [];
        if (!files.has(file)) wrong(place, `the link to "${target}" does not lead to a changed file`);
        else if (!linesAt(file, Side.NEW).has(Number(line))) wrong(place, `line ${line} on the new side of ${file} is not shown in the diff`);
      }
      return text;
    });
  }

  function chapters(value) {
    const placed = new Map();
    const entries = objects(Place.CHAPTERS, value, FIELDS.chapter, Most.CHAPTERS).map(({ at, entry }) => {
      const title = words(sub(at, Key.TITLE), entry.title, Limit.CHAPTER_TITLE);
      const description = words(sub(at, Key.DESCRIPTION), entry.description, Limit.CHAPTER_TEXT, { optional: true });
      if (!Array.isArray(entry.files)) wrong(sub(at, Key.FILES), "missing: give a list of changed files");
      const inside = list(sub(at, Key.FILES), entry.files).flatMap((file, index) => {
        const place = nth(sub(at, Key.FILES), index);
        const known = path(place, file);
        if (!known) return [];
        if (files.get(known).kind === Kind.NOISE) wrong(place, `${known} is collapsed as noise and has no place in a chapter`);
        if (placed.has(known)) wrong(place, `${known} is already in ${placed.get(known)}`);
        placed.set(known, at);
        return [known];
      });
      return { title, description, files: inside };
    });
    if (!entries.length) return [];
    const left = readable.filter(({ path: file }) => !placed.has(file));
    for (const { path: file } of left) if (!pairs.has(file)) wrong(Place.CHAPTERS, `${file} is in no chapter`);
    const testsOf = (source) => left.map(({ path: file }) => file).filter((file) => pairs.get(file) === source);
    return entries.map((chapter) => ({ ...chapter, files: chapter.files.flatMap((file) => [file, ...testsOf(file)]) }));
  }

  function diagrams(value) {
    return objects(Place.DIAGRAMS, value, FIELDS.diagram, Most.DIAGRAMS).map(({ at, entry }) => {
      const title = words(sub(at, Key.TITLE), entry.title, Limit.DIAGRAM_TITLE), kind = choice(sub(at, Key.KIND), entry.kind, diagramKinds);
      const caption = words(sub(at, Key.CAPTION), entry.caption, Limit.DIAGRAM_CAPTION, { optional: true });
      const mermaid = words(sub(at, Key.MERMAID), entry.mermaid, Infinity);
      const problem = kind && mermaid && diagramProblem(kind, mermaid);
      if (problem) wrong(sub(at, Key.MERMAID), problem);
      return { title, kind, mermaid, caption };
    });
  }

  function shape(value) {
    return objects(Place.SHAPE, value, FIELDS.shape, Most.SHAPES).map(({ at, entry }) => {
      const title = words(sub(at, Key.TITLE), entry.title, Limit.SHAPE_TITLE), kind = choice(sub(at, Key.KIND), entry.kind, SHAPE_KINDS);
      const { code, lang = PLAIN_TEXT } = entry;
      if (typeof lang !== "string") wrong(sub(at, Key.LANG), "must be a text");
      if (typeof code !== "string" || !code.trim()) wrong(sub(at, Key.CODE), "missing or empty");
      else if (code.trimEnd().split(NEWLINE).length > Most.SHAPE_LINES) wrong(sub(at, Key.CODE), `${code.trimEnd().split(NEWLINE).length} lines, at most ${Most.SHAPE_LINES}`);
      return { title, kind, lang, code };
    });
  }

  if (!object(Place.NOTES, notes, FIELDS.notes)) return { problems, warnings, fields: null };
  if (notes.changeMap != null && typeof notes.changeMap !== "boolean") wrong(Place.MAP, "must be true or false");
  const said = explains(notes.explains);
  const fields = {
    attention: attention(notes.attention), whatItDoes: words(Place.WHAT, notes.whatItDoes, Limit.WHAT), plain: plain(notes.plain),
    why: notes.why == null ? null : quote(Place.WHY, notes.why, Limit.WHY), points: points(notes.points), shape: shape(notes.shape),
    chapters: chapters(notes.chapters), diagrams: diagrams(notes.diagrams), showChangeMap: notes.changeMap !== false,
    explains: said, claims: claims(notes.claims), fileNotes: fileNotes(notes.fileNotes),
    ...unexplainedFiles(said, readable, pairs), pointers: pointers(notes.items),
  };
  return { problems, warnings, fields };
}

function unexplainedFiles(explains, readable, pairs) {
  const quoted = new Set(explains.flatMap((entry) => entry.files));
  const isCovered = (path) => quoted.has(path) || quoted.has(pairs.get(path));
  return { unexplained: readable.map((file) => file.path).filter((path) => !isCovered(path)), unmatched: explains.filter((entry) => !entry.files.length).map((entry) => entry.quote) };
}
