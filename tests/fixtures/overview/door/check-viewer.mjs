// The door section of the reading view, from the pages render.mjs wrote for each variant of doors.json.
// Prints "ok <check>" or "FAIL <check>: <why>" per check; exits 1 on any FAIL.
// usage: node check-viewer.mjs <dir with <variant>/overview-1.html> <doors.json> <harness.mjs>
import fs from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const ARGS_SKIP = 2;
const ENCODING = "utf8";
const CLIP_CHARS = 300;
const ELLIPSIS = "...";
const PAGE = "overview-1.html";
const RE_GUESS = /guess/i;
const RE_DOOR_WORDS = /One-way door|Two-way door/;
const RE_WITHOUT_HANDOFF = /without (a )?handoff/i;
const HOSTILE_NOTE = "<img src=x onerror=alert(1)>";
const HOSTILE_NAME = "s3-<i>docs</i>";
const ITALIC = "i";
const CONTENTS_LINK = "nav#contents a[data-section]";
const HEADING = "Can it be undone";
const WORD_ONE_WAY = "One-way";
const WORD_TWO_WAY = "Two-way";
const WORD_NONE = "none";
const CANDIDATE_MIGRATION = "db/migrations/001_drop.sql";
const CANDIDATE_MODEL = "src/model.ts";
const SLICE_ONLY = "s1-only";
const Variant = Object.freeze({
  FULL: "full",
  ITEM_NULL: "item-null",
  NO_KEY: "nokey",
  GUESS_TWO_WAY: "guess-two-way",
  PLAYTEST_TWO_WAY: "playtest-two-way",
});
const Id = Object.freeze({ WHAT: "what", DOOR: "door", CHANGED: "changed", LOOK: "look" });

const [dir, doorsPath, harnessPath] = process.argv.slice(ARGS_SKIP);
const { loadPage, boot, foreignMarkup } = await import(pathToFileURL(harnessPath).href);
const doors = JSON.parse(fs.readFileSync(doorsPath, ENCODING));
let failed = 0;
const ok = (name, cond, why = "") => { if (cond) console.log(`ok ${name}`); else { failed++; console.log(`FAIL ${name}${why ? `: ${why}` : ""}`); } };
const clip = (s, n = CLIP_CHARS) => (s == null ? s : s.length > n ? s.slice(0, n) + ELLIPSIS : s);

// The reading view of one variant: the door section and its text, the ids in page order, the entry in the contents.
function view(name) {
  const page = boot(loadPage(join(dir, name, PAGE)));
  const sec = page.byId(Id.DOOR);
  const entry = page.app.querySelectorAll(CONTENTS_LINK).find((link) => link.dataset.section === Id.DOOR);
  return { error: page.error, app: page.app, sec, txt: sec?.textContent ?? "", entry, ids: [...page.app.all()].map((node) => node.id) };
}

const full = view(Variant.FULL);
ok("door: the page boots", !full.error, String(full.error?.stack));
ok("door: a section with id door exists", full.sec != null, "no <section id=\"door\">");
ok("door: heading says Can it be undone", full.txt.includes("Can it be undone"), clip(full.txt));
// Position: after #what, before the files section (#changed) and #look.
const at = (id) => full.ids.indexOf(id);
ok("door: after the what section, before the files sections", at(Id.WHAT) >= 0 && at(Id.DOOR) > at(Id.WHAT) && at(Id.DOOR) < at(Id.CHANGED) && at(Id.DOOR) < at(Id.LOOK),
  Object.values(Id).map((id) => `${id} at ${at(id)}`).join());

// The item line, in words.
ok("door: item line says One-way door", full.txt.includes("One-way door"), clip(full.txt));
ok("door: item note shown", full.txt.includes(doors.full.item.note), clip(full.txt));
ok("door: a playtest door is not labelled a guess", !RE_GUESS.test(full.txt), clip(full.txt));

