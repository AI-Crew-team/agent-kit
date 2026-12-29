// The viewer checks. Prints "ok <check>" or "FAIL <check>: <why>" per check; exits 1 on any FAIL.
// usage: node check.mjs <overview.html> <repo> <base ref> <head ref> <stale overview.html> <hostile overview.html> <bare overview.html>
//   stale: the same report with one line of stored head text changed in src/mid.js
//   hostile: made by make-hostile.mjs, every text field holds markup and every link a bad scheme
//   bare: no notes, no head text, an unknown intent
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { boot, foreignMarkup, isShown, loadPage } from "./harness.mjs";

const ARGS_SKIP = 2;
const STEP = 20;
const CHANGED_LINE = 60;
const NO_SUCH_LINE = 9999;
const MAX_CLICKS = 50;
const File = Object.freeze({ MID: "src/mid.js", NONL: "src/nonl.js", RENAMED: "src/new-name.js", ENDS: "src/ends.js" });
const Reveal = Object.freeze({ ABOVE: "above", BELOW: "below", ALL: "all" });
const Place = Object.freeze({ TOP: "top", MIDDLE: "middle", END: "end" });
const Address = Object.freeze({ READ: "#read", DIFF: "#diff" });
const BROKEN_ADDRESSES = Object.freeze(["#/pr/__proto__", "#__proto__", "#read/constructor", "#read/%E0%A4%A", "#%", "#diff/../x", "#read/f999", "#read/<img src=x>"]);
const SECTIONS = Object.freeze(["what", "door", "ideas", "changed", "look", "words", "code"]);
const Pick = Object.freeze({
  CARD: "article.card", ROW: "tr", GAP: "tr.gap", FOLD: "[data-fold]", PIN: "[data-pin]", LINK: "a", NAV_FILE: "nav a[title]", BOX: "input[data-viewed]",
  WORDS: "[data-set-words]", THEME: "[data-theme-button]", MENU: "button[data-menu]", BODY: ".card_body", BUTTON: "button", POLICY: "meta[http-equiv]", MAIN: "main",
  DETAILS: "details", MAP_BOX: "a.map_box", DRAWING: ".drawing", NUMBER: "td.number", CODE: "td.code", REGION: "[role]",
});
const Attribute = Object.freeze({ EXPANDED: "aria-expanded", PRESSED: "aria-pressed", HREF: "href", TITLE: "title", CONTENT: "content", VIEWED: "data-viewed-mark", CONTROLS: "aria-controls" });
const FILE_ID = "f";
const LINE_ID = "-n";
const REF_MARK = ":";
const GIT_SHOW = "show";
const GIT_IN = "-C";
const YES = "true";
const NOT_JUDGED = "Not judged";
const ADDED = "added";
const GIT = "git";
const ENCODING = "utf8";
const NEWLINE = "\n";
const OUTSIDE_LOAD = /@import|fonts\.g(?:oogleapis|static)\.com|url\((?!#)/;
const VIEWED_KEY = "overview:viewed";
const DIRTY = "not json{";
const ESCAPE = "Escape";
const MENU_OPEN = "open";
const HASH = "sha256";
const HASH_ENCODING = "base64";
const PRINT = Object.freeze(["beforeprint", "afterprint"]);

const Id = Object.freeze({
  WHAT: "what", DOOR: "door",
});
const Text = Object.freeze({
  SUBJECT: "<script>alert(11)</script>", QUOTE: '"', HASH: "#", SLASH: "/",
});
const Select = Object.freeze({
  HREF: "a[href]", REVEAL: "[data-reveal]", FIGURE: "figure", ANY_ID: "[id]",
});

const [pagePath, repo, baseRef, headRef, stalePath, hostilePath, barePath] = process.argv.slice(ARGS_SKIP);
let failed = 0;
const ok = (name, condition, why = "") => {
  if (condition) { console.log(`ok ${name}`); return; }
  failed++;
  console.log(`FAIL ${name}${why ? `: ${why}` : ""}`);
};

const page = loadPage(pagePath), { report } = page;
const indexOf = (path) => report.files.findIndex((file) => file.path === path);
const cardOf = (view, path) => view.app.querySelectorAll(Pick.CARD).find((card) => card.dataset.path === path);

const placeOf = (path, line = null) => [FILE_ID, indexOf(path), ...(line ? [LINE_ID, line] : [])].join("");

// ---------- the shell ----------
const policy = page.shell.querySelector(Pick.POLICY).getAttribute(Attribute.CONTENT);
ok("shell: the policy allows only this page's script", policy.includes("default-src 'none'") && policy.includes(createHash(HASH).update(page.script).digest(HASH_ENCODING)), policy);
ok("shell: nothing on the page loads from outside", !OUTSIDE_LOAD.test(page.html.replace(page.data, "")));
ok("shell: no foreign markup", foreignMarkup(page.shell).length === 0, foreignMarkup(page.shell).join());

// ---------- the reading view ----------
const read = boot(page);
ok("reading view starts", !read.error, String(read.error?.stack));
const at = (id) => [...read.app.all()].findIndex((node) => node.id === id);
ok("reading view: sections in order", SECTIONS.every((id, k) => at(id) >= 0 && (k === 0 || at(id) > at(SECTIONS[k - 1]))), SECTIONS.map(at).join());
ok("contents list every changed file", report.files.every((file) => read.app.querySelectorAll(Pick.NAV_FILE).some((link) => link.getAttribute(Attribute.TITLE) === file.path)));
ok("no foreign markup: reading view", foreignMarkup(read.app).length === 0, foreignMarkup(read.app).join());
const shownText = read.app.textContent;
ok("hostile title shown as text", shownText.includes("Greet <img src=x onerror=alert(3)> by name") && read.title() === report.pr.title);
ok("hostile notes shown as text", shownText.includes("<img src=x onerror=alert(6)>") && shownText.includes("<img src=x onerror=alert(8)>"));
ok("commit subject shown as text", shownText.includes('last changed in') && shownText.includes(Text.SUBJECT));
ok("no attention level says not judged", read.byId(Id.WHAT).textContent.includes(NOT_JUDGED));

// Links go to places that exist, in the view they name.
const targets = new Set(read.app.querySelectorAll(Select.HREF).map((link) => link.getAttribute(Attribute.HREF)).filter((href) => href.startsWith(Address.READ + Text.SLASH)));
const openView = boot(page);
const lost = [...targets].filter((href) => { openView.go(href); return !openView.byId(href.slice(Address.READ.length + 1)); });
ok("every inner link has a target", targets.size > 0 && lost.length === 0, lost.join());

// The pointer on a line: closed, then open, and an address opens it too.
const midPlace = placeOf(File.MID, CHANGED_LINE);   // the changed line, where the notes point
const deep = boot(page, { hash: [Address.READ, midPlace].join(Text.SLASH) });
const pin = deep.byId(midPlace).querySelector(Pick.PIN);
ok("an address of a line opens its card and its pointer", isShown(deep.byId(midPlace)) && pin.getAttribute(Attribute.EXPANDED) === YES && deep.byId(midPlace).wasFocused);
deep.click(pin);
ok("the pointer button folds its text", pin.getAttribute(Attribute.EXPANDED) !== YES && deep.byId(pin.getAttribute(Attribute.CONTROLS)).hidden);
deep.go([Address.READ, placeOf(File.MID, NO_SUCH_LINE)].join(Text.SLASH));
ok("a line that is not on the page falls back to its file", deep.byId(placeOf(File.MID)).wasFocused);

// Wording and theme switch in place and are remembered.
const plainButton = read.app.querySelectorAll(Pick.WORDS)[0], codeButton = read.app.querySelectorAll(Pick.WORDS)[1], what = read.byId(Id.WHAT);
read.click(codeButton);
ok("wording switches in place", read.app.dataset.words === codeButton.dataset.setWords && codeButton.getAttribute(Attribute.PRESSED) === YES && plainButton.getAttribute(Attribute.PRESSED) !== YES && read.byId(Id.WHAT) === what);
ok("wording is remembered", boot(page, { storage: read.storage }).app.dataset.words === codeButton.dataset.setWords);
read.click(read.app.querySelector(Pick.THEME));
const { theme } = read.root.dataset;
ok("theme is remembered", Boolean(theme) && boot(page, { storage: read.storage }).root.dataset.theme === theme);

// The contents drawer: the button says its state, Escape closes it.
const menu = read.app.querySelector(Pick.MENU);
read.click(menu);
const wasOpen = read.app.dataset.menu === MENU_OPEN && menu.getAttribute(Attribute.EXPANDED) === YES;
read.press(ESCAPE);
ok("the contents drawer opens, and Escape closes it", wasOpen && read.app.dataset.menu !== MENU_OPEN && menu.getAttribute(Attribute.EXPANDED) !== YES);

// A closed card is filled when it opens; print opens everything and puts it back.
const closed = read.app.querySelectorAll(Pick.CARD).filter((card) => card.querySelector(Pick.BODY).hidden);
const foldsBefore = read.app.querySelectorAll(Pick.DETAILS).filter((fold) => fold.open).length;
read.send(PRINT[0]);
const allOpen = read.app.querySelectorAll(Pick.CARD).every((card) => !card.querySelector(Pick.BODY).hidden && card.querySelector(Pick.CODE)) && read.app.querySelectorAll(Pick.DETAILS).every((fold) => fold.open);
read.send(PRINT[1]);
ok("print opens every folded part and closes it again", allOpen && closed.every((card) => card.querySelector(Pick.BODY).hidden) && read.app.querySelectorAll(Pick.DETAILS).filter((fold) => fold.open).length === foldsBefore);
ok("a control has a name", read.app.querySelectorAll(Pick.BUTTON).every((button) => button.textContent.trim()));

// ---------- the full diff ----------
const full = boot(page, { hash: Address.DIFF });
const cards = full.app.querySelectorAll(Pick.CARD);
ok("full diff lists every file, open", cards.length === report.files.length && report.files.every((file) => cardOf(full, file.path)) && cards.every((card) => !card.querySelector(Pick.BODY).hidden));
ok("no foreign markup: full diff", foreignMarkup(full.app).length === 0, foreignMarkup(full.app).join());
ok("hostile file name shown as text", full.app.textContent.includes("<img src=x onerror=alert(2)>.js") && Boolean(cardOf(full, 'src/q" onmouseover="x.js')));
ok("hostile diff line shown as text", full.app.textContent.includes("mid CHANGED <img src=x onerror=alert(1)>"));

// Viewed: folds the card, marks the file, is stored for this commit alone.
const [first] = cards, viewedPath = first.dataset.path;
full.tick(first.querySelector(Pick.BOX));
const [key] = [...full.storage.keys()].filter((name) => name.startsWith(VIEWED_KEY));
ok("Viewed folds the card and marks the file", first.querySelector(Pick.BODY).hidden && full.app.querySelectorAll(Pick.NAV_FILE).some((link) => link.getAttribute(Attribute.TITLE) === viewedPath && link.hasAttribute(Attribute.VIEWED)));
ok("Viewed is kept per repo, change and commit", [report.repo, String(report.pr.number), report.pr.headSha].every((part) => key.includes(part)) && full.storage.get(key).includes(viewedPath), key);
ok("Viewed comes back", cardOf(boot(page, { hash: Address.DIFF, storage: full.storage }), viewedPath).querySelector(Pick.BOX).checked);
ok("a broken stored value is ignored", !boot(page, { hash: Address.DIFF, storage: new Map([[key, DIRTY]]) }).error);
const noStore = boot(page, { hash: Address.DIFF, storage: null });
noStore.tick(noStore.app.querySelector(Pick.BOX));
ok("the page works when storage is refused", !noStore.error && noStore.app.querySelectorAll(Pick.CARD).length === report.files.length);

// ---------- hidden lines ----------
const show = (ref, path) => { const lines = execFileSync(GIT, [GIT_IN, repo, GIT_SHOW, ref + REF_MARK + path], { encoding: ENCODING }).split(NEWLINE); if (lines.at(-1) === "") lines.pop(); return lines; };
const numbers = (row) => row.querySelectorAll(Pick.NUMBER).map((cell) => (cell.dataset.number ? Number(cell.dataset.number) : null));
const gapsOf = (card) => card.querySelectorAll(Pick.GAP);
const range = (from, to) => Array.from({ length: to - from + 1 }, (_, k) => from + k);
const isWhole = (seen, total) => seen.join() === range(1, total).join();

for (const file of report.files.filter((each) => each.status !== ADDED)) {
  const old = [], now = [];
  for (const row of cardOf(full, file.path).querySelectorAll(Pick.ROW)) {
    if (row.matches(Pick.GAP)) {
      const [from, to, shift] = [row.dataset.from, row.dataset.to, row.dataset.shift].map(Number);
      now.push(...range(from, to)); old.push(...range(from - shift, to - shift));
    } else if (row.querySelector(Pick.CODE)) { const [o, n] = numbers(row); if (o) old.push(o); if (n) now.push(n); }
  }
  ok(`shown and hidden lines cover ${file.path}`, isWhole(now, show(headRef, file.path).length) && isWhole(old, show(baseRef, file.oldPath).length), `new ${now.length}, old ${old.length}`);
}

function stepThrough(path, place, reveal) {
  const view = boot(page, { hash: Address.DIFF });
  const card = cardOf(view, path), gap = gapsOf(card).find((row) => row.dataset.place === place);
  if (!gap) return `no ${place} gap`;
  const [from, to] = [gap.dataset.from, gap.dataset.to].map(Number);
  const head = show(headRef, path), base = show(baseRef, report.files[indexOf(path)].oldPath);
  const seen = [], known = new Set(card.querySelectorAll(Pick.ROW));
  for (let click = 0; click < MAX_CLICKS && gap.parentElement; click++) {
    const button = gap.querySelectorAll(Select.REVEAL).find((each) => each.dataset.reveal === reveal) ?? gap.querySelector(Select.REVEAL);
    const isStep = button.dataset.reveal !== Reveal.ALL;
    view.click(button);
    const added = card.querySelectorAll(Pick.ROW).filter((row) => !known.has(row));
    for (const row of added) known.add(row);
    if (isStep && added.length !== STEP) return `one step showed ${added.length} lines`;
    const [firstRow] = added;
    const wanted = isStep && reveal === Reveal.ABOVE ? to - STEP * (click + 1) + 1 : reveal === Reveal.BELOW ? from + STEP * click : from;
    if (numbers(firstRow)[1] !== wanted) return `a step began at ${numbers(firstRow)[1]}, not at ${wanted}`;
    seen.push(...added);
  }
  if (gap.parentElement) return "the gap never closed";
  const rows = card.querySelectorAll(Pick.ROW).filter((row) => seen.includes(row));
  if (rows.map((row) => numbers(row)[1]).join() !== range(from, to).join()) return "the lines are out of order or missing";
  const wrong = rows.find((row) => { const [o, n] = numbers(row), text = row.querySelector(Pick.CODE).textContent; return text !== head[n - 1] || text !== base[o - 1]; });
  return wrong ? `a wrong line: ${wrong.textContent}` : "";
}
for (const [path, place, reveal] of [
  [File.MID, Place.TOP, Reveal.ABOVE], [File.MID, Place.TOP, Reveal.ALL], [File.MID, Place.MIDDLE, Reveal.BELOW], [File.MID, Place.MIDDLE, Reveal.ABOVE],
  [File.MID, Place.MIDDLE, Reveal.ALL], [File.MID, Place.END, Reveal.BELOW], [File.MID, Place.END, Reveal.ALL], [File.NONL, Place.TOP, Reveal.ABOVE],
  [File.RENAMED, Place.END, Reveal.BELOW], [File.ENDS, Place.MIDDLE, Reveal.BELOW],
]) { const why = stepThrough(path, place, reveal); ok(`hidden lines of ${path}: ${reveal} in the ${place} gap`, !why, why); }

const stale = boot(loadPage(stalePath), { hash: Address.DIFF });
ok("stale head text: no hidden lines are offered for that file", gapsOf(cardOf(stale, File.MID)).length === 0 && cardOf(stale, File.MID).querySelectorAll(Pick.CODE).length > 0);
ok("stale head text: the other files keep theirs", gapsOf(cardOf(stale, File.ENDS)).length > 0);

// ---------- addresses ----------
for (const hash of BROKEN_ADDRESSES) {
  const view = boot(page, { hash });
  view.go(hash);
  ok(`address ${hash} shows a view`, !view.error && view.app.querySelector(Pick.MAIN).children.length > 0, String(view.error?.message));
}
const moved = boot(page);
moved.go(Address.DIFF); const inDiff = Boolean(moved.app.querySelector(Pick.BOX));
moved.go(""); ok("the address switches the view, back works", inDiff && Boolean(moved.byId(Id.WHAT)) && !moved.app.querySelector(Pick.BOX));

// ---------- a report where every text is hostile ----------
const hostilePage = loadPage(hostilePath);
for (const hash of [Address.READ, Address.DIFF]) {
  const view = boot(hostilePage, { hash });
  view.send(PRINT[0]);   // opens everything, so every field reaches the markup
  ok(`hostile report, ${hash}: no foreign markup`, !view.error && foreignMarkup(view.app).length === 0, String(view.error?.stack ?? foreignMarkup(view.app).join()));
}
const hostile = boot(hostilePage);
const hrefs = hostile.app.querySelectorAll(Select.HREF).map((link) => link.getAttribute(Attribute.HREF));
ok("a link to a bad scheme or a web page from the notes is plain text", hrefs.every((href) => href.startsWith(Text.HASH)) && hostile.app.textContent.includes("bad scheme"), hrefs.filter((href) => !href.startsWith(Text.HASH)).join());
ok("a link to a changed file with a quote in its name works", hrefs.includes([Address.READ, placeOf(report.files.find((file) => file.path.includes(Text.QUOTE)).path)].join(Text.SLASH)));
ok("a hostile diagram is drawn or shown as text", hostile.app.querySelectorAll(Select.FIGURE).length > 0 && !OUTSIDE_LOAD.test(hostilePage.html.replace(hostilePage.data, "")));
ok("a drawing never takes over an address of the page", hostile.app.querySelectorAll(Select.ANY_ID).map((node) => node.id).every((id, k, ids) => ids.indexOf(id) === k));
const mapBoxes = hostile.app.querySelectorAll(Pick.MAP_BOX);
ok("each box of the import map links to its file", mapBoxes.length === hostilePage.report.changeMap.nodes.length && mapBoxes.every((box) => hostile.byId(box.getAttribute(Attribute.HREF).slice(Address.READ.length + 1))?.matches(Pick.CARD)));

// ---------- a report with nothing judged ----------
const bare = boot(loadPage(barePath)), bareText = bare.app.textContent;
ok("bare report: says it is not annotated and not judged", !bare.error && bareText.includes("not annotated") && bare.byId(Id.WHAT).textContent.includes(NOT_JUDGED) && bare.byId(Id.DOOR).textContent.includes(NOT_JUDGED), String(bare.error?.stack ?? ""));
ok("bare report: tells the reader to ask the author", bare.byId(Id.WHAT).textContent.includes("The author gave no reason"));
ok("bare report: says why hidden lines are missing", bareText.includes("a saved diff does not hold the whole files"));

process.exit(failed ? 1 : 0);
