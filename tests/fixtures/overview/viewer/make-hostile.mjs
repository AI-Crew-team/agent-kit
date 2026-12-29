// Makes two more reports from a rendered one: "hostile", where every text field holds markup and every link a bad scheme, and "bare", with no notes.
// usage: node make-hostile.mjs <overview.json> <hostile.json> <bare.json>
import fs from "node:fs";

const ARGS_SKIP = 2;
const ENCODING = "utf8";
const EVIL = '"><img src=x onerror=alert(1)></script><script>alert(2)</script><!-- ${x} \u2028 & \' ';
const LINKS = "[bad scheme](javascript:alert(1)) [web page](https://evil.example/x) [data](data:text/html,<script>1</script>) **bold <b onclick=x>** `code <i>`";
const KEEP = new Set(["kind", "status", "t", "source", "severity", "side", "type", "level", "path", "oldPath", "file", "role", "pairedWith", "header", "from", "to", "door", "schemaVersion", "headSha"]);
const TOO_BIG = new Set(["headText", "fileNotes"]);
const FLOW = "flowchart";
const SAVED_FIELDS = Object.freeze(["attention", "whatItDoes", "plain", "headText"]);
const EMPTY_FIELDS = Object.freeze(["explains", "unexplained", "unmatched", "claims", "points", "shape", "chapters", "diagrams"]);

const Hostile = Object.freeze({
  SCHEME: "javascript:alert(1)", INHERITED: "constructor", QUOTE: '"',
});
const Value = Object.freeze({
  CRITICAL: "critical", NEW: "new", TYPES: "types", SCRIPT: "ts", ISSUE: "issue", ONE_WAY: "one-way", PLAYTEST: "playtest", UNKNOWN: "UNKNOWN",
});

const [from, hostileTo, bareTo] = process.argv.slice(ARGS_SKIP);
const read = () => JSON.parse(fs.readFileSync(from, ENCODING));

const spoil = (value) => {
  if (typeof value === "string") return EVIL + value;
  if (Array.isArray(value)) return value.map(spoil);
  if (value === null || typeof value !== "object") return value;
  return Object.fromEntries(Object.entries(value).map(([name, inner]) => [name, KEEP.has(name) && (inner === null || typeof inner === "string") || TOO_BIG.has(name) ? inner : spoil(inner)]));
};

const report = spoil(read());
const paths = report.files.map((file) => file.path);
const [one, two, three] = paths, quoted = paths.find((path) => path.includes(Hostile.QUOTE));
report.pr.url = Hostile.SCHEME;
report.order = read().order.map((entry) => ({ ...entry, why: EVIL }));
report.fileNotes = Object.fromEntries(paths.map((path) => [path, `${EVIL}\n- ${LINKS}\n- [quote](${quoted})`]));
report.whatItDoes = EVIL + LINKS;
report.why = EVIL;
report.plain = { summary: EVIL, ideas: [{ title: EVIL, text: EVIL }, { title: EVIL, text: EVIL }] };
report.attention = { level: Value.CRITICAL, whatHappened: EVIL + LINKS, why: EVIL, file: one, line: 1, side: Value.NEW };
report.points = [EVIL + LINKS, `[the quoted file](${quoted})`];
report.explains = [{ quote: EVIL, files: [one, quoted] }];
report.unexplained = [two]; report.unmatched = [EVIL];
report.claims = [{ quote: EVIL, note: EVIL + LINKS, file: three }];
report.chapters = [{ title: EVIL, description: EVIL + LINKS, files: paths }];
report.shape = [{ title: EVIL, kind: Value.TYPES, lang: Value.SCRIPT, code: EVIL }, { title: EVIL, kind: Value.TYPES, lang: Hostile.INHERITED, code: EVIL }];
report.diagrams = [
  { title: EVIL, kind: FLOW, caption: EVIL + LINKS, mermaid: 'flowchart LR\n f0["<img src=x onerror=alert(1)>"] --> what["</text><script>alert(1)</script>"]\n click f0 Hostile.SCHEME' },
  { title: EVIL, kind: FLOW, caption: "", mermaid: "flowchart LR\n f0[a] --> f1[b]\n classDef x fill:url(https://evil.example/x),stroke:red\n class f0 x\n style f1 fill:url(//evil.example)" },
];
report.intent.sources = [{ type: Value.ISSUE, source: EVIL, text: EVIL }];
report.changeMap = { nodes: paths.map((path) => ({ path, layer: EVIL })), edges: [{ from: one, to: two }, { from: two, to: three }] };
report.headTextSkipped = [{ path: one, reason: EVIL }];
report.door = { item: { door: Value.ONE_WAY, source: Value.PLAYTEST, note: EVIL, date: EVIL }, slices: [{ slice: EVIL, review: EVIL, door: Hostile.INHERITED, note: EVIL, candidates: [EVIL] }], problems: [EVIL] };
fs.writeFileSync(hostileTo, JSON.stringify(report));

const bare = read();
for (const name of SAVED_FIELDS) bare[name] = null;
for (const name of EMPTY_FIELDS) bare[name] = [];
bare.fileNotes = {}; bare.why = null; bare.intent = { status: Value.UNKNOWN, sources: [] };
fs.writeFileSync(bareTo, JSON.stringify(bare));
