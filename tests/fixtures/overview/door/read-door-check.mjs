// The door reader (scripts/door.mjs), checked against handoff folders built here in a temp dir.
// Prints "ok <check>" or "FAIL <check>: <why>" per check; exits 1 on any FAIL.
// usage: node read-door-check.mjs <door.mjs> <scratch dir (must exist, empty)>
import fs from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const ARGV_SKIP = 2;
const FOLDER_PREFIX = "c";
const SQL_EXT = ".sql";
const INDEX_S3 = 2;
const TWO_SLICES = 2;
const INDEX_S4 = 3;
const NOT_FOUND_RE = /not found/i;
const HANDOFF_OR_FOLDER_RE = /handoff|folder/i;
const ITEM_FILE = "item.md";
const HANDOFF_FILE = "playtest-handoff.md";
const ONE_WAY = "one-way";
const TWO_WAY = "two-way";
const PLAYTEST = "playtest";
const GUESS = "guess";
const DATE_PLAYTEST = "2026-12-12";
const DATE_LAST_GUESS = "2026-12-02";
const SLICE_1 = "s1";
const SLICE_2 = "s2";
const SLICE_3 = "s3";
const SLICE_4 = "s4";
const SLICE_5 = "s5";
const SLICE_9 = "s9";
const REVIEW_1_FILE = "review-1.md";
const REVIEW_2_FILE = "review-2.md";
const REVIEW_3_FILE = "review-3.md";
const REVIEW_10_FILE = "review-10.md";
const NONE = "none";
const OLD = "old";
const TABLE_RULE = "|---|---|";
const NEWLINE = "\n";
const PARENT_DIR = "..";
const CAND_AB_SQL = "a/b.sql";
const CAND_C_TS = "c.ts";
const CAND_DB_SQL = "db/m1.sql";
const CAND_M_SQL = "m.sql";
const CAND_X_SQL = "x.sql";
const CAND_HTML_TS = "<b>c</b>.ts";
const PATH_FEATURE_S1_R1 = "private/features/12-x/s1/review-1.md";
const PATH_FEATURE_S1_R2 = "private/features/12-x/s1/review-2.md";
const PATH_FEATURE_S2_R1 = "private/features/12-x/s2/review-1.md";
const PATH_FEATURE_S3_R2 = "private/features/12-x/s3/review-2.md";
const PATH_FEATURE_S3_R10 = "private/features/12-x/s3/review-10.md";
const PATH_FEATURE_S4_R1 = "private/features/12-x/s4/review-1.md";
const PATH_F_S1_R1 = "f/s1/review-1.md";
const PATH_F_S2_R1 = "f/s2/review-1.md";
const PATH_OTHER_S9_R3 = "elsewhere/s9/review-3.md";
const PATH_S1_R1 = "s1/review-1.md";
const PATH_S2_R1 = "s2/review-1.md";
const PATH_S2_R3 = "s2/review-3.md";
const PATH_S2_NOTES = "s2/notes.md";
const PATH_S3_NOTES = "s3/notes.md";
const MISSING_FOLDER = "no-such-folder";

const [doorPath, scratch] = process.argv.slice(ARGV_SKIP);
let failed = 0;
const ok = (name, cond, why = "") => { if (cond) console.log(`ok ${name}`); else { failed++; console.log(`FAIL ${name}${why ? `: ${why}` : ""}`); } };
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const show = (x) => JSON.stringify(x);

// A missing module fails every check below, one by one, instead of stopping the run.
let mod = null, importError = "";
try { mod = await import(pathToFileURL(doorPath).href); } catch (e) { importError = String(e.message); }
const readDoor = (...a) => { if (!mod || typeof mod.readDoor !== "function") throw new Error(`door.mjs has no readDoor: ${importError}`); return mod.readDoor(...a); };
const t = (name, fn) => { try { fn(); } catch (e) { failed++; console.log(`FAIL ${name}: threw ${String(e.message).split(NEWLINE)[0]}`); } };

