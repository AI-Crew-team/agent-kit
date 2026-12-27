"use strict";
// The page of one report. It shows what the report holds and judges nothing.
//
// Everything in a report can be hostile. Text becomes markup in one place only, the builder below: a child or an attribute
// is escaped unless it is a Markup object, and only the builder and the drawings made by render.mjs give Markup objects.

// ---------- markup ----------

class Markup { constructor(html) { this.html = html; } }

const ENTITIES = Object.freeze({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" });
const SPECIAL = /[&<>"]/g;
const SPACE = " ";
const EQUALS = '="';
const QUOTE = '"';
const Tag = Object.freeze({ OPEN: "<", CLOSE: "</", END: ">" });
const VOID = new Set(["input", "br", "col"]);
const escapeText = (value) => String(value).replace(SPECIAL, (mark) => ENTITIES[mark]);
const isEmpty = (value) => value === null || value === undefined || value === false || value === "";

function put(child) {
  if (isEmpty(child)) return "";
  if (Array.isArray(child)) return child.map(put).join("");
  return child instanceof Markup ? child.html : escapeText(child);
}

function attributesOf(attributes, classes) {
  const all = { ...attributes, class: [...classes, attributes?.class].filter(Boolean).join(SPACE) };
  return Object.entries(all).map(([name, value]) => (isEmpty(value) ? "" : value === true ? SPACE + name : SPACE + name + EQUALS + escapeText(value) + QUOTE)).join("");
}

// h.section.row({ id }, child, child): the element, its classes, its attributes or null, its children.
const makers = new Map();
function element(name, classes) {
  const key = [name, ...classes].join(SPACE);
  if (!makers.has(key)) {
    const make = (attributes, ...children) => {
      const open = Tag.OPEN + name + attributesOf(attributes, classes) + Tag.END;
      return new Markup(VOID.has(name) ? open : open + children.map(put).join("") + Tag.CLOSE + name + Tag.END);
    };
    makers.set(key, new Proxy(make, { get: (_, next) => element(name, [...classes, next]) }));
  }
  return makers.get(key);
}
const h = new Proxy({}, { get: (_, name) => element(name, []) });

// ---------- the report ----------

const Id = Object.freeze({ APP: "app", REPORT: "report", NAV: "contents", MAIN: "main", VIEWED_COUNT: "viewed-count" });
const app = document.getElementById(Id.APP);
const root = document.documentElement;
const { report, drawings } = JSON.parse(document.getElementById(Id.REPORT).textContent);

const Kind = Object.freeze({ TEST: "test", NOISE: "noise" });
const Status = Object.freeze({ ADDED: "added", DELETED: "deleted", RENAMED: "renamed" });
const Line = Object.freeze({ ADD: "add", DEL: "del", CTX: "ctx" });
const Severity = Object.freeze({ HIGH: "high", MEDIUM: "medium", LOW: "low" });
const SEVERITIES = Object.freeze([Severity.HIGH, Severity.MEDIUM, Severity.LOW]);
const FILLED = "filled";
const LEVELS = Object.freeze(["low", "medium", "high", "critical"]);
const UNKNOWN_INTENT = "UNKNOWN";
const NOT_JUDGED = "Not judged";
const MAX_SOURCE_CHARS = 20000;
const LINE_BREAK = "\n";
const SLASH = "/";

const files = report.files;
const indexOf = new Map(files.map((file, index) => [file.path, index]));
const isNoted = !isEmpty(report.whatItDoes);
const hasPlain = Boolean(report.plain);
const noteOf = (path) => (Object.hasOwn(report.fileNotes, path) ? report.fileNotes[path] : "");
const sourceOf = new Map(report.order.filter((entry) => entry.pairedWith).map((entry) => [entry.path, entry.pairedWith]));
const itemsOf = new Map(files.map((file) => [file.path, []]));
for (const item of report.items) itemsOf.get(item.file)?.push(item);
const topSeverity = (path) => SEVERITIES.find((severity) => itemsOf.get(path).some((item) => item.severity === severity));

const LOCALE = "en";
const Noun = Object.freeze({
  FILE: ["file", "files"], LINE: ["line", "lines"], POINTER: ["pointer", "pointers"], LOW: ["low pointer", "low pointers"], HIDDEN: ["hidden line", "hidden lines"],
});
const count = (number, [one, many]) => [number.toLocaleString(LOCALE), number === 1 ? one : many].join(SPACE);
const nameOf = (path) => path.slice(path.lastIndexOf(SLASH) + 1);
const folderOf = (path) => path.slice(0, path.lastIndexOf(SLASH) + 1);

// The notes' chapters, or two groups made from the pointers.
function makeChapters() {
  if (report.chapters?.length) return report.chapters;
  const readable = report.order.filter((entry) => files[indexOf.get(entry.path)].kind !== Kind.NOISE).map((entry) => entry.path);
  const isHigh = (path) => topSeverity(path) === Severity.HIGH;
  const lifted = new Set(readable.filter((path) => isHigh(path) || isHigh(sourceOf.get(path) ?? path)).flatMap((path) => [path, sourceOf.get(path)]));
  const first = readable.filter((path) => lifted.has(path) || lifted.has(sourceOf.get(path))), rest = readable.filter((path) => !first.includes(path));
  if (!first.length || !rest.length) return readable.length ? [{ title: "All files in reading order", files: readable }] : [];
  return [{ title: "Files with a high pointer", files: first }, { title: "The other files", files: rest }];
}
const chapters = makeChapters();
const noise = report.order.map((entry) => files[indexOf.get(entry.path)]).filter((file) => file.kind === Kind.NOISE);
const stepOf = new Map(chapters.flatMap((chapter) => chapter.files).map((path, at) => [path, at + 1]));

// What the script looks for in its own markup.
const Pick = Object.freeze({
  GAP: "tr.gap", GAP_BUTTONS: ".gap_buttons", REVEAL: "[data-reveal]", CARD: "article.card", BODY: ".card_body", FOLD: "[data-fold]", PIN: "[data-pin]",
  WORDS: "[data-set-words]", MENU: "button[data-menu]", COVER: "[data-close-menu]", THEME: "[data-theme-button]", LINK: "a[href]", SECTIONS: "a[data-section]",
  FILE_LINKS: "nav a[title]", FIRST_LINK: "nav#contents a", VIEWED: "[data-viewed]", DETAILS: "details",
});
const Label = Object.freeze({
  VIEWED: "Viewed", DRAFT: "draft", CONTENTS: "Contents", VIEW: "View", OVERVIEW: "Overview", WORDING: "Wording", DARK: "Dark",
});
const CURRENT_PAGE = "page";
const NO_REFERRER = "noreferrer";

// ---------- addresses ----------

// #read/f3-n42: the view, then the id of a section, a chapter, a file or a line. Anything else opens the default view.
const View = Object.freeze({ READ: "read", DIFF: "diff" });
const ADDRESS = /^#(read|diff)(?:\/([a-z][a-z0-9-]*))?$/;
const LINE_ID = /^(f\d+)-[no]\d+$/;
const WEB_LINK = /^https?:\/\//i;
const ID_JOINT = "-";
const ADDRESS_START = "#";
const OLD_SIDE = "old";
const LINE_JOINT = ":";
const Prefix = Object.freeze({ FILE: "f", CHAPTER: "chapter", NEW_LINE: "n", OLD_LINE: "o" });

function readAddress() {
  const [, view, id] = ADDRESS.exec(location.hash) ?? [];
  return { view: view ?? View.READ, id: id ?? null };
}
const fileId = (path) => Prefix.FILE + indexOf.get(path);
const lineId = (path, side, line) => [fileId(path), side + line].join(ID_JOINT);
const address = (id, view = state.view) => ADDRESS_START + view + SLASH + id;

function placeOf({ file, line, side }) {
  if (!indexOf.has(file)) return null;
  if (!line) return fileId(file);
  const isOld = side === OLD_SIDE;
  const found = isOld && files[indexOf.get(file)].hunks.flatMap((hunk) => hunk.lines).find((each) => each.o === line);
  return found?.n ? lineId(file, Prefix.NEW_LINE, found.n) : lineId(file, isOld ? Prefix.OLD_LINE : Prefix.NEW_LINE, line);
}
function linkTo(place, label = null) {
  const id = placeOf(place);
  const shown = label ?? (place.line ? [place.file, place.line].join(LINE_JOINT) : place.file);
  return id ? h.a.path({ href: address(id) }, shown) : h.span.path(null, shown);
}

// ---------- text with a little Markdown ----------

const INLINE = /`([^`\n]+)`|\*\*([^\n]+?)\*\*|\[([^\]\n]+)\]\(((?:[^()\n]|\([^()\n]*\))+)\)/g;
const LINE_TAIL = /^(.*):(\d+)$/s;
const LIST_MARK = /^\s*[-*] /;
const ALL_FORMS = Object.freeze({ bold: true, links: true });
const CODE_ONLY = Object.freeze({ bold: false, links: false });

function inline(text, forms = ALL_FORMS) {
  const parts = [];
  let from = 0;
  for (const match of text.matchAll(INLINE)) {
    const [whole, code, bold, label, target] = match;
    parts.push(text.slice(from, match.index));
    if (code !== undefined) parts.push(h.code(null, code));
    else if (bold !== undefined) parts.push(forms.bold ? h.strong(null, inline(bold, forms)) : whole);
    else parts.push(forms.links ? notedLink(label, target) : whole);
    from = match.index + whole.length;
  }
  return [...parts, text.slice(from)];
}

// A link in a note may lead only to a file of this diff. Any other target leaves its words as text.
function notedLink(label, target) {
  if (indexOf.has(target)) return linkTo({ file: target }, label);
  const [, file, line] = LINE_TAIL.exec(target) ?? [];
  return indexOf.has(file) ? linkTo({ file, line: Number(line) }, label) : label;
}

function blocks(text) {
  const out = [];
  let list = [], words = [];
  const close = () => {
    if (list.length) out.push(h.ul(null, list.map((entry) => h.li(null, inline(entry)))));
    if (words.length) out.push(h.p(null, inline(words.join(SPACE))));
    list = []; words = [];
  };
  for (const line of text.split(LINE_BREAK)) {
    if (LIST_MARK.test(line)) { if (words.length) close(); list.push(line.replace(LIST_MARK, "")); }
    else if (!line.trim()) close();
    else { if (list.length) close(); words.push(line.trim()); }
  }
  close();
  return out;
}

// ---------- what the browser remembers ----------

const Key = Object.freeze({ THEME: "overview:theme", WORDS: "overview:words", VIEWED: "overview:viewed" });
const Theme = Object.freeze({ LIGHT: "light", DARK: "dark" });
const Words = Object.freeze({ PLAIN: "plain", CODE: "code" });
const NOTHING_VIEWED = "[]";
const HASH_START = 5381;
const HASH_STEP = 33;
const HASH_SIZE = 4294967296;
const HASH_DIGITS = 36;

const recall = (key) => { try { return localStorage.getItem(key); } catch { return null; } };
const remember = (key, value) => { try { localStorage.setItem(key, value); } catch { /* storage is off: the page works without it */ } };

// A saved diff has no commit to name, so its own content does it.
function contentHash() {
  const text = JSON.stringify(files.map((file) => [file.path, file.additions, file.deletions, file.hunks.map((hunk) => hunk.header)]));
  let hash = HASH_START;
  for (let at = 0; at < text.length; at++) hash = (hash * HASH_STEP + text.charCodeAt(at)) % HASH_SIZE;
  return hash.toString(HASH_DIGITS);
}
const viewedKey = [Key.VIEWED, report.repo ?? "", report.pr.number, report.pr.headSha ?? contentHash()].join(LINE_JOINT);

function recallViewed() {
  try {
    const paths = JSON.parse(recall(viewedKey) ?? NOTHING_VIEWED);
    return new Set(Array.isArray(paths) ? paths.filter((path) => indexOf.has(path)) : []);
  } catch { return new Set(); }
}

const state = {
  view: readAddress().view,
  words: hasPlain && recall(Key.WORDS) !== Words.CODE ? Words.PLAIN : Words.CODE,
  viewed: recallViewed(),
};

// ---------- code colours ----------

const Style = Object.freeze({ COMMENT: "tok_comment", STRING: "tok_string", NUMBER: "tok_number", KEYWORD: "tok_keyword" });
const TOKENS = Object.freeze({
  slash: /(\/\/.*|\/\*.*?(?:\*\/|$))|("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`)|\b(\d[\w.]*)\b|\b([a-zA-Z_]+)\b/g,
  hash: /(#.*)|("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')|\b(\d[\w.]*)\b|\b([a-zA-Z_]+)\b/g,
  dash: /(--.*)|('(?:[^']|'')*'|"[^"]*")|\b(\d[\w.]*)\b|\b([a-zA-Z_]+)\b/g,
});
const LANGUAGE = new Map([
  ...["js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts", "vue", "svelte", "go", "java", "kt", "cs", "rs", "swift", "scala", "php", "json", "jsonc", "css", "scss"].map((end) => [end, TOKENS.slash]),
  ...["py", "rb", "sh", "yml", "yaml", "toml"].map((end) => [end, TOKENS.hash]), ["sql", TOKENS.dash],
]);
const KEYWORDS = new Set(("abstract and as async await break case catch class const continue def default defer delete do elif else enum except export extends "
  + "false final finally fn for from func function if impl implements import in instanceof interface is lambda let match mut new nil none not null "
  + "or package pass private protected pub public raise return self static struct super switch this throw true try type typeof undefined use var void when "
  + "where while with yield alter add begin by column commit create delete drop foreign group index insert into join key primary references select set table update values").split(SPACE));
