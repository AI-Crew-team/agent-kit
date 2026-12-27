#!/usr/bin/env node
// Last step of the overview: packs a report and its viewer into one HTML file that opens from disk and asks no network for anything.
//
//   node render.mjs <overview-<n>.json> [--out FILE]      default: the same path with .html; prints the path it wrote
//
// Before you share the page: it holds the spec and all the author's text, the commit subjects of the changed lines and the
// whole text of the changed files. Nothing filters secrets out of them. Exit: 0 written, 1 usage or another kind of report.

import { createHash } from "node:crypto";
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { REPORT_KIND, UserError, baseName, readJson, readOptions, readText, runCommand } from "./lib.mjs";
import { drawDiagram, drawImportMap } from "./diagrams.mjs";

const USAGE = "usage: render.mjs <overview-<n>.json> [--out FILE]";
const OPTIONS = Object.freeze(["out"]);
const JSON_END = /(?:\.json)?$/;
const HTML_END = ".html";
const HASH = "sha256";
const HASH_ENCODING = "base64";
const DIAGRAM_PREFIX = "diagram";
const RANKS = Object.freeze(["low", "medium", "high"]);
const Viewer = Object.freeze({ SCRIPT: "viewer/viewer.js", STYLE: "viewer/viewer.css" });
const viewerFile = (name) => readText(fileURLToPath(new URL(name, import.meta.url)), "the viewer file");

const ENTITIES = Object.freeze({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" });
const SPECIAL = /[&<>"]/g;
const escapeHtml = (text) => String(text).replace(SPECIAL, (mark) => ENTITIES[mark]);

// Inside a script element only "<" can end the data, and two line separators break older parsers.
const NOT_IN_SCRIPT = /[<\u2028\u2029]/g;
const SCRIPT_ESCAPES = Object.freeze({ "<": "\\u003c", "\u2028": "\\u2028", "\u2029": "\\u2029" });
const scriptJson = (data) => JSON.stringify(data).replace(NOT_IN_SCRIPT, (mark) => SCRIPT_ESCAPES[mark]);

// A diagram that cannot be drawn is null here, and the page shows its source text.
function drawings(report) {
  const draw = (action) => { try { return action(); } catch (error) { console.error(`warn: a diagram was not drawn: ${error.message}`); return null; } };
  const marks = new Map(report.files.map((file, index) => {
    const ranks = report.items.filter((item) => item.file === file.path).map((item) => RANKS.indexOf(item.severity));
    return [file.path, { index, severity: RANKS[Math.max(-1, ...ranks)] }];
  }));
  return {
    diagrams: (report.diagrams ?? []).map((diagram, at) => draw(() => drawDiagram(diagram.mermaid, DIAGRAM_PREFIX + at))),
    map: report.changeMap && report.showChangeMap !== false ? draw(() => drawImportMap(report.changeMap, marks)) : null,
  };
}

function page(report, jsonName) {
  const script = viewerFile(Viewer.SCRIPT), style = viewerFile(Viewer.STYLE);
  const allowed = `default-src 'none'; style-src 'unsafe-inline'; script-src '${HASH}-${createHash(HASH).update(script).digest(HASH_ENCODING)}'; base-uri 'none'; form-action 'none'`;
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="${allowed}">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta name="referrer" content="no-referrer">
<title>${escapeHtml(report.pr.title)}</title>
<style>
${style}</style>
</head>
<body>
<div id="app"><noscript><p>This page needs JavaScript. The same report is in ${escapeHtml(jsonName)}, next to this file.</p></noscript></div>
<script type="application/json" id="report">${scriptJson({ report, drawings: drawings(report) })}</script>
<script>${script}</script>
</body>
</html>
`;
}

runCommand(() => {
  const options = readOptions(OPTIONS);
  const [path] = options._;
  if (!path) throw new UserError(USAGE);
  const report = readJson(path, "the report");
  if (report?.kind !== REPORT_KIND) throw new UserError(`${path} is not an overview report (kind ${JSON.stringify(report?.kind)})`);
  const out = options.out ?? path.replace(JSON_END, HTML_END);
  writeFileSync(out, page(report, baseName(path)));
  console.log(out);
});