let n = 0;
const fresh = () => { const d = join(scratch, FOLDER_PREFIX + ++n); fs.mkdirSync(d, { recursive: true }); return d; };
const put = (dir, rel, text) => { const p = join(dir, rel); fs.mkdirSync(join(p, PARENT_DIR), { recursive: true }); fs.writeFileSync(p, text); return p; };
const review = (cands, door) => `# Review\n\nVerdict: merge\n\n## Correctness\n${cands == null ? "" : `Door candidates: ${cands}\n`}${door == null ? "" : door + NEWLINE}\nMore text.\n`;

// ---- the item ----
t("item: playtest one-way with a reason", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Title: Drop the legacy column\nSize: M (owner, 2026-12-01)\nDoor: two-way (guess: only a rename, 2026-12-01)\nDoor: one-way (drops users.legacy, rows are gone) (playtest, 2026-12-12)\n");
  const d = readDoor(h, { root: h });
  ok("item: playtest one-way with a reason", same(d.item, { door: ONE_WAY, source: PLAYTEST, note: "drops users.legacy, rows are gone", date: DATE_PLAYTEST }), show(d.item));
  ok("item: a clean handoff has no problems", same(d.problems, []) && same(d.slices, []), show(d));
});
t("item: playtest two-way, no reason, wins over a guess written after it", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Title: x\nDoor: two-way (playtest, 2026-12-12)\nDoor: one-way (guess: maybe a migration, 2026-12-13)\n");
  const d = readDoor(h, { root: h });
  ok("item: playtest two-way without a reason, ahead of a later guess", same(d.item, { door: TWO_WAY, source: PLAYTEST, note: null, date: DATE_PLAYTEST }), show(d.item));
});
t("item: the last playtest line wins", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Door: two-way (playtest, 2026-12-10)\nTitle: x\nDoor: one-way (sends the mail) (playtest, 2026-12-12)\n");
  const d = readDoor(h, { root: h });
  ok("item: the last playtest line wins", same(d.item, { door: ONE_WAY, source: PLAYTEST, note: "sends the mail", date: DATE_PLAYTEST }), show(d.item));
});
t("item: guess only", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Title: x\nDoor: one-way (guess: ships a data migration, 2026-12-01)\nDoor: two-way (guess: copy change only, 2026-12-02)\n");
  const d = readDoor(h, { root: h });
  ok("item: guess only, the last guess line", same(d.item, { door: TWO_WAY, source: GUESS, note: "copy change only", date: DATE_LAST_GUESS }), show(d.item));
});
t("item: no door line", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Title: x\nSize: S (owner, 2026-12-01)\n");
  const d = readDoor(h, { root: h });
  ok("item: no door line gives null and a problem", same(d.item, { door: null, source: null, note: null, date: null }) && d.problems.length >= 1 && d.problems.every((p) => typeof p === "string"), show(d));
});
t("item: no item.md at all", () => {
  const h = fresh();
  const d = readDoor(h, { root: h });
  ok("item: no item.md gives null and a problem", d.item.door === null && d.item.source === null && d.problems.length >= 1, show(d));
});