const MAX_COLOURED_CHARS = 400;
const FILE_END = ".";
const LOCK_NAMES = /(?:^|[-.])lock(?:\.|$)/;

function languageOf(path) {
  const name = nameOf(path);
  return LOCK_NAMES.test(name) ? undefined : LANGUAGE.get(name.slice(name.lastIndexOf(FILE_END) + 1).toLowerCase());
}
function coloured(text, language) {
  if (!language || text.length > MAX_COLOURED_CHARS) return text;
  const parts = [];
  let from = 0;
  for (const match of text.matchAll(language)) {
    const [whole, comment, string, number, word] = match;
    const style = comment ? Style.COMMENT : string ? Style.STRING : number ? Style.NUMBER : KEYWORDS.has(word.toLowerCase()) ? Style.KEYWORD : null;
    if (!style) continue;
    parts.push(text.slice(from, match.index), h.span[style](null, whole));
    from = match.index + whole.length;
  }
  return [...parts, text.slice(from)];
}

// ---------- the diff table ----------

const HUNK_NUMBERS = /^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/;
const Type = Object.freeze({ BUTTON: "button", CHECKBOX: "checkbox" });
const Role = Object.freeze({ REGION: "region", STATUS: "status", GROUP: "group" });
const Bool = Object.freeze({ YES: "true", NO: "false" });
const Part = Object.freeze({ WHY: "-why", BODY: "-body", TITLE: "-title" });
const Where = Object.freeze({ BEFORE: "beforebegin", AFTER: "afterend" });
const OPENED = "opened";
const STEP_LINES = 20;
const Reveal = Object.freeze({ ABOVE: "above", BELOW: "below", ALL: "all" });
const Place = Object.freeze({ TOP: "top", MIDDLE: "middle", END: "end" });
const SIGN = Object.freeze({ add: "+", del: "-", ctx: "" });
const COLUMNS = 3;

