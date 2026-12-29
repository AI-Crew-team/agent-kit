// Checks the rules of the overview scripts on small diffs written here: classes, facts, order, intent, the import map, diagrams and notes.
// Prints "ok <check>" or "FAIL <check>: <why>" per check; exits 1 on any FAIL. usage: node check.mjs <scripts folder>
import { pathToFileURL } from "node:url";
import { join } from "node:path";

const ARGS_SKIP = 2;
const [scripts] = process.argv.slice(ARGS_SKIP);
const load = (name) => import(pathToFileURL(join(scripts, name)).href);
const Module = Object.freeze({ LIB: "lib.mjs", CONFIG: "config.mjs", CLASSES: "classify.mjs", FACTS: "facts.mjs", INTENT: "intent.mjs", IMPORTS: "imports.mjs", DIAGRAMS: "diagrams.mjs", NOTES: "notes.mjs" });
const { parseDiff } = await load(Module.LIB);
const { loadConfig, matcher } = await load(Module.CONFIG);
const { classify, pairTests } = await load(Module.CLASSES);
const { collectFacts, readingOrder } = await load(Module.FACTS);
const { collectIntent, issueNumbers, saysSomething } = await load(Module.INTENT);
const { importMap } = await load(Module.IMPORTS);
const { diagramProblem, drawDiagram } = await load(Module.DIAGRAMS);
const { checkNotes } = await load(Module.NOTES);

const FileName = Object.freeze({
  IN_AREA: "pay/a.js", X: "src/x.js", PYTHON: "a.py", SCRIPT: "a.js", BASE_CONFIG: "tsconfig.base.json", TEST: "a.test.js", SQL: "m/1.sql", MANIFEST: "package.json", FAR_TEST: "test/a.test.js", NEAR_TEST: "src/a.test.js", INHERITED: "constructor", LOCK: "yarn.lock",
});
const Fact = Object.freeze({
  SKIP: "skip-added", FOCUS: "focus-added", DELETED: "test-deleted", SQL: "destructive-sql", ASSERTIONS: "assertions-removed", NEW_DEPENDENCY: "dependency-added", DEPENDENCY: "dependency-changed", UNTESTED: "untested-change",
});
const Changed = Object.freeze({
  QUOTED_OLD: '-table("user")', QUOTED_NEW: '+table("account")', LATE_IMPORT: '+import("./a").then(run)', EXPECT_A: "-expect(a).toBe(1)", EXPECT_B: "-expect(b).toBe(1)", EXPECT_NEW: "+expect(a).toBe(2)",
});
const Word = Object.freeze({
  KEEP: "keep", REASON: "Why", WIP: "wip", FLOW: "flowchart", SEQUENCE: "sequence", STRING: "string", LOOK: "Look", BECAUSE: "Because", OLD: "old", ONE: "One", T: "T", PREFIX: "p", PREFIXED: "p-", DESCRIPTION: "description", TYPO: "itemz", LINE_AS_TEXT: "1", SPACE: " ", NO_TEXT: "><",
});
const In = Object.freeze({
  ITEM_LINE: "items[0].line", QUOTE: "explains[0].quote", ITEMS: "items", PLAIN: "plain", CHAPTERS: "chapters", LAST_FILE: "chapters[0].files[2]", POINT: "points[0]", CLAIMS: "claims", DIAGRAM: "diagrams[0].mermaid", REASON: "why",
});

let failed = 0;
const same = (name, got, want) => {
  const [a, b] = [JSON.stringify(got), JSON.stringify(want)];
  if (a === b) { console.log(`ok ${name}`); return; }
  failed++;
  console.log(`FAIL ${name}: got ${a}, want ${b}`);
};

const NEWLINE = "\n";
const AREA = "payments";
const AREA_GLOBS = Object.freeze(["pay/**"]);
const NO_CONFIG = "/no/such/config.jsonc";
const config = { ...loadConfig(NO_CONFIG), areas: [{ name: AREA, matches: matcher(AREA_GLOBS) }] };
const Kind = Object.freeze({ NOISE: "noise", TEST: "test", SOURCE: "source", OTHER: "other" });

const Sign = Object.freeze({ ADD: "+", DEL: "-" });

