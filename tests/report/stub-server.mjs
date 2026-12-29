// The report endpoint for the client suites: logs every request and answers as the plan file says.
//   node stub-server.mjs PORTFILE LOGDIR PLANFILE
// The plan is {status, body?, location?}; without a body an accepting answer echoes the request's Idempotency-Key.
import { createServer } from 'node:http';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const REQUEST_STEM = 'req-';
const BODY_END = '.body';
const HEAD_END = '.json';
const UTF8 = 'utf8';
const DATA = 'data';
const END = 'end';
const JSON_TYPE = 'application/json';
const ID_HEADER = 'idempotency-key';
const ACCEPTED = 'accepted';

const FIRST_ARGUMENT = 2;
const [portFile, logDir, planFile] = process.argv.slice(FIRST_ARGUMENT);
const HOST = '127.0.0.1';
const ACCEPTED_STATUS = 202;
let count = 0;

const server = createServer((req, res) => {
  const chunks = [];
  req.on(DATA, (chunk) => chunks.push(chunk));
  req.on(END, () => {
    count += 1;
    writeFileSync(join(logDir, REQUEST_STEM + count + BODY_END), Buffer.concat(chunks));
    writeFileSync(join(logDir, REQUEST_STEM + count + HEAD_END), JSON.stringify({ method: req.method, url: req.url, headers: req.headers }));
    let plan = { status: ACCEPTED_STATUS };
    try { plan = JSON.parse(readFileSync(planFile, UTF8)); } catch { /* no plan yet: accept */ }
    const body = plan.body ?? JSON.stringify({ id: req.headers[ID_HEADER], status: ACCEPTED });
    res.writeHead(plan.status, { 'content-type': JSON_TYPE, ...(plan.location ? { location: plan.location } : {}) });
    res.end(body);
  });
});
server.listen(0, HOST, () => writeFileSync(portFile, String(server.address().port)));