// The first old and new line of a hunk. With a count of 0 the header names the line before the hunk.
function hunkStart(hunk) {
  const [, old, oldCount, now, newCount] = HUNK_NUMBERS.exec(hunk.header).map(Number);
  return { old: oldCount === 0 ? old + 1 : old, now: newCount === 0 ? now + 1 : now };
}

// The stored text of a file, but only when it equals every line the diff shows on the new side.
const storedLines = new Map();
function headLines(file) {
  if (!storedLines.has(file)) {
    const text = report.headText && Object.hasOwn(report.headText, file.path) ? report.headText[file.path] : null;
    const lines = text?.split(LINE_BREAK) ?? null;
    if (lines?.at(-1) === "") lines.pop();
    const isSame = lines && file.hunks.every((hunk) => hunk.lines.every((line) => line.t === Line.DEL || lines[line.n - 1] === line.s));
    storedLines.set(file, isSame ? lines : null);
  }
  return storedLines.get(file);
}

const numberCell = (number) => h.td.number({ "data-number": number ?? "" });
function codeRow(file, type, old, now, text, extra = null, attributes = null) {
  const id = now ? lineId(file.path, Prefix.NEW_LINE, now) : lineId(file.path, Prefix.OLD_LINE, old);
  return h.tr[type]({ id, ...attributes }, numberCell(old), numberCell(now), h.td.code({ "data-sign": SIGN[type] },
    type !== Line.CTX && h.span.sr_only(null, type === Line.ADD ? "added: " : "removed: "), coloured(text, languageOf(file.path)), extra));
}

function pinnedRow(file, line, items) {
  const id = lineId(file.path, line.n ? Prefix.NEW_LINE : Prefix.OLD_LINE, line.n ?? line.o);
  const top = SEVERITIES.find((severity) => items.some((item) => item.severity === severity));
  const button = h.button.pin({ type: Type.BUTTON, class: top, "aria-expanded": Bool.NO, "aria-controls": id + Part.WHY, "data-pin": true }, severityMark(top), count(items.length, Noun.POINTER));
  return [codeRow(file, line.t, line.o, line.n, line.s, button), h.tr.remark({ id: id + Part.WHY, hidden: true }, h.td({ colspan: COLUMNS }, items.map((item) => pointerBody(item, false))))];
}

function gapButtons(from, to, place) {
  const hidden = to - from + 1;
  const button = (reveal, label) => h.button({ type: Type.BUTTON, "data-reveal": reveal }, label);
  if (hidden <= STEP_LINES) return button(Reveal.ALL, `Show ${count(hidden, Noun.HIDDEN)}`);
  return [
    place !== Place.TOP && button(Reveal.BELOW, `Show the next ${STEP_LINES}`),
    place !== Place.END && button(Reveal.ABOVE, `Show the previous ${STEP_LINES}`),
    button(Reveal.ALL, `Show all ${count(hidden, Noun.HIDDEN)}`),
  ];
}
const gapRow = (file, from, to, shift, place, context) => h.tr.gap(
  { "data-file": indexOf.get(file.path), "data-from": from, "data-to": to, "data-shift": shift, "data-place": place },
  h.td({ colspan: COLUMNS }, h.span.gap_buttons(null, gapButtons(from, to, place)), context && h.span.context(null, context)));