// One file of a diff. A line starts with "+", "-" or a space.
function change(path, lines, { from = null, added = false, deleted = false, binary = false } = {}) {
  const count = (mark) => lines.filter((line) => line[0] !== mark).length;
  return [`diff --git a/${from ?? path} b/${path}`,
    ...(added ? ["new file mode 100644"] : []), ...(deleted ? ["deleted file mode 100644"] : []),
    ...(from ? ["similarity index 90%", `rename from ${from}`, `rename to ${path}`] : []),
    ...(binary ? [`Binary files a/${path} and b/${path} differ`] : []),
    ...(lines.length ? [`--- a/${from ?? path}`, `+++ b/${path}`, `@@ -1,${count(Sign.ADD)} +1,${count(Sign.DEL)} @@`, ...lines] : [])].join(NEWLINE);
}
const filesOf = (...changes) => classify(parseDiff(changes.join(NEWLINE) + NEWLINE), config);
const plain = (path) => change(path, Edit.CODE);
const Edit = Object.freeze({ CODE: ["-let a = 1", "+let a = 2"] });

// ---------- parser ----------
const Diff = Object.freeze({
  DASHES: ["diff --git a/x.sql b/x.sql", "--- a/x.sql", "+++ b/x.sql", "@@ -1,3 +1,1 @@", "--- a comment", "-++ b", " keep", "\\ No newline at end of file"].join(NEWLINE),
  BARE: ["diff --git src/a.js src/a.js", "--- src/a.js", "+++ src/a.js", "@@ -1 +1 @@", "-a", "+b"].join(NEWLINE),
  MNEMONIC: ["diff --git i/src/a.js w/src/a.js", "--- i/src/a.js", "+++ w/src/a.js", "@@ -1 +1 @@", "-a", "+b"].join(NEWLINE),
  MODE: ["diff --git a/run me.sh b/run me.sh", "old mode 100644", "new mode 100755"].join(NEWLINE),
});
const Path = Object.freeze({ A: "src/a.js", RUN: "run me.sh" });
const [dashes] = parseDiff(Diff.DASHES);
same("parser: a removed line that looks like a header is content", [dashes.hunks[0].lines.map((line) => line.s), dashes.deletions], [["-- a comment", "++ b", Word.KEEP], dashes.hunks[0].lines.length - 1]);
same("parser: no prefix", parseDiff(Diff.BARE)[0].path, Path.A);
same("parser: other prefixes", parseDiff(Diff.MNEMONIC)[0].path, Path.A);
same("parser: a mode change keeps the name", parseDiff(Diff.MODE).map((file) => [file.path, file.hunks.length]), [[Path.RUN, 0]]);

// ---------- classes ----------
const LONG_LINE = 1001;
const JSON_LINES = 500;
const many = (count, line) => Array.from({ length: count }, () => line);
const EXPECT_NOISE = Object.freeze([
  ["lockfile", change("pkg/yarn.lock", Edit.CODE)],
  ["generated: ORM snapshot", change("db/meta/0001_snapshot.json", Edit.CODE)],
  ["generated", change("dist/app.js", Edit.CODE)],
  ["generated", change("src/api.ts", ["+// Code generated by tool. DO NOT EDIT.", "+let x = 1"], { added: true })],
  ["binary", change("logo.png", [], { binary: true })],
  ["pure rename", change("b.js", [], { from: FileName.SCRIPT })],
  ["formatting only", change(FileName.SCRIPT, ["-call('x',1);", '+call( "x", 1 )'])],
  ["imports only", change("a.ts", ['-import { a } from "./a";', '+import { a } from "./b";', '+export * from "./c"'])],
  ["generated: minified or bundled", change("a.css", [`+${"x".repeat(LONG_LINE)}`], { added: true })],
  ["generated: large JSON", change("data.json", many(JSON_LINES, '+  "k": 1,'), { added: true })],
]);
for (const [reason, text] of EXPECT_NOISE) same(`noise: ${reason}`, filesOf(text).map((file) => [file.kind, file.noise]), [[Kind.NOISE, reason]]);
const RENAME = change("src/account.js", [" one", "-let a", "+let b"], { from: "src/user.js" });
same("noise: an edit that only follows a rename", filesOf(RENAME, change(FileName.X, ["-new User(user)", "+new Account(account)"])).at(-1).noise, "mechanical rename");
same("noise: not when the swap is in quoted text", filesOf(RENAME, change(FileName.X, [Changed.QUOTED_OLD, Changed.QUOTED_NEW])).at(-1).noise, null);
same("not noise: spaces in Python", filesOf(change(FileName.PYTHON, ["-  x = 1", "+    x = 1"])).at(-1).noise, null);
same("not noise: an import that also calls", filesOf(change(FileName.SCRIPT, [Changed.LATE_IMPORT])).at(-1).noise, null);
same("not noise: a hand-kept JSON file", filesOf(change(FileName.BASE_CONFIG, many(JSON_LINES, '+  "k": 1,'))).at(-1).kind, Kind.OTHER);
const TEST_PATHS = Object.freeze(["a.test.ts", "a.spec.js", "x/__tests__/a.js", "e2e/a.ts", "FooTests.cs", "FooTest.java", "FooTest.kt", "test_a.py", "a_test.go"]);
same("tests by name and folder", filesOf(...TEST_PATHS.map(plain)).map((file) => file.kind), TEST_PATHS.map(() => Kind.TEST));
const GLOB_CASES = Object.freeze([["src/{a,b}/*.ts", "src/b/x.ts", true], ["src/*.ts", "src/b/x.ts", false], ["*.ts", "src/b/x.ts", true], ["**/a?.ts", "a1.ts", true]]);
same("globs: braces, one folder, any folder", GLOB_CASES.map(([glob, path]) => matcher([glob])(path)), GLOB_CASES.map(([, , isMatch]) => isMatch));