// One row per slice, in order, each with its door word, note and candidates.
const names = doors.full.slices.map((s) => s.slice);
const pos = names.map((n) => full.txt.indexOf(n));
ok("door: every slice name shown", pos.every((p) => p >= 0), `positions ${JSON.stringify(pos)}`);
ok("door: slices in the report's order", pos.every((p, i) => i === 0 || p > pos[i - 1]), `positions ${JSON.stringify(pos)}`);
const seg = (i) => (pos[i] < 0 ? "" : full.txt.slice(pos[i], i + 1 < pos.length && pos[i + 1] > pos[i] ? pos[i + 1] : undefined));
const [s1, s2, s3] = names.map((_, i) => seg(i));
ok("door: one-way slice row says One-way, not Two-way", s1.includes(WORD_ONE_WAY) && !s1.includes(WORD_TWO_WAY), clip(s1));
ok("door: one-way slice row shows its note", s1.includes(doors.full.slices[0].note), clip(s1));
ok("door: slice row shows the candidate paths", s1.includes(CANDIDATE_MIGRATION) && s1.includes(CANDIDATE_MODEL), clip(s1));
ok("door: two-way slice row says Two-way, not One-way", s2.includes(WORD_TWO_WAY) && !s2.includes(WORD_ONE_WAY), clip(s2));
ok("door: two-way slice row shows its reason and candidates none", s2.includes("a revert puts the old strings back") && s2.includes(WORD_NONE), clip(s2));
ok("door: a slice with no door says No door line", s3.includes("No door line"), clip(s3));

// Hostile text: escaped, no element made.
ok("door: hostile note shown as text", full.txt.includes(HOSTILE_NOTE), clip(full.txt));
ok("door: no foreign markup on the page", foreignMarkup(full.app).length === 0, foreignMarkup(full.app).join());
ok("door: hostile slice name shown as text", full.txt.includes(HOSTILE_NAME) && !full.sec?.querySelector(ITALIC));

// The contents.
ok("door: the contents link to the section", Boolean(full.entry?.textContent.includes(HEADING)));

// Item door null: the item line says so.
const nul = view(Variant.ITEM_NULL);
ok("door: item door null says No door recorded", nul.sec != null && nul.txt.includes("No door recorded") && !RE_DOOR_WORDS.test(nul.txt), clip(nul.txt));
ok("door: item door null, no slices, no slice table", nul.sec != null && !nul.txt.includes("No door line"), clip(nul.txt));

// No door key at all: the script ran without --handoff.
const nok = view(Variant.NO_KEY);
ok("door: no door key still shows the section", nok.sec != null && nok.txt.includes("Can it be undone"), clip(nok.txt));
ok("door: no door key says No door recorded", nok.txt.includes("No door recorded"), clip(nok.txt));
ok("door: no door key says the page was made without a handoff folder", RE_WITHOUT_HANDOFF.test(nok.txt), clip(nok.txt));
ok("door: no door key still has its entry in the contents", Boolean(nok.entry));

// A guess is labelled as one.
const g = view(Variant.GUESS_TWO_WAY);
ok("door: a guess item says Two-way door", g.sec != null && g.txt.includes("Two-way door"), clip(g.txt));
ok("door: a guess item shows its reason", g.txt.includes(doors[Variant.GUESS_TWO_WAY].item.note), clip(g.txt));
ok("door: a guess item is labelled a guess", RE_GUESS.test(g.txt), clip(g.txt));
ok("door: a guess item with no slices has no slice rows", !g.txt.includes("No door line"), clip(g.txt));

// A bare playtest two-way, one slice.
const p = view(Variant.PLAYTEST_TWO_WAY);
ok("door: playtest two-way item says Two-way door", p.sec != null && p.txt.includes("Two-way door") && !RE_GUESS.test(p.txt), clip(p.txt));
ok("door: playtest two-way slice row shown", p.txt.includes(SLICE_ONLY) && p.txt.includes(WORD_TWO_WAY) && p.txt.includes(WORD_NONE), clip(p.txt));

process.exit(failed ? 1 : 0);