function diffTable(file) {
  const stored = file.status === Status.ADDED || file.status === Status.DELETED ? null : headLines(file);
  const pinned = new Map();
  for (const item of itemsOf.get(file.path)) {
    if (!item.line) continue;
    const id = placeOf(item);
    pinned.set(id, [...(pinned.get(id) ?? []), item]);
  }
  const rows = [];
  let nextNew = 1, shift = 0;
  for (const hunk of file.hunks) {
    const start = hunkStart(hunk);
    shift = start.now - start.old;
    if (stored && start.now > nextNew) rows.push(gapRow(file, nextNew, start.now - 1, shift, nextNew === 1 ? Place.TOP : Place.MIDDLE, hunk.context));
    else if (rows.length || hunk.context || start.now > 1) rows.push(h.tr.hunk(null, h.td({ colspan: COLUMNS }, h.span.context(null, `Line ${start.now} ${hunk.context}`))));
    nextNew = start.now;
    for (const line of hunk.lines) {
      const items = pinned.get(lineId(file.path, line.n ? Prefix.NEW_LINE : Prefix.OLD_LINE, line.n ?? line.o));
      rows.push(items ? pinnedRow(file, line, items) : codeRow(file, line.t, line.o, line.n, line.s));
      if (line.o) shift = (line.n ?? nextNew) - line.o;
      if (line.n) nextNew = line.n + 1;
    }
    shift = nextNew - (start.old + hunk.lines.filter((line) => line.o).length);
  }
  if (stored && nextNew <= stored.length) rows.push(gapRow(file, nextNew, stored.length, shift, Place.END));
  return h.div.scroller({ role: Role.REGION, tabindex: 0, "aria-label": `Changes in ${file.path}` }, h.table.code_table(null,
    h.caption.sr_only(null, "Old line number, new line number, code"), h.tbody(null, rows)));
}

const skipReasons = new Map((report.headTextSkipped ?? []).map(({ path, reason }) => [path, reason]));
function fileBody(file) {
  const loose = itemsOf.get(file.path).filter((item) => !item.line);
  const nothing = file.binary ? "A binary file. Its content is not shown." : file.status === Status.RENAMED ? "Only the name changed." : "No line changed: the file is empty, or only its mode changed.";
  return [
    loose.length > 0 && h.div.loose(null, loose.map((item) => pointerBody(item, false))),
    file.hunks.length ? diffTable(file) : h.p.quiet(null, nothing),
    skipReasons.has(file.path) && h.p.quiet(null, `Hidden lines cannot be opened: the file ${skipReasons.get(file.path)}.`),
  ];
}

// Opens lines of a gap row, on the side the button names, and moves the row's borders.
function openGap(button) {
  const row = button.closest(Pick.GAP);
  const file = files[Number(row.dataset.file)], [from, to, shift] = [row.dataset.from, row.dataset.to, row.dataset.shift].map(Number);
  const { reveal } = button.dataset;
  const first = reveal === Reveal.ABOVE ? Math.max(from, to - STEP_LINES + 1) : from;
  const last = reveal === Reveal.BELOW ? Math.min(to, from + STEP_LINES - 1) : to;
  const lines = headLines(file).slice(first - 1, last);
  const html = put(lines.map((text, at) => codeRow(file, Line.CTX, first + at - shift, first + at, text, null, { class: OPENED })));
  row.insertAdjacentHTML(reveal === Reveal.ABOVE ? Where.AFTER : Where.BEFORE, html);
  const [nextFrom, nextTo] = reveal === Reveal.ABOVE ? [from, first - 1] : [last + 1, to];
  if (nextFrom > nextTo) { row.remove(); focusOn(document.getElementById(lineId(file.path, Prefix.NEW_LINE, first))); return; }
  row.dataset.from = nextFrom; row.dataset.to = nextTo;
  row.querySelector(Pick.GAP_BUTTONS).innerHTML = put(gapButtons(nextFrom, nextTo, row.dataset.place));
  ([...row.querySelectorAll(Pick.REVEAL)].find((each) => each.dataset.reveal === reveal) ?? row.querySelector(Pick.REVEAL)).focus();
}

// ---------- pieces used in more than one place ----------

const SHAPES = Object.freeze({ high: "▲", medium: "◆", low: "●" });
const severityMark = (severity) => h.span.mark({ class: severity, "aria-hidden": Bool.YES }, SHAPES[severity]);
const severityLabel = (severity) => h.span.severity({ class: severity }, severityMark(severity), severity);
const MODEL = "model";
const ORIGINS = Object.freeze({ fact: "Computed from the diff", model: "Pointed out by the model", map: "No stated reason" });
const lineCounts = (file) => h.span.counts(null, h.span.plus({ "aria-label": `${file.additions} lines added` }, SIGN.add + file.additions), SPACE, h.span.minus({ "aria-label": `${file.deletions} lines removed` }, SIGN.del + file.deletions));
const quoteBlock = (text) => h.blockquote(null, text);

const pointerBody = (item, withPlace) => h.div.pointer(null,
  h.p.pointer_head(null, severityLabel(item.severity), h.span.origin(null, ORIGINS[item.source]), withPlace && linkTo(item)),
  h.p(null, inline(item.text, item.source === MODEL ? ALL_FORMS : CODE_ONLY)), item.why && h.div.why(null, blocks(item.why)));

const STATUS_LETTER = Object.freeze({ added: "A", deleted: "D", renamed: "R", modified: "M" });
const quotesFor = (path) => (report.explains ?? []).filter((entry) => entry.files.includes(path) || entry.files.includes(sourceOf.get(path)));

// A file with its diff. A closed one is filled when it opens, so a very large change still loads quickly.
function fileCard(file, { open, canView = false }) {
  const { path } = file, id = fileId(path);
  const isOpen = open && !(canView && state.viewed.has(path));
  const note = canView ? "" : noteOf(path);
  return h.article.card({ id, "data-path": path },
    h.header.card_head(null,
      h.button.fold({ type: Type.BUTTON, "aria-expanded": String(isOpen), "aria-controls": id + Part.BODY, "data-fold": true },
        stepOf.has(path) && h.span.step(null, stepOf.get(path)), h.span.path(null, h.span.folder(null, folderOf(path)), h.b(null, nameOf(path)))),
      h.span.tags(null, h.span.tag(null, file.status), file.kind === Kind.TEST && h.span.tag(null, Kind.TEST), file.areas.map((area) => h.span.tag(null, area)),
        file.noise && h.span.tag(null, file.noise), itemsOf.get(path).length > 0 && h.span.tag(null, severityMark(topSeverity(path)), count(itemsOf.get(path).length, Noun.POINTER))),
      lineCounts(file),
      canView && h.label.viewed(null, h.input({ type: Type.CHECKBOX, "data-viewed": path, checked: state.viewed.has(path) }), Label.VIEWED)),
    file.status === Status.RENAMED && h.p.quiet(null, `Was ${file.oldPath}`),
    note && h.div.note(null, blocks(note)),
    h.div.card_body({ id: id + Part.BODY, hidden: !isOpen, "data-empty": !isOpen }, isOpen && fileBody(file)));
}