// ---- the slices ----
// Several slices; review-1 and review-2 in s1 (highest wins); review-2 and review-10 in s3 (10 beats 2); relative paths via opts.root.
t("slices: relative paths via opts.root", () => {
  const h = fresh(), root = fresh();
  put(h, ITEM_FILE, "Door: one-way (drops a column) (playtest, 2026-12-12)\n");
  put(root, PATH_FEATURE_S1_R1, review(CAND_DB_SQL, "Door: two-way (reason: wrong, older review)"));
  put(root, PATH_FEATURE_S1_R2, review("a/b.sql, c.ts", "Door: one-way (drops the legacy column)"));
  put(root, PATH_FEATURE_S2_R1, review(NONE, "Door: two-way (reason: a revert restores the files)"));
  put(root, PATH_FEATURE_S3_R2, review(NONE, "Door: one-way (old, not the last review)"));
  put(root, PATH_FEATURE_S3_R10, review(NONE, "Door: two-way"));
  put(root, PATH_FEATURE_S4_R1, review(null, "Door: two-way"));
  put(h, HANDOFF_FILE, [
    "# Handoff", "",
    "| slice | review |", TABLE_RULE,
    "| s3 | `private/features/12-x/s3/review-10.md`, `private/features/12-x/s3/review-2.md` |",
    "| s1 | `private/features/12-x/s1/review-1.md`, `private/features/12-x/s1/review-2.md` |",
    "| s2 | `private/features/12-x/s2/review-1.md` |",
    "| s4 | `private/features/12-x/s4/review-1.md` and `src/not-a-review.ts` |",
    "A slice with no review is absent: `private/features/12-x/s5/spec.md`.", "",
  ].join(NEWLINE));
  const d = readDoor(h, { root });
  ok("slices: one row per slice, ordered by folder name", same(d.slices.map((s) => s.slice), [SLICE_1, SLICE_2, SLICE_3, SLICE_4]), show(d.slices.map((s) => s.slice)));
  ok("slices: highest review wins, one-way with its text and candidate list", same(d.slices[0], { slice: SLICE_1, review: REVIEW_2_FILE, door: ONE_WAY, note: "drops the legacy column", candidates: [CAND_AB_SQL, CAND_C_TS] }), show(d.slices[0]));
  ok("slices: two-way with a reason, candidates none", same(d.slices[1], { slice: SLICE_2, review: REVIEW_1_FILE, door: TWO_WAY, note: "a revert restores the files", candidates: NONE }), show(d.slices[1]));
  ok("slices: review-10 beats review-2", same(d.slices[INDEX_S3], { slice: SLICE_3, review: REVIEW_10_FILE, door: TWO_WAY, note: null, candidates: NONE }), show(d.slices[INDEX_S3]));
  ok("slices: no candidates line gives candidates null, bare two-way gives note null", same(d.slices[INDEX_S4], { slice: SLICE_4, review: REVIEW_1_FILE, door: TWO_WAY, note: null, candidates: null }), show(d.slices[INDEX_S4]));
  ok("slices: a slice with no review is absent", !d.slices.some((s) => s.slice === SLICE_5));
  ok("slices: no problems for a clean set", same(d.problems, []), show(d.problems));
});
t("slices: bare two-way with candidates none", () => {
  const h = fresh(), root = fresh();
  put(h, ITEM_FILE, "Door: two-way (playtest, 2026-12-12)\n");
  put(root, PATH_F_S1_R1, review(NONE, "Door: two-way"));
  put(h, HANDOFF_FILE, "Reviews: `f/s1/review-1.md`\n");
  const d = readDoor(h, { root });
  ok("slices: bare two-way, candidates none", same(d.slices, [{ slice: SLICE_1, review: REVIEW_1_FILE, door: TWO_WAY, note: null, candidates: NONE }]), show(d.slices));
});
t("slices: the last Door and candidates line of one review", () => {
  const h = fresh(), root = fresh();
  put(h, ITEM_FILE, "Door: one-way (x) (playtest, 2026-12-12)\n");
  put(root, PATH_F_S1_R1, "Door candidates: none\nDoor: two-way\nlater\nDoor candidates: m.sql\nDoor: one-way (drops a table)\n");
  put(h, HANDOFF_FILE, "`f/s1/review-1.md`\n");
  const d = readDoor(h, { root });
  ok("slices: last Door and candidates lines win", same(d.slices, [{ slice: SLICE_1, review: REVIEW_1_FILE, door: ONE_WAY, note: "drops a table", candidates: [CAND_M_SQL] }]), show(d.slices));
});
t("slices: absolute paths", () => {
  const h = fresh(), other = fresh();
  put(h, ITEM_FILE, "Door: two-way (playtest, 2026-12-12)\n");
  const r1 = put(other, PATH_OTHER_S9_R3, review(NONE, "Door: two-way (reason: only docs)"));
  put(h, HANDOFF_FILE, `Review: \`${r1}\`\n`);
  const d = readDoor(h, { root: fresh() });
  ok("slices: an absolute path", same(d.slices, [{ slice: SLICE_9, review: REVIEW_3_FILE, door: TWO_WAY, note: "only docs", candidates: NONE }]), show(d.slices));
});
t("slices: fallback scan", () => {
  const h = fresh();
  put(h, ITEM_FILE, "Door: two-way (playtest, 2026-12-12)\n");
  put(h, HANDOFF_FILE, "# Handoff\n\nNo reviews named here. See `src/a.ts` and `notes.md`.\n");
  put(h, PATH_S1_R1, review(NONE, "Door: two-way (reason: old)"));
  put(h, PATH_S2_R1, review(CAND_X_SQL, "Door: one-way (rewrites rows)"));
  put(h, PATH_S2_R3, review(CAND_X_SQL, "Door: one-way (rewrites rows for good)"));
  put(h, PATH_S2_NOTES, "no door here\n");
  put(h, PATH_S3_NOTES, "a slice with no review\n");
  const d = readDoor(h, { root: fresh() });
  ok("slices: fallback to <handoff>/*/review-N.md, highest per folder", same(d.slices, [
    { slice: SLICE_1, review: REVIEW_1_FILE, door: TWO_WAY, note: OLD, candidates: NONE },
    { slice: SLICE_2, review: REVIEW_3_FILE, door: ONE_WAY, note: "rewrites rows for good", candidates: [CAND_X_SQL] },
  ]), show(d.slices));
});
t("slices: list bullets and a sentence after the parentheses", () => {
  const h = fresh(), root = fresh();
  put(h, ITEM_FILE, "Door: one-way (x) (playtest, 2026-12-12)\n");
  put(root, PATH_F_S1_R1, "- Door candidates: none\n- Door: two-way (reason: only (new) tests). This matches (the guess).\n");
  put(root, PATH_F_S2_R1, "* Door candidates: m.sql\n* Door: one-way (drops a table). The rows are gone.\n");
  put(h, HANDOFF_FILE, "`f/s1/review-1.md` `f/s2/review-1.md`\n");
  const d = readDoor(h, { root });
  ok("slices: bullets are read, the note is the parentheses alone", same(d.slices, [
    { slice: SLICE_1, review: REVIEW_1_FILE, door: TWO_WAY, note: "only (new) tests", candidates: NONE },
    { slice: SLICE_2, review: REVIEW_1_FILE, door: ONE_WAY, note: "drops a table", candidates: [CAND_M_SQL] },
  ]) && same(d.problems, []), show(d));
});
t("slices: review without a Door line", () => {
  const h = fresh(), root = fresh();
  put(h, ITEM_FILE, "Door: two-way (playtest, 2026-12-12)\n");
  put(root, PATH_F_S1_R1, "# Review\nVerdict: merge\nDoor candidates: none\n");
  put(root, PATH_F_S2_R1, review(NONE, "Door: two-way"));
  put(h, HANDOFF_FILE, "`f/s1/review-1.md` `f/s2/review-1.md`\n");
  const d = readDoor(h, { root });
  ok("slices: no Door line gives door null", d.slices.length === TWO_SLICES && d.slices[0].slice === SLICE_1 && d.slices[0].door === null && d.slices[0].note === null && d.slices[1].door === TWO_WAY, show(d.slices));
  ok("slices: no Door line gives a problem naming the slice", d.problems.length >= 1 && d.problems.some((p) => p.includes(SLICE_1)) && !d.problems.some((p) => p.includes(SLICE_2)), show(d.problems));
});
t("hostile text stays raw", () => {
  const h = fresh(), root = fresh();
  const bad = "<img src=x onerror=boom>";
  put(h, ITEM_FILE, `Door: one-way (${bad} rows) (playtest, 2026-12-12)\n`);
  put(root, PATH_F_S1_R1, review(`${bad}${SQL_EXT}, ${CAND_HTML_TS}`, `Door: one-way (${bad} gone)`));
  put(h, HANDOFF_FILE, "`f/s1/review-1.md`\n");
  const d = readDoor(h, { root });
  ok("hostile: item note is raw text", d.item.note === `${bad} rows`, show(d.item));
  ok("hostile: slice note and candidates are raw text", d.slices.length === 1 && d.slices[0].note === `${bad} gone` && same(d.slices[0].candidates, [bad + SQL_EXT, CAND_HTML_TS]), show(d.slices));
});

// ---- a missing folder ----
t("missing folder", () => {
  let err = null;
  try { readDoor(join(scratch, MISSING_FOLDER), { root: scratch }); } catch (e) { err = e; }
  ok("missing folder: readDoor throws an Error saying not found", err instanceof Error && NOT_FOUND_RE.test(err.message) && HANDOFF_OR_FOLDER_RE.test(err.message), err ? err.message : "did not throw");
});

process.exit(failed ? 1 : 0);
