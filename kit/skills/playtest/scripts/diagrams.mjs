// Diagrams: the checks on a diagram in the notes, and Mermaid text to an SVG that is safe inside the page.

import { NEWLINE, Severity, SLASH } from "./lib.mjs";
import { parseMermaid, renderMermaidSVG } from "./vendor/beautiful-mermaid.mjs";

// ---------- checks ----------

export const MAX_DIAGRAM_LINES = 40;
const CHECK_PREFIX = "check";
const MIN_NODES = 2;
const nodesAndArrow = (text) => { const { nodes, edges } = parseMermaid(text); return nodes.size >= MIN_NODES && edges.length > 0; };
const someLine = (pattern) => (text) => text.split(NEWLINE).slice(1).some((line) => pattern.test(line));
const DIAGRAM_KINDS = Object.freeze({
  flowchart: { opens: /^(?:flowchart|graph)\s+(?:LR|RL|TD|TB|BT)\b/, needs: "two nodes and an arrow with spaces around it", isFull: nodesAndArrow },
  sequence: { opens: /^sequenceDiagram\b/, needs: "a message with text", isFull: someLine(/^\s*[^\s:].*?-{1,2}(?:>>?|x|\)).*?:\s*\S/) },
  state: { opens: /^stateDiagram(?:-v2)?\b/, needs: "two states and an arrow", isFull: nodesAndArrow },
  er: { opens: /^erDiagram\b/, needs: "an entity or a relation", isFull: someLine(/^\s*[\w"-]+\s*(?:\{|[|}o][|o](?:--|\.\.)[|o][|{o])/) },
  class: { opens: /^classDiagram\b/, needs: "a class or a relation", isFull: someLine(/^\s*(?:class\s+\w|\w+\s*(?:<\|--|--|\.\.|\*--|o--|-->|\.\.>|:))/) },
});
export const diagramKinds = Object.freeze(Object.keys(DIAGRAM_KINDS));

// The first thing wrong with a diagram, or null.
export function diagramProblem(kind, text) {
  const rule = DIAGRAM_KINDS[kind];
  if (!rule.opens.test(text)) return `the first line does not open a ${kind} diagram`;
  const lines = text.trimEnd().split(NEWLINE).length;
  if (lines > MAX_DIAGRAM_LINES) return `${lines} lines, at most ${MAX_DIAGRAM_LINES}`;
  try {
    if (!rule.isFull(text)) return `the diagram is empty: it needs ${rule.needs}`;
    drawDiagram(text, CHECK_PREFIX);
    return null;
  } catch (error) { return `it does not render: ${error.message}`; }
}

// ---------- drawing ----------

// Names of the page's own colours. The library reads the rest (--line, --surface, --border) from the page by itself.
const COLOURS = Object.freeze({ bg: "var(--paper)", fg: "var(--ink)", accent: "var(--tint)", muted: "var(--soft)" });
const FONT_IMPORT = /@import\s+url\('[^']*'\);/g;
const NAMESPACE = /\sxmlns="[^"]*"/;
const ID = /\sid="([^"]*)"/g;
const ID_USE = /url\(#([^)]*)\)/g;
const TAG = /<\/?([a-zA-Z][\w-]*)((?:\s+[\w:-]+="[^"<>]*")*)\s*\/?>/g;
const ATTRIBUTE = /([\w:-]+)="([^"]*)"/g;
const SAFE_TAGS = new Set(["svg", "style", "defs", "marker", "polygon", "polyline", "path", "line", "rect", "circle", "ellipse", "text", "tspan", "g", "title", "desc", "clipPath"]);
const UNSAFE_ATTRIBUTE = /^on|href$|^src$|^style$/i;
// A backslash can spell url( in CSS another way (u\72l), so it counts as outside use too. Labels in data- attributes are plain text.
const OUTSIDE_USE = /url\((?!#)|@import|expression\(|\\/i;
const PLAIN_DATA = /^data-/;
const STYLE_BLOCK = /<style>([\s\S]*?)<\/style>/g;
const ROOT_STYLE = /^(<svg\b[^>]*?)\sstyle="([^"]*)"/;
const LOCAL_ID = "<prefix>";
const LOCAL_USE = "url(#<prefix>-$1)";
const OPEN = "<";
const ROOT_STYLE_KEPT = "$1";