const section = (id, heading, body, aside = null, asideLabel = "In the author's words") => h.section.row({ id, "aria-labelledby": id + Part.TITLE },
  h.div.reading(null, h.h2({ id: id + Part.TITLE }, heading), body), aside && h.aside.author({ "aria-label": asideLabel }, aside));

// ---------- the reading view ----------

const Section = Object.freeze({ TITLE: "title", WHAT: "what", DOOR: "door", IDEAS: "ideas", CHANGED: "changed", LOOK: "look", WORDS: "words", CODE: "code", NOISE: "noise" });
const Heading = Object.freeze({
  what: "What this change is", door: "Can it be undone", ideas: "The ideas behind it", changed: "What changed", look: "Where to look",
  words: "Everything the author wrote", code: "The code",
});

function titleSection() {
  const { pr } = report;
  const link = WEB_LINK.test(pr.url ?? "") && h.a({ href: pr.url, rel: NO_REFERRER }, "Open the change request");
  return h.section.row({ id: Section.TITLE },
    h.div.reading(null, h.h1(null, pr.title), h.p.quiet(null, `${count(pr.filesChanged, Noun.FILE)}, `, lineCounts(pr), pr.draft && h.span.tag(null, Label.DRAFT), SPACE, link),
      !isNoted && h.p.notice(null, "This page is not annotated. It holds computed facts and the author's words. Nobody has explained the change yet.")),
    h.aside.author({ "aria-label": "How to read this page" }, h.p(null, "This column and this colour hold the author's own words. The main column holds computed facts and a model's reading of the change.")));
}

