#!/usr/bin/env node
// Serves one overview page over HTTP for a remote session. Over SSH, `open` would show the page on the
// remote machine's screen; served, the page reaches the browser of whoever opens the printed URL.
// In herdr, a Ctrl-click on an http URL in a remote pane opens it on the machine running the client.
//
//   node serve.mjs <overview-<n>.html> [--listen host:port] [--minutes N] [--pid-file PATH]
//
// --listen defaults to 127.0.0.1:8765, which the owner's machine reaches through an SSH tunnel
// (`LocalForward 8765 127.0.0.1:8765`). Prints one line, the URL, and returns while the server runs
// on in the background. The page sits at a random path; every other path gets 404, every method but
// GET and HEAD gets 405. The server stops after it has sent the page once, or after --minutes
// (default 10). --pid-file writes the background server's PID there, so the caller can record it. Exit: 0 serving, 1 usage or unreadable file, 3 the address is busy or refused.

import { spawn } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { randomBytes } from "node:crypto";
import { basename } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "./lib.mjs";

const ARGV_START = 2;
const DEFAULT_LISTEN = "127.0.0.1:8765";
const DEFAULT_MINUTES = 10;
const MS_PER_MINUTE = 60_000;
const MAX_PORT = 65535;
const LISTEN_ADDRESS = /^(.+):(\d{1,5})$/;
const Listen = Object.freeze({ HOST: 1, PORT: 2 });
const Exit = Object.freeze({ SERVING: 0, USAGE: 1, BUSY: 3 });
const FOREGROUND_FLAG = "--foreground";
const PID_FILE_OPTION = "pid-file";
const CHILD_STDIO = Object.freeze(["ignore", "pipe", "pipe"]);
const PATH_TOKEN_BYTES = 16;
const PATH_TOKEN_ENCODING = "hex";
const PATH_SEPARATOR = "/";
const NEWLINE = "\n";
const HTTP_SCHEME = "http://";
const PORT_SEPARATOR = ":";
const Method = Object.freeze({ GET: "GET", HEAD: "HEAD" });
const Status = Object.freeze({ OK: 200, NOT_FOUND: 404, METHOD_NOT_ALLOWED: 405 });
const NO_STORE = "no-store";
const IPV6_SEPARATOR = ":";
const IPV6_OPEN = "[";
const IPV6_CLOSE = "]";
const Event = Object.freeze({ DATA: "data", EXIT: "exit", FINISH: "finish", ERROR: "error" });

const args = parseArgs(process.argv.slice(ARGV_START));
const file = args._[0];
const listen = typeof args.listen === "string" ? args.listen : DEFAULT_LISTEN;
const minutes = args.minutes === undefined ? DEFAULT_MINUTES : Number(args.minutes);
const usage = "usage: serve.mjs <overview-<n>.html> [--listen host:port] [--minutes N] [--pid-file PATH]";
const fail = (code, msg) => { console.error(msg); process.exit(code); };

if (!file) fail(Exit.USAGE, usage);
const m = LISTEN_ADDRESS.exec(listen);
if (!m || Number(m[Listen.PORT]) > MAX_PORT) fail(Exit.USAGE, `--listen wants host:port, got "${listen}"\n${usage}`);
if (!(minutes > 0)) fail(Exit.USAGE, `--minutes wants a number above 0, got "${args.minutes}"\n${usage}`);
let page;
try { page = readFileSync(file); } catch (e) { fail(Exit.USAGE, `cannot read ${file}: ${e.code ?? e.message}`); }

if (!args.foreground) {
  // Start the server as a detached child, print the first line it writes, and leave it running.
  const child = spawn(process.execPath, [fileURLToPath(import.meta.url), ...process.argv.slice(ARGV_START), FOREGROUND_FLAG],
    { detached: true, stdio: [...CHILD_STDIO] });
  if (typeof args[PID_FILE_OPTION] === "string") writeFileSync(args[PID_FILE_OPTION], String(child.pid) + NEWLINE);
  let out = "", err = "";
  child.stderr.on(Event.DATA, (d) => { err += d; });
  child.stdout.on(Event.DATA, (d) => {
    out += d;
    const nl = out.indexOf(NEWLINE);
    if (nl < 0) return;
    process.stdout.write(out.slice(0, nl + 1));
    child.stdout.destroy(); child.stderr.destroy(); child.unref();
    process.exit(Exit.SERVING);
  });
  child.on(Event.EXIT, (code) => { process.stderr.write(err); process.exit(code ?? 1); });
} else {
  const host = m[Listen.HOST], port = Number(m[Listen.PORT]);
  const path = `${PATH_SEPARATOR}${randomBytes(PATH_TOKEN_BYTES).toString(PATH_TOKEN_ENCODING)}${PATH_SEPARATOR}${encodeURIComponent(basename(file))}`;
  const server = createServer((req, res) => {
    if (req.method !== Method.GET && req.method !== Method.HEAD) { res.writeHead(Status.METHOD_NOT_ALLOWED, { Allow: "GET, HEAD" }).end(); return; }
    if (req.url !== path) { res.writeHead(Status.NOT_FOUND).end(); return; }
    res.writeHead(Status.OK, { "Content-Type": "text/html; charset=utf-8", "Content-Length": page.length, "Cache-Control": NO_STORE });
    if (req.method === Method.HEAD) { res.end(); return; }
    res.on(Event.FINISH, () => { server.close(); server.closeAllConnections(); process.exit(Exit.SERVING); });
    res.end(page);
  });
  server.on(Event.ERROR, (e) => fail(Exit.BUSY, `cannot listen on ${host}:${port}: ${e.code ?? e.message}`));
  server.listen(port, host, () => {
    const shown = host.includes(IPV6_SEPARATOR) ? `${IPV6_OPEN}${host}${IPV6_CLOSE}` : host;
    process.stdout.write(HTTP_SCHEME + shown + PORT_SEPARATOR + server.address().port + path + NEWLINE);
    setTimeout(() => process.exit(Exit.SERVING), minutes * MS_PER_MINUTE).unref();
    // The parent closes our pipes once it has the line; a later write must not crash the server.
    process.stdout.on(Event.ERROR, () => {}); process.stderr.on(Event.ERROR, () => {});
  });
}