const Pair = Object.freeze({ A: "a/index.ts", B: "b/index.ts", TEST: "b/index.test.ts", LONG: "src/user-form.js", SHORT: "src/user.js", LONG_TEST: "test/user-form-errors.test.js" });
same("pairing: the nearest folder wins a tie", pairTests(filesOf(...[Pair.A, Pair.B, Pair.TEST].map(plain))).get(Pair.TEST), Pair.B);
same("pairing: the longest name wins", pairTests(filesOf(...[Pair.LONG, Pair.SHORT, Pair.LONG_TEST].map(plain))).get(Pair.LONG_TEST), Pair.LONG);

// ---------- facts ----------
const factsOf = (...changes) => collectFacts(filesOf(...changes), null).map((item) => [item.kind, item.severity, item.line]);
const has = (name, changes, want) => same(`fact: ${name}`, factsOf(...changes).filter(([kind]) => kind === want[0]), [want]);
const High = "high", Medium = "medium", Low = "low";
const FORMS = Object.freeze(["+it.skip('x', () => {})", "+  @Disabled", "+@pytest.mark.skip", "+t.Skip()", '+[Fact(Skip = "x")]', "+#[ignore]"]);
for (const line of FORMS) has(`skip in ${line}`, [change(FileName.TEST, [line])], [Fact.SKIP, High, 1]);
same("fact: a commented skip is no fact", factsOf(change(FileName.TEST, ["+// it.skip('x')"])), []);
has("one test only", [change(FileName.TEST, ["+describe.only('x', f)"])], [Fact.FOCUS, High, 1]);
has("a deleted test", [change(FileName.TEST, ["-it('x', f)"], { deleted: true })], [Fact.DELETED, High, null]);
for (const line of ["+DROP TABLE users;", "+alter table a rename column b to c;", "+DELETE FROM users;", "+TRUNCATE users;"]) has(`SQL ${line}`, [change(FileName.SQL, [line])], [Fact.SQL, High, 1]);
has("fewer assertions", [change(FileName.TEST, [Changed.EXPECT_A, Changed.EXPECT_B, Changed.EXPECT_NEW])], [Fact.ASSERTIONS, Medium, 1]);
const MANIFEST = Object.freeze(['   "dependencies": {', '-    "a": "^1.0.0",', '+    "a": "^2.0.0",', '+    "b": "~3.1.0"', "   }"]);
has("a new dependency", [change(FileName.MANIFEST, MANIFEST)], [Fact.NEW_DEPENDENCY, Medium, MANIFEST.indexOf('+    "b": "~3.1.0"')]);
has("a changed version", [change(FileName.MANIFEST, MANIFEST)], [Fact.DEPENDENCY, Low, MANIFEST.indexOf('+    "a": "^2.0.0",')]);
same("fact: a script in package.json is no dependency", factsOf(change(FileName.MANIFEST, ['   "scripts": {', '+    "a": "3 steps"', "   }"])), []);
has("no changed test, in an area", [plain(FileName.IN_AREA)], [Fact.UNTESTED, Medium, null]);
same("fact: a changed test with the name is enough", factsOf(plain(Path.A), plain(FileName.FAR_TEST)), []);

// ---------- order ----------
const Order = Object.freeze({ UI: "ui/z.js", LIB: "lib/b.js", LIB_TEST: "lib/b.test.js", SQL: "db/1.sql", LONE: "x/other.test.js", LOCK: "yarn.lock", HOT: "ui/hot.js", HOT_TEST: "ui/hot.test.js" });
const orderFiles = filesOf(...Object.values(Order).map(plain));
const hot = [{ file: Order.HOT_TEST, severity: High }];
const order = readingOrder(orderFiles, hot, config.readingOrder);
same("order: high pairs, layers, tests after sources, lone tests, noise", order.map((entry) => entry.path), [Order.HOT, Order.HOT_TEST, Order.SQL, Order.LIB, Order.LIB_TEST, Order.UI, Order.LONE, Order.LOCK]);
same("order: every entry says why", order.every((entry) => entry.why), true);