const HEADING_OR_EMPTY = /^\s*(?:#.*|---.*|[-*]\s*)?$/;
const SENTENCE = /^.*?[.!?](?=\s|$)/s;
const MAX_SENTENCE_CHARS = 240;
function firstSentence(text) {
  const line = text.split(LINE_BREAK).find((each) => !HEADING_OR_EMPTY.test(each)) ?? text;
  return (SENTENCE.exec(line)?.[0] ?? line).slice(0, MAX_SENTENCE_CHARS);
}
function statedReason() {
  if (report.why) return [h.h3(null, "The stated reason"), quoteBlock(report.why)];
  const [strongest] = report.intent.sources;
  if (report.intent.status === UNKNOWN_INTENT || !strongest) return h.p.notice(null, "The author gave no reason for this change. Ask before you decide.");
  return [h.h3(null, "The author's first words"), quoteBlock(firstSentence(strongest.text)), h.p.quiet(null, `From the ${strongest.source}. ${isNoted ? "The notes quote no reason." : "No reason is quoted yet."}`)];
}

function gauge(level) {
  const rank = LEVELS.indexOf(level) + 1;
  return h.p.attention({ "data-level": level ?? NOT_JUDGED }, h.span.gauge({ "aria-hidden": Bool.YES }, LEVELS.map((_, at) => h.i({ class: at < rank && FILLED }))),
    h.b(null, "Attention: "), rank ? `${level} (${rank} of ${LEVELS.length})` : NOT_JUDGED);
}
const inWords = (words, body) => h.div({ "data-words": words }, body);

function whatSection() {
  const { attention, plain } = report;
  return section(Section.WHAT, Heading.what, [
    hasPlain && inWords(Words.PLAIN, h.p.lead(null, plain.summary)),
    inWords(hasPlain ? Words.CODE : "", isNoted ? h.div.lead(null, blocks(report.whatItDoes)) : h.p.quiet(null, "Not explained yet.")),
    gauge(attention?.level),
    attention && [h.p(null, inline(attention.whatHappened)), h.p(null, inline(attention.why)), attention.file && h.p(null, "See ", linkTo(attention))],
  ], statedReason());
}

const DOORS = Object.freeze({ "one-way": "One-way", "two-way": "Two-way" });
const DOOR_MEANING = Object.freeze({ "one-way": "a revert does not bring everything back", "two-way": "a revert puts things back as they were" });
const GUESS = "guess";
const SLICE_COLUMNS = Object.freeze(["Slice", "Undo", "Why", "Files that make it hard"]);
const Scope = Object.freeze({ COLUMN: "col", ROW: "row" });
const NO_CANDIDATES = "none";
function doorSection() {
  const { door } = report;
  if (!door) return section(Section.DOOR, Heading.door, h.p(null, "Not judged. No door recorded: this page was made without a handoff folder."));
  const { item, slices, problems } = door;
  const name = Object.hasOwn(DOORS, item.door ?? "") ? DOORS[item.door] : null;
  const isGuess = item.source === GUESS;
  return section(Section.DOOR, Heading.door, [
    name ? h.p.lead(null, h.b(null, `${name} door`), `: ${DOOR_MEANING[item.door]}.`) : h.p(null, "Not judged. No door recorded for this change."),
    item.note && h.p(null, item.note),
    name && h.p.quiet(null, isGuess ? "This is a guess made before the work was tested" : "Recorded after the hands-on test", item.date && `, ${item.date}`),
    slices.length > 0 && h.div.scroller({ role: Role.REGION, tabindex: 0, "aria-label": "Each slice" }, h.table.slices(null,
      h.thead(null, h.tr(null, SLICE_COLUMNS.map((label) => h.th({ scope: Scope.COLUMN }, label)))),
      h.tbody(null, slices.map((slice) => h.tr(null, h.th({ scope: Scope.ROW }, slice.slice), h.td(null, Object.hasOwn(DOORS, slice.door ?? "") ? DOORS[slice.door] : "Not judged. No door line"),
        h.td(null, slice.note), h.td(null, Array.isArray(slice.candidates) ? slice.candidates.map((path) => h.div(null, h.code(null, path))) : slice.candidates === NO_CANDIDATES ? NO_CANDIDATES : "not recorded")))))),
    problems.length > 0 && [h.h3(null, "Missing records"), h.ul(null, problems.map((problem) => h.li(null, problem)))],
  ]);
}

function ideasSection() {
  const { plain, explains = [], unmatched = [], points = [] } = report;
  if (!hasPlain && !points.length && !explains.length) return section(Section.IDEAS, Heading.ideas, h.p.quiet(null, "Not explained yet."));
  const matched = explains.filter((entry) => entry.files.length);
  return section(Section.IDEAS, Heading.ideas, [
    hasPlain && inWords(Words.PLAIN, h.dl(null, plain.ideas.map((idea) => [h.dt(null, idea.title), h.dd(null, idea.text)]))),
    inWords(hasPlain ? Words.CODE : "", points.length ? h.ul(null, points.map((point) => h.li(null, inline(point)))) : h.p.quiet(null, "The notes list no points about the code.")),
  ], (matched.length > 0 || unmatched.length > 0) && [
    matched.map((entry) => [quoteBlock(entry.quote), h.p.quiet(null, entry.files.map((file, at) => [at > 0 && ", ", linkTo({ file }, nameOf(file))]))]),
    unmatched.length > 0 && [h.h3(null, "Said, but not found in the change"), unmatched.map(quoteBlock)],
  ]);
}

const firstNoteLine = (path) => inline(noteOf(path).split(LINE_BREAK)[0]);
const changedLines = (list) => list.reduce((total, file) => total + file.additions + file.deletions, 0);
const chapterId = (at) => Prefix.CHAPTER + at;
function changedSection() {
  const unexplained = report.unexplained ?? [];
  return section(Section.CHANGED, Heading.changed, [
    chapters.map((chapter, at) => [h.h3(null, h.a({ href: address(chapterId(at)) }, chapter.title)), chapter.description && h.p(null, inline(chapter.description)),
      h.ul.files(null, chapter.files.map((path) => h.li(null, linkTo({ file: path }), SPACE, lineCounts(files[indexOf.get(path)]), noteOf(path) && h.div(null, firstNoteLine(path)))))]),
    h.p.quiet(null, `To read: ${count(changedLines(files) - changedLines(noise), Noun.LINE)} in ${count(files.length - noise.length, Noun.FILE)}. `,
      noise.length > 0 && `Collapsed as noise: ${count(changedLines(noise), Noun.LINE)} in ${count(noise.length, Noun.FILE)}.`),
  ], unexplained.length > 0 && [h.h3(null, "No word about these files"), h.ul(null, unexplained.map((path) => h.li(null, linkTo({ file: path }))))]);
}

const placeInOrder = new Map(report.order.map((entry, at) => [entry.path, at]));
function lookSection() {
  const items = [...report.items].sort((a, b) => SEVERITIES.indexOf(a.severity) - SEVERITIES.indexOf(b.severity) || placeInOrder.get(a.file) - placeInOrder.get(b.file));
  const low = items.filter((item) => item.severity === Severity.LOW), loud = items.filter((item) => item.severity !== Severity.LOW);
  const list = (entries) => h.ul.pointers(null, entries.map((item) => h.li(null, pointerBody(item, true))));
  const claims = report.claims ?? [];
  return section(Section.LOOK, Heading.look, [
    h.p.quiet(null, "These are places to look at, not a verdict on the change."),
    loud.length ? list(loud) : h.p(null, "No high or medium pointers."),
    low.length > 0 && h.details(null, h.summary(null, count(low.length, Noun.LOW)), list(low)),
  ], claims.length > 0 && [h.h3(null, "Claims you can check"), claims.map((claim) => [quoteBlock(claim.quote), claim.note && h.p(null, inline(claim.note)), claim.file && h.p(null, linkTo(claim))])]);
}

function wordsSection() {
  const { sources } = report.intent;
  if (!sources.length) return null;
  return section(Section.WORDS, Heading.words, sources.map((source) => h.details.author_text(null, h.summary(null, source.source), h.div.full_text(null, source.text),
    source.text.length >= MAX_SOURCE_CHARS && h.p.quiet(null, `Cut at ${MAX_SOURCE_CHARS.toLocaleString(LOCALE)} characters.`))));
}

const DIFF_LANGUAGE = "diff";
const PLAIN_LANGUAGE = "text";
function shapeLine(line, lang) {
  if (lang === DIFF_LANGUAGE) return h.span({ class: line.startsWith(SIGN.add) ? Line.ADD : line.startsWith(SIGN.del) ? Line.DEL : "" }, line);
  return coloured(line, lang === PLAIN_LANGUAGE ? undefined : LANGUAGE.get(lang) ?? TOKENS.slash);
}

function pictures() {
  const { diagrams = [], shape = [], changeMap } = report;
  const sourceText = (text) => h.pre({ tabindex: 0 }, text);
  const picture = (drawing, fallback, label) => (drawing ? h.div.drawing({ role: Role.REGION, tabindex: 0, "aria-label": label }, new Markup(drawing)) : fallback);
  const showsMap = changeMap && report.showChangeMap !== false;
  return [
    showsMap && h.figure(null, h.figcaption(null, "Which changed file uses which. A red box has a high pointer, an amber one a medium pointer."),
      picture(drawings.map, null, "Map of the changed files"),
      h.details({ open: !drawings.map }, h.summary(null, "The same as a list"), h.ul(null, changeMap.edges.map(({ from, to }) => h.li(null, linkTo({ file: from }), " uses ", linkTo({ file: to })))))),
    diagrams.map((diagram, at) => h.figure(null, h.figcaption(null, h.b(null, diagram.title), diagram.caption && [": ", inline(diagram.caption)]),
      picture(drawings.diagrams[at], sourceText(diagram.mermaid), diagram.title))),
    shape.map((view) => h.figure(null, h.figcaption(null, h.b(null, view.title)), h.pre({ tabindex: 0 }, view.code.split(LINE_BREAK).map((line) => [shapeLine(line, view.lang), LINE_BREAK])))),
  ];
}

const noHeadText = () => !report.headText && h.p.quiet(null, "Hidden lines between the changes cannot be opened: a saved diff does not hold the whole files.");

function codeSection() {
  const isOpen = (path, at) => at === 0 || itemsOf.get(path).some((item) => item.line && item.severity !== Severity.LOW);
  return [
    section(Section.CODE, Heading.code, [pictures(), noHeadText()]),
    chapters.map((chapter, at) => [
      h.section.row({ id: chapterId(at), "aria-labelledby": chapterId(at) + Part.TITLE }, h.div.reading(null, h.h3({ id: chapterId(at) + Part.TITLE }, chapter.title), chapter.description && h.p(null, inline(chapter.description)))),
      chapter.files.map((path) => {
        const quotes = quotesFor(path);
        return h.div.row(null, h.div.reading(null, fileCard(files[indexOf.get(path)], { open: isOpen(path, at) })), quotes.length > 0 && h.aside.author({ "aria-label": `The author on ${path}` }, quotes.map((entry) => quoteBlock(entry.quote))));
      }),
    ]),
    noise.length > 0 && section(Section.NOISE, "Collapsed as noise", [h.p(null, "A script set these files aside by the reason shown. Nobody checked them."),
      h.ul.files(null, noise.map((file) => h.li(null, h.a.path({ href: address(fileId(file.path), View.DIFF) }, file.path), SPACE, lineCounts(file), SPACE, file.noise)))]),
  ];
}

const readingView = () => [titleSection(), whatSection(), doorSection(), ideasSection(), changedSection(), lookSection(), wordsSection(), codeSection()];

// ---------- the full diff ----------

const LONG_NOISE_LINES = 400;
const viewedCount = () => `${state.viewed.size} of ${count(files.length, Noun.FILE)} viewed`;
function diffView() {
  const isQuiet = (file) => file.kind === Kind.NOISE && changedLines([file]) > LONG_NOISE_LINES && !itemsOf.get(file.path).length;
  return [
    h.header.diff_head(null, h.h1(null, report.pr.title), h.p.quiet(null, "Every changed file, in reading order. "), h.p({ id: Id.VIEWED_COUNT, role: Role.STATUS }, viewedCount()), noHeadText()),
    report.order.map(({ path }) => files[indexOf.get(path)]).map((file) => fileCard(file, { open: !isQuiet(file), canView: true })),
  ];
}

// ---------- the frame around both views ----------

function contents() {
  const entry = (path) => {
    const file = files[indexOf.get(path)], top = topSeverity(path);
    return h.li(null, h.a({ href: address(fileId(path), file.kind === Kind.NOISE ? View.DIFF : state.view), title: path, "data-viewed-mark": state.viewed.has(path) },
      h.abbr({ title: file.status }, STATUS_LETTER[file.status]), stepOf.has(path) && h.span.step(null, stepOf.get(path)),
      h.span.path(null, h.b(null, nameOf(path)), SPACE, h.span.folder(null, folderOf(path))), top && [severityMark(top), h.span.sr_only(null, ` ${top} pointer`)], lineCounts(file)));
  };
  const names = Object.entries(Heading).filter(([id]) => id !== Section.WORDS || report.intent.sources.length);
  return h.nav({ id: Id.NAV, "aria-label": Label.CONTENTS },
    h.ul.sections(null, names.map(([id, heading]) => h.li(null, h.a({ href: address(id, View.READ), "data-section": id }, heading)))),
    chapters.map((chapter, at) => [h.h2(null, h.a({ href: address(chapterId(at), View.READ), "data-section": chapterId(at) }, chapter.title)), h.ul(null, chapter.files.map(entry))]),
    noise.length > 0 && [h.h2(null, "Collapsed as noise"), h.ul(null, noise.map((file) => entry(file.path)))]);
}

const isDark = () => (root.dataset.theme ?? (matchMedia("(prefers-color-scheme: dark)").matches ? Theme.DARK : Theme.LIGHT)) === Theme.DARK;
function topBar() {
  const viewLink = (view, label) => h.a({ href: ADDRESS_START + view, "aria-current": state.view === view && CURRENT_PAGE }, label);
  const wordsButton = (words, label) => h.button({ type: Type.BUTTON, "data-set-words": words, "aria-pressed": String(state.words === words) }, label);
  return h.header.bar(null,
    h.button.menu({ type: Type.BUTTON, "data-menu": true, "aria-expanded": Bool.NO, "aria-controls": Id.NAV }, Label.CONTENTS),
    h.b.bar_title({ title: report.pr.title }, report.pr.title),
    h.span.bar_level(null, `Attention: ${report.attention?.level ?? NOT_JUDGED.toLowerCase()}`),
    h.nav.switch({ "aria-label": Label.VIEW }, viewLink(View.READ, Label.OVERVIEW), viewLink(View.DIFF, "Full diff")),
    hasPlain && state.view === View.READ && h.span.switch({ role: Role.GROUP, "aria-label": Label.WORDING }, wordsButton(Words.PLAIN, "Plain words"), wordsButton(Words.CODE, "Code names")),
    h.button({ type: Type.BUTTON, "data-theme-button": true, "aria-pressed": String(isDark()) }, Label.DARK));
}

// ---------- behaviour ----------

const On = Object.freeze({ CLICK: "click", CHANGE: "change", KEY: "keydown", ADDRESS: "hashchange", BEFORE_PRINT: "beforeprint", AFTER_PRINT: "afterprint" });
const Menu = Object.freeze({ OPEN: "open", CLOSED: "closed" });
const Block = Object.freeze({ START: "start", CENTER: "center" });
const ESCAPE = "Escape";
const FOCUSABLE = "-1";

const Attribute = Object.freeze({ EXPANDED: "aria-expanded", PRESSED: "aria-pressed", CURRENT: "aria-current", TABINDEX: "tabindex", MARK: "data-viewed-mark", EMPTY: "data-empty", CONTROLS: "aria-controls", TITLE: "title", HREF: "href" });
const FLASH_MS = 1600;
const FLASH = "flash";

function focusOn(node) {
  if (!node) return;
  if (!node.hasAttribute(Attribute.TABINDEX)) node.setAttribute(Attribute.TABINDEX, FOCUSABLE);
  node.focus({ preventScroll: true });
}

function setFold(card, isOpen) {
  const button = card.querySelector(Pick.FOLD), body = card.querySelector(Pick.BODY);
  if (isOpen && body.hasAttribute(Attribute.EMPTY)) {
    body.innerHTML = put(fileBody(files[indexOf.get(card.dataset.path)]));
    body.removeAttribute(Attribute.EMPTY);
  }
  button.setAttribute(Attribute.EXPANDED, String(isOpen));
  body.hidden = !isOpen;
}

function setMenu(isOpen) {
  app.dataset.menu = isOpen ? Menu.OPEN : Menu.CLOSED;
  app.querySelector(Pick.MENU)?.setAttribute(Attribute.EXPANDED, String(isOpen));
}

// Shows the part with this id. A line that is not on the page falls back to its file.
function reveal(id) {
  const cardId = LINE_ID.exec(id)?.[1] ?? id;
  const card = document.getElementById(cardId);
  if (card?.matches(Pick.CARD)) setFold(card, true);
  const target = document.getElementById(id) ?? card;
  if (!target) return;
  for (let fold = target.closest(Pick.DETAILS); fold; fold = fold.parentElement.closest(Pick.DETAILS)) fold.open = true;
  const remark = document.getElementById(id + Part.WHY);
  if (remark) setPin(target.querySelector(Pick.PIN), true);
  target.scrollIntoView({ block: target === card ? Block.START : Block.CENTER });
  focusOn(target);
  target.classList.add(FLASH);
  setTimeout(() => target.classList.remove(FLASH), FLASH_MS);
}

function setPin(button, isOpen) {
  button.setAttribute(Attribute.EXPANDED, String(isOpen));
  document.getElementById(button.getAttribute(Attribute.CONTROLS)).hidden = !isOpen;
}

function setWords(words) {
  state.words = words;
  app.dataset.words = words;
  for (const button of app.querySelectorAll(Pick.WORDS)) button.setAttribute(Attribute.PRESSED, String(button.dataset.setWords === words));
}

function setViewed(path, isViewed, card) {
  if (isViewed) state.viewed.add(path); else state.viewed.delete(path);
  remember(viewedKey, JSON.stringify([...state.viewed]));
  if (card) setFold(card, !isViewed);
  document.getElementById(Id.VIEWED_COUNT).textContent = viewedCount();
  for (const link of app.querySelectorAll(Pick.FILE_LINKS)) if (link.getAttribute(Attribute.TITLE) === path) link.toggleAttribute(Attribute.MARK, isViewed);
}

let sectionWatcher = null;
function watchSections() {
  if (typeof IntersectionObserver === "undefined") return;
  sectionWatcher?.disconnect();
  const links = new Map([...app.querySelectorAll(Pick.SECTIONS)].map((link) => [link.dataset.section, link]));
  const inView = new Set();
  sectionWatcher = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) if (isIntersecting) inView.add(target.id); else inView.delete(target.id);
    const [current] = [...links.keys()].filter((id) => inView.has(id));
    if (!current) return;
    for (const [id, link] of links) if (id === current) link.setAttribute(Attribute.CURRENT, Bool.YES); else link.removeAttribute(Attribute.CURRENT);
  }, { rootMargin: "-15% 0px -60% 0px" });
  for (const id of links.keys()) { const part = document.getElementById(id); if (part) sectionWatcher.observe(part); }
}