// The page inserts this markup as it is, so anything outside a short list of drawing elements stops it. The caller then
// shows the source text.
function refuseUnsafe(svg) {
  const styles = [...svg.matchAll(STYLE_BLOCK)].map(([, css]) => css).join(NEWLINE);
  const [, , rootStyle = ""] = ROOT_STYLE.exec(svg) ?? [];
  if (OUTSIDE_USE.test(styles) || OUTSIDE_USE.test(rootStyle)) throw new Error("the drawing loads something from outside");
  const bare = svg.replace(ROOT_STYLE, ROOT_STYLE_KEPT).replace(STYLE_BLOCK, "");
  for (const [, name, attributes] of bare.matchAll(TAG)) {
    if (!SAFE_TAGS.has(name)) throw new Error(`the drawing holds a <${name}> element`);
    for (const [, attribute, value] of attributes.matchAll(ATTRIBUTE)) {
      if (UNSAFE_ATTRIBUTE.test(attribute) || (!PLAIN_DATA.test(attribute) && OUTSIDE_USE.test(value))) throw new Error(`the drawing holds the attribute ${attribute}`);
    }
  }
  if (bare.replace(TAG, "").includes(OPEN)) throw new Error("the drawing holds broken markup");
}

// Ids get a prefix per drawing: a node named like a part of the page must not take over its address, and marker ids repeat.
export function drawDiagram(text, prefix) {
  const svg = renderMermaidSVG(text, { ...COLOURS }).replace(FONT_IMPORT, "").replace(NAMESPACE, "")
    .replace(ID, ` id="${prefix}-$1"`).replace(ID_USE, LOCAL_USE.replace(LOCAL_ID, () => prefix));
  refuseUnsafe(svg);
  return svg;
}

// ---------- the map of imports ----------

const NODE_GROUP = /<g class="node" data-id="n(\d+)"[^>]*>(?:(?!<g\b)[\s\S])*?<\/g>/g;
const LABEL_UNSAFE = /[^\p{L}\p{N}_./@()+ -]/gu;
const REPLACEMENT = "?";
const NODE = "n";
const MAP_PREFIX = "map";

// The shortest ending of each path that no other path shares.
function shortLabels(paths) {
  return paths.map((path) => {
    const parts = path.split(SLASH);
    for (let kept = 1; kept < parts.length; kept++) {
      const ending = parts.slice(-kept).join(SLASH);
      if (paths.filter((other) => other === ending || other.endsWith(SLASH + ending)).length === 1) return ending;
    }
    return path;
  });
}

// marks: path to { index, severity }. A box becomes a link to its file, so it works with the keyboard too.
export function drawImportMap({ nodes, edges }, marks) {
  const idOf = new Map(nodes.map(({ path }, at) => [path, NODE + at]));
  const labels = shortLabels(nodes.map((node) => node.path)).map((label) => label.replace(LABEL_UNSAFE, REPLACEMENT));
  const layers = [...new Set(nodes.map((node) => node.layer))];
  const text = ["flowchart LR",
    ...layers.flatMap((layer, at) => [`subgraph layer${at} ["${layer.replace(LABEL_UNSAFE, REPLACEMENT)}"]`,
      ...nodes.flatMap((node, index) => (node.layer === layer ? [`  n${index}["${labels[index]}"]`] : [])), "end\n"]),
    ...edges.map(({ from, to }) => `${idOf.get(from)} --> ${idOf.get(to)}`)].join(NEWLINE);
  const severities = Object.values(Severity);
  return drawDiagram(text, MAP_PREFIX).replace(NODE_GROUP, (group, at) => {
    const { index, severity } = marks.get(nodes[at].path);
    return `<a href="#read/f${index}" class="map_box ${severities.includes(severity) ? severity : ""}">${group}</a>`;
  });
}