// ---------- intent ----------
const words = { title: "", body: "", issues: [], commits: [], spec: undefined, shortName: "", specFolders: [] };
const statusOf = (change_) => collectIntent({ ...words, ...change_ }).status;
const TITLE_ONLY = "title only", UNKNOWN = "UNKNOWN", DESCRIBED = "described";
same("intent: status", [statusOf({ title: "fix: update tests" }), statusOf({ title: "feat: greet people by name" }), statusOf({ body: Word.REASON }), statusOf({ title: Word.WIP, commits: [{ subject: "Greet by name", body: "" }] })], [UNKNOWN, TITLE_ONLY, DESCRIBED, DESCRIBED]);
same("intent: empty titles", [Word.WIP, "chore: minor cleanup", "fix stuff", "Keep the old key"].map(saysSomething), [false, false, false, true]);
const ISSUES = Object.freeze([12, 7]);
same("intent: issue numbers", issueNumbers([{ subject: `Fix it (#${ISSUES[0]})`, body: `#${ISSUES[1]} and a#3` }]), ISSUES);

// ---------- import map ----------
const Map_ = Object.freeze({ A: "src/a.ts", B: "src/b/index.ts", C: "src/c.py", D: "src/pkg/d.py", OUT: "README.md" });
const heads = { [Map_.A]: 'import x from "@/b"\nimport y from "left-pad"', [Map_.B]: "", [Map_.C]: "from .pkg.d import thing", [Map_.D]: "", [Map_.OUT]: "" };
same("import map: aliases, index files, Python packages", importMap(filesOf(...Object.values(Map_).map(plain)), heads, config.readingOrder).edges, [{ from: Map_.A, to: Map_.B }, { from: Map_.C, to: Map_.D }]);
same("import map: none without an edge", importMap(filesOf(...Object.values(Map_).map(plain)), {}, config.readingOrder), null);

// ---------- diagrams ----------
const GOOD = Object.freeze([
  [Word.FLOW, "flowchart LR\n A --> B"], [Word.SEQUENCE, "sequenceDiagram\n A->>B: hi"], ["state", "stateDiagram-v2\n A --> B"], ["er", "erDiagram\n USER ||--o{ ORDER : has"], ["class", "classDiagram\n class Animal"],
]);
for (const [kind, text] of GOOD) same(`diagram: ${kind} is accepted`, diagramProblem(kind, text), null);
const TOO_MANY = 41;
const BAD = [["flowchart", "sequenceDiagram\n A->>B: hi"], ["flowchart", "flowchart LR\n A"], ["sequence", "sequenceDiagram\n A->>B:"], ["flowchart", `flowchart LR\n${many(TOO_MANY, " A --> B").join(NEWLINE)}`]];
for (const [kind, text] of BAD) {
  same(`diagram: refused, ${text.slice(0, TOO_MANY).replaceAll(NEWLINE, Word.SPACE)}`, typeof diagramProblem(kind, text), Word.STRING);
}
// Labels, styles, links and ids in every kind stay text. drawDiagram throws when the drawing holds anything else.
const EVIL = "<img src=x onerror=alert(1)>", HOSTILE = Object.freeze([
  `flowchart LR\n A["${EVIL}"] -->|${EVIL}| B{"</svg><script>x</script>"}`, `flowchart LR\n A" onload="x --> B`, `flowchart LR\n A --> B\n style A fill:red" onload="x`, "flowchart LR\n A --> B\n style A fill:u\\72l(//x.test/a)",
  "flowchart LR\n A --> B\n click A href \"javascript:alert(1)\"", `sequenceDiagram\n participant A as ${EVIL}\n A->>B: ${EVIL}`, `sequenceDiagram\n A->>B: hi\n Note over A: ${EVIL}`,
  `stateDiagram-v2\n A --> B: ${EVIL}`, `erDiagram\n USER ||--o{ ORDER : "${EVIL}"`, `erDiagram\n USER {\n string ${EVIL}\n }`, `classDiagram\n class A {\n ${EVIL}\n }`, `classDiagram\n A <|-- B : ${EVIL}`,
]);
const RAW = /<(?:img|script|a|foreignObject)\b|\s(?:on\w+|href)="|https?:|@import|u\\72l/i;
const DRAWN_ID = / id="([^"]*)"/g;
const TEXT = />[^<]*</g;
for (const text of HOSTILE) {
  let svg = "";
  try { svg = drawDiagram(text, Word.PREFIX); } catch { /* refused: the page shows the source text */ }
  same(`hostile diagram: ${text.replaceAll(NEWLINE, Word.SPACE)}`, RAW.test(svg.replace(TEXT, Word.NO_TEXT)), false);
}
same("a drawing's ids carry its prefix", [...drawDiagram(GOOD[0][1], Word.PREFIX).matchAll(DRAWN_ID)].every(([, id]) => id.startsWith(Word.PREFIXED)), true);