function draw() {
  document.title = report.pr.title;
  app.innerHTML = put([h.a.skip({ href: address(Id.MAIN) }, "Skip to the content"), topBar(), contents(), h.div.cover({ "data-close-menu": true }),
    h.main({ id: Id.MAIN, class: state.view }, state.view === View.READ ? readingView() : diffView())]);
  setMenu(false);
  setWords(state.words);
  watchSections();
}

function onAddress() {
  const { view, id } = readAddress();
  if (view !== state.view) { state.view = view; draw(); if (!id) window.scrollTo(0, 0); }
  setMenu(false);
  if (id) reveal(id);
}

const ACTIONS = Object.freeze([
  [Pick.REVEAL, openGap],
  [Pick.FOLD, (button) => setFold(button.closest(Pick.CARD), button.getAttribute(Attribute.EXPANDED) !== Bool.YES)],
  [Pick.PIN, (button) => setPin(button, button.getAttribute(Attribute.EXPANDED) !== Bool.YES)],
  [Pick.WORDS, (button) => { setWords(button.dataset.setWords); remember(Key.WORDS, state.words); }],
  [Pick.MENU, (button) => { setMenu(button.getAttribute(Attribute.EXPANDED) !== Bool.YES); if (app.dataset.menu === Menu.OPEN) app.querySelector(Pick.FIRST_LINK).focus(); }],
  [Pick.COVER, () => setMenu(false)],
  [Pick.THEME, (button) => {
    root.dataset.theme = isDark() ? Theme.LIGHT : Theme.DARK;
    remember(Key.THEME, root.dataset.theme);
    button.setAttribute(Attribute.PRESSED, String(isDark()));
  }],
  // The same address again fires no hashchange, but the reader wants to go there.
  [Pick.LINK, (link) => { if (link.getAttribute(Attribute.HREF) === location.hash) onAddress(); }],
]);

