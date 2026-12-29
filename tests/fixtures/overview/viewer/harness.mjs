// Runs a rendered page's script in node:vm over a small document model: no browser, no dependency.
// The model parses the markup the page writes, so a test asks about elements, attributes and text, not about strings. A hostile
// text that became markup shows up as an element or an attribute nobody expects.
import fs from "node:fs";
import vm from "node:vm";

const ENCODING = "utf8";
const VOID_TAGS = new Set(["meta", "input", "br", "col", "img", "link"]);
const RAW_TAGS = new Set(["script", "style"]);
const TOKEN = /<!--[\s\S]*?-->|<!doctype[^>]*>|<\/([a-zA-Z][\w-]*)\s*>|<([a-zA-Z][^\s/>]*)((?:\s+[^\s=>/]+(?:="[^"]*"|='[^']*')?)*)\s*(\/?)>|[^<]+|</gi;
const Token = Object.freeze({ CLOSE: 1, OPEN: 2, ATTRIBUTES: 3, SELF_CLOSED: 4 });
const ATTRIBUTE = /([^\s=>/]+)(?:="([^"]*)"|='([^']*)')?/g;
const ENTITY = /&(lt|gt|quot|amp);/g;
const ENTITIES = Object.freeze({ lt: "<", gt: ">", quot: '"', amp: "&" });
const COMPOUND = /^([a-z][\w-]*)?((?:[#.][\w-]+|\[[\w-]+(?:="[^"]*")?\])*)$/i;
const SIMPLE = /([#.])([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]/g;
const SPACES = /\s+/;
const DATA_PREFIX = "data-";
const CAPITAL = /[A-Z]/g;
const TEXT = "#text";
const ROOT = "#root";
const DETAILS = "details";
const Name = Object.freeze({ ID: "id", CLASS: "class", HIDDEN: "hidden", OPEN: "open", CHECKED: "checked" });
const Where = Object.freeze({ BEFORE: "beforebegin", AFTER: "afterend" });
const On = Object.freeze({ CLICK: "click", CHANGE: "change", KEY: "keydown", ADDRESS: "hashchange" });
const ID_MARK = "#";
const REPORT_ID = "report";
const SCRIPT_TAG = "script";

const Mark = Object.freeze({
  OPEN: "<", CLOSE: ">", JOINT: "-", END: "</", SPACE: " ",
});
const Tag = Object.freeze({
  HTML: "html", DIV: "div", SUMMARY: "summary",
});
const APP_ID = "app";
const HREF = "href";
const LINK = "a[href]";

const decode = (text) => text.replace(ENTITY, (_, name) => ENTITIES[name]);

class Node {
  constructor(tag, attributes = new Map(), value = "") { this.tag = tag; this.attributes = attributes; this.value = value; this.children = []; this.parentElement = null; this.wasFocused = false; }
  get id() { return this.getAttribute(Name.ID) ?? ""; }
  get textContent() { return this.tag === TEXT ? this.value : this.children.map((child) => child.textContent).join(""); }
  set textContent(text) { this.children = []; this.take([new Node(TEXT, new Map(), String(text))]); }
  set innerHTML(html) { this.children = []; this.take(parse(html)); }
  get hidden() { return this.hasAttribute(Name.HIDDEN); }
  set hidden(on) { this.toggleAttribute(Name.HIDDEN, on); }
  get open() { return this.hasAttribute(Name.OPEN); }
  set open(on) { this.toggleAttribute(Name.OPEN, on); }
  get checked() { return this.hasAttribute(Name.CHECKED); }
  set checked(on) { this.toggleAttribute(Name.CHECKED, on); }
  get dataset() {
    const key = (name) => DATA_PREFIX + String(name).replace(CAPITAL, (letter) => Mark.JOINT + letter.toLowerCase());   // the browser's own rule
    return new Proxy({}, { get: (_, name) => this.getAttribute(key(name)) ?? undefined, set: (_, name, value) => { this.setAttribute(key(name), value); return true; } });
  }
  get classList() {
    const names = new Set((this.getAttribute(Name.CLASS) ?? "").split(SPACES).filter(Boolean));
    const save = () => this.setAttribute(Name.CLASS, [...names].join(Mark.SPACE));
    return { add: (name) => { names.add(name); save(); }, remove: (name) => { names.delete(name); save(); }, contains: (name) => names.has(name) };
  }
  getAttribute(name) { return this.attributes.get(name) ?? null; }
  setAttribute(name, value) { this.attributes.set(name, String(value)); }
  removeAttribute(name) { this.attributes.delete(name); }
  hasAttribute(name) { return this.attributes.has(name); }
  toggleAttribute(name, on) { if (on) this.attributes.set(name, ""); else this.attributes.delete(name); }
  take(nodes, at = this.children.length) { for (const node of nodes) node.parentElement = this; this.children.splice(at, 0, ...nodes); }
  *all() { for (const child of this.children) if (child.tag !== TEXT) { yield child; yield* child.all(); } }
  matches(selector) {
    const parts = selector.trim().split(SPACES);
    if (!isMatch(this, parts.pop())) return false;
    let node = this.parentElement;
    while (parts.length) {
      const wanted = parts.pop();
      while (node && !isMatch(node, wanted)) node = node.parentElement;
      if (!node) return false;
      node = node.parentElement;
    }
    return true;
  }
  closest(selector) { for (let node = this; node; node = node.parentElement) if (node.matches(selector)) return node; return null; }
  querySelectorAll(selector) { return [...this.all()].filter((node) => node.matches(selector)); }
  querySelector(selector) { return this.querySelectorAll(selector)[0] ?? null; }
  insertAdjacentHTML(where, html) {
    const { children } = this.parentElement;
    if (!Object.values(Where).includes(where)) throw new Error(`the stub cannot insert ${where}`);
    this.parentElement.take(parse(html), children.indexOf(this) + (where === Where.AFTER ? 1 : 0));
  }
  remove() { this.parentElement.children.splice(this.parentElement.children.indexOf(this), 1); this.parentElement = null; }
  focus() { this.wasFocused = true; }
  scrollIntoView() {}
}

function isMatch(node, compound) {
  const parts = COMPOUND.exec(compound);
  if (!parts) throw new Error(`the stub does not know the selector ${compound}`);
  const [, tag, rest] = parts;
  if (node.tag === ROOT || (tag && node.tag !== tag.toLowerCase())) return false;
  return [...rest.matchAll(SIMPLE)].every(([, mark, name, attribute, value]) => {
    if (attribute) return node.hasAttribute(attribute) && (value === undefined || node.getAttribute(attribute) === value);
    return mark === ID_MARK ? node.id === name : node.classList.contains(name);
  });
}

export function parse(html) {
  const root = new Node(ROOT);
  let node = root, match;
  TOKEN.lastIndex = 0;
  while ((match = TOKEN.exec(html))) {
    if (match[Token.CLOSE]) {
      if (node.tag !== match[Token.CLOSE].toLowerCase()) throw new Error(`</${match[Token.CLOSE]}> closes <${node.tag}>`);
      node = node.parentElement;
    } else if (match[Token.OPEN]) {
      const attributes = new Map([...match[Token.ATTRIBUTES].matchAll(ATTRIBUTE)].map(([, name, double, single]) => [name.toLowerCase(), decode(double ?? single ?? "")]));
      const child = new Node(match[Token.OPEN].toLowerCase(), attributes);
      node.take([child]);
      if (RAW_TAGS.has(child.tag)) {
        const end = html.indexOf(Mark.END + child.tag, TOKEN.lastIndex);   // raw text runs to the first closing tag, as in a browser
        child.take([new Node(TEXT, new Map(), html.slice(TOKEN.lastIndex, end))]);
        TOKEN.lastIndex = html.indexOf(Mark.CLOSE, end) + 1;
      } else if (!match[Token.SELF_CLOSED] && !VOID_TAGS.has(child.tag)) node = child;
    } else if (match[0].startsWith(Mark.OPEN) && match[0].length > 1) continue;   // a comment or the doctype
    else node.take([new Node(TEXT, new Map(), decode(match[0]))]);
  }
  if (node !== root) throw new Error(`<${node.tag}> is never closed`);
  const top = root.children;
  for (const child of top) child.parentElement = null;
  return top;
}

// What a page holds: its parsed shell, the data and the script it runs.
export function loadPage(path) {
  const html = fs.readFileSync(path, ENCODING);
  const shell = new Node(ROOT);
  shell.take(parse(html));
  const data = shell.querySelector(ID_MARK + REPORT_ID).textContent;
  const script = shell.querySelectorAll(SCRIPT_TAG).find((node) => !node.attributes.size).textContent;
  return { html, shell, data, script, report: JSON.parse(data).report };
}

// Runs the page's script. storage: a Map, or null for a browser that refuses to store anything.
export function boot(page, { hash = "", storage = new Map() } = {}) {
  const listeners = new Map(), root = new Node(Tag.HTML), app = new Node(Tag.DIV, new Map([[Name.ID, APP_ID]]));
  root.take([app]);
  const listen = (type, act) => { if (!listeners.has(type)) listeners.set(type, []); listeners.get(type).push(act); };
  app.addEventListener = listen;
  const location = { hash };
  const refuse = () => { throw new Error("storage is off"); };
  const byId = (id) => [...root.all()].find((node) => node.id === id) ?? null;
  const context = vm.createContext({
    document: { getElementById: (id) => (id === REPORT_ID ? { textContent: page.data } : byId(id)), documentElement: root, title: "" },
    window: { addEventListener: listen, scrollTo() {} }, location,
    localStorage: storage ? { getItem: (key) => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, String(value)) } : { getItem: refuse, setItem: refuse },
    matchMedia: () => ({ matches: false }), requestAnimationFrame: (act) => act(), setTimeout: () => 0,
  });
  let error = null;
  try { vm.runInContext(page.script, context); } catch (problem) { error = problem; }
  const send = (type, event = {}) => { for (const act of listeners.get(type) ?? []) act(event); };
  const go = (address) => { location.hash = address; send(On.ADDRESS); };
  return {
    app, root, storage, error, go, send, byId, title: () => context.document.title,
    click(node) {
      const link = node.closest(LINK);
      send(On.CLICK, { target: node });
      if (link?.getAttribute(HREF).startsWith(ID_MARK) && link.getAttribute(HREF) !== location.hash) go(link.getAttribute(HREF));
    },
    tick(box, on = true) { box.checked = on; send(On.CHANGE, { target: box }); },
    press: (key) => send(On.KEY, { key }),
  };
}

// True when a reader can see the node: no hidden or closed ancestor.
export function isShown(node) {
  for (let at = node; at; at = at.parentElement) {
    if (at.hidden) return false;
    if (at.parentElement?.tag === DETAILS && !at.parentElement.open && at.tag !== Tag.SUMMARY) return false;
  }
  return true;
}

// Everything in a tree that text could have made: elements and attributes the page never writes itself.
const FOREIGN_TAGS = new Set(["img", "iframe", "object", "embed", "form", "base", "link", "video", "audio", "i-docs"]);
const LOADING_ATTRIBUTES = new Set(["src", "srcset", "action", "background", "poster", "xlink:href"]);
const HANDLER = /^on/i;
const SAFE_LINK = /^(?:#(?:read|diff)(?:\/[a-z][a-z0-9-]*)?|https?:\/\/.+)$/i;
export function foreignMarkup(tree) {
  const found = [];
  for (const node of tree.all()) {
    if (FOREIGN_TAGS.has(node.tag) || (node.tag === SCRIPT_TAG && node.closest(Tag.DIV))) found.push(`element ${node.tag}`);
    for (const [name, value] of node.attributes) {
      if (HANDLER.test(name) || LOADING_ATTRIBUTES.has(name) || (name === HREF && !SAFE_LINK.test(value))) found.push(`attribute ${name}=${value} on ${node.tag}`);
    }
  }
  return found;
}