// ---------- notes ----------
const noted = filesOf(plain(Path.A), plain(FileName.NEAR_TEST), plain(FileName.INHERITED), plain(FileName.LOCK));
const report = { files: noted, intent: { status: DESCRIBED, sources: [{ type: Word.DESCRIPTION, source: "", text: "Count from\n two, not one." }] } };
const GOOD_NOTES = Object.freeze({ whatItDoes: "Starts the count at two.", explains: [{ quote: "Count from two", files: [Path.A, "constructor"] }] });
const run = (extra, on = report) => checkNotes({ ...GOOD_NOTES, ...extra }, on);
const problems = (extra, on) => run(extra, on).problems;
const refused = (name, extra, place, on) => { const list = problems(extra, on); same(`notes: ${name}`, list.length > 0 && list.every((line) => line.startsWith(place)), true); };
same("notes: a quote over a line break, no warning field lost", problems({}), []);
same("notes: a test is covered through its source", run({}).fields.unexplained, []);
same("notes: a file named constructor inherits no note", Object.keys(run({}).fields.fileNotes), []);
const where = { file: Path.A, line: 1, code: "let a = 2" };
same("notes: a pointer on each side", problems({ items: [{ severity: High, title: Word.LOOK, why: Word.BECAUSE, ...where }, { severity: Low, title: Word.LOOK, why: Word.BECAUSE, ...where, side: Word.OLD, code: "let a  = 1" }] }), []);
refused("a wrong fragment names the real line", { items: [{ severity: High, title: Word.LOOK, why: Word.BECAUSE, ...where, code: "let b" }] }, "items[0].code: line 1 of src/a.js is `let a = 2`");
refused("a line outside the diff", { items: [{ severity: High, title: Word.LOOK, why: Word.BECAUSE, ...where, line: JSON_LINES }] }, In.ITEM_LINE);
refused("a line given as text", { items: [{ severity: High, title: Word.LOOK, why: Word.BECAUSE, ...where, line: Word.LINE_AS_TEXT }] }, In.ITEM_LINE);
refused("a quote nobody wrote", { why: "Count from three" }, In.REASON);
refused("a numeric quote", { explains: [{ quote: 1, files: [Path.A] }] }, In.QUOTE);
refused("items as an object", { items: {} }, In.ITEMS);
refused("plain as a number", { plain: 1, chapters: null }, In.PLAIN);
refused("a chapter without files", { chapters: [{ title: Word.ONE }] }, In.CHAPTERS);
refused("a noise file in a chapter", { chapters: [{ title: Word.ONE, files: [Path.A, FileName.INHERITED, FileName.LOCK] }] }, In.LAST_FILE);
refused("a file in two places", { chapters: [{ title: Word.ONE, files: [Path.A, FileName.INHERITED, Path.A] }] }, In.LAST_FILE);
same("notes: a paired test joins its source", run({ chapters: [{ title: Word.ONE, files: [FileName.INHERITED, Path.A] }] }).fields.chapters[0].files, [FileName.INHERITED, Path.A, FileName.NEAR_TEST]);
refused("a link to no file", { points: ["See [this](https://example.com)"] }, In.POINT);
same("notes: a link to a line", problems({ points: ["See [this](src/a.js:1)"] }), []);
refused("a claim without an intent", { explains: [], claims: [{ quote: "Count from two" }] }, In.CLAIMS, { ...report, intent: { ...report.intent, status: UNKNOWN } });
refused("a verdict in a diagram label", { diagrams: [{ title: Word.T, kind: Word.FLOW, mermaid: "flowchart LR\n A[looks good] --> B" }] }, In.DIAGRAM);
same("notes: an unknown field warns", run({ itemz: [] }).warnings.some((line) => line.includes(Word.TYPO)), true);
same("notes: not an object", checkNotes([], report).problems.length, 1);
const VERDICTS = Object.freeze(["LGTM", "Approved by me", "ship it", "It is safe", "seems harmless", "nothing to review", "safe to merge", "is secure"]);
same("notes: verdict words", VERDICTS.map((text) => problems({ whatItDoes: text }).length), VERDICTS.map(() => 1));

process.exit(failed ? 1 : 0);