app.addEventListener(On.CLICK, ({ target }) => {
  for (const [selector, act] of ACTIONS) {
    const hit = target.closest(selector);
    if (hit) { act(hit); return; }
  }
});
app.addEventListener(On.CHANGE, ({ target }) => { if (target.matches(Pick.VIEWED)) setViewed(target.dataset.viewed, target.checked, target.closest(Pick.CARD)); });
window.addEventListener(On.KEY, ({ key }) => {
  if (key !== ESCAPE || app.dataset.menu !== Menu.OPEN) return;
  setMenu(false);
  app.querySelector(Pick.MENU).focus();
});
window.addEventListener(On.ADDRESS, onAddress);

// Folded parts do not print, so they open for the print and close after it.
let openedForPrint = [];
window.addEventListener(On.BEFORE_PRINT, () => {
  const cards = [...app.querySelectorAll(Pick.CARD)].filter((card) => card.querySelector(Pick.FOLD).getAttribute(Attribute.EXPANDED) !== Bool.YES);
  const folds = [...app.querySelectorAll(Pick.DETAILS)].filter((fold) => !fold.open);
  for (const card of cards) setFold(card, true);
  for (const fold of folds) fold.open = true;
  openedForPrint = [...cards.map((card) => () => setFold(card, false)), ...folds.map((fold) => () => { fold.open = false; })];
});
window.addEventListener(On.AFTER_PRINT, () => { for (const close of openedForPrint) close(); openedForPrint = []; });

const savedTheme = recall(Key.THEME);
if (Object.values(Theme).includes(savedTheme)) root.dataset.theme = savedTheme;
draw();
const { id: startId } = readAddress();
if (startId) requestAnimationFrame(() => reveal(startId));
