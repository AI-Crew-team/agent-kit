// The real service modules behind a local HTTP server, with a fake mail sender and a fake Discord.
//   node e2e-server.mjs PORTFILE LOGDIR SERVICEDIR
// Every mail goes to LOGDIR/mail-N.eml and every Discord post to LOGDIR/discord-N.json.
// While LOGDIR/fail-mail or LOGDIR/fail-discord exists, that side fails.
import { createServer } from 'node:http';
import { existsSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { pathToFileURL } from 'node:url';



const ORIGIN = 'http://127.0.0.1';
const INTAKE = 'src/intake.js';
const D1_SHIM = 'test/helpers/d1.mjs';
const SCHEMA = 'schema.sql';
const MAIL_FLAG = 'fail-mail';
const DISCORD_FLAG = 'fail-discord';
const MAIL_STEM = 'mail-';
const MAIL_END = '.eml';
const POST_STEM = 'discord-';
const POST_END = '.json';
const DOWN = 'down';
const MESSAGE = 'message';
const BODYLESS = Object.freeze(['GET', 'HEAD']);
const DUPLEX = 'half';
const FIRST_ARGUMENT = 2;
const [portFile, logDir, serviceDir] = process.argv.slice(FIRST_ARGUMENT);
const HOST = '127.0.0.1';
const OUTAGE_STATUS = 500;
const load = (path) => import(pathToFileURL(join(serviceDir, path)).href);
const { handleReport } = await load(INTAKE);
const { makeEnv } = await load(D1_SHIM);

const env = makeEnv(join(serviceDir, SCHEMA));
let mails = 0;
let posts = 0;
const deps = {
  now: () => Date.now(),
  sendEmail: async ({ raw }) => {
    if (existsSync(join(logDir, MAIL_FLAG))) throw new Error('mail is down');
    const bytes = Buffer.from(await new Response(raw).arrayBuffer());
    mails += 1;
    writeFileSync(join(logDir, MAIL_STEM + mails + MAIL_END), bytes);
  },
  fetch: async (url, init) => {
    posts += 1;
    writeFileSync(join(logDir, POST_STEM + posts + POST_END), String(init.body));
    if (existsSync(join(logDir, DISCORD_FLAG))) return new Response(DOWN, { status: OUTAGE_STATUS });
    return Response.json({ id: MESSAGE });
  },
};

const server = createServer(async (req, res) => {
  const waiting = [];
  try {
    const hasBody = !BODYLESS.includes(req.method);
    const request = new Request(ORIGIN + req.url, {
      method: req.method,
      headers: { ...req.headers, 'cf-connecting-ip': req.socket.remoteAddress },
      ...(hasBody ? { body: Readable.toWeb(req), duplex: DUPLEX } : {}),
    });
    const response = await handleReport(request, env, { waitUntil: (p) => waiting.push(p) }, deps);
    await Promise.allSettled(waiting);
    res.writeHead(response.status, Object.fromEntries(response.headers));
    res.end(Buffer.from(await response.arrayBuffer()));
  } catch (error) {
    console.error(error);
    res.writeHead(OUTAGE_STATUS);
    res.end();
  }
});
server.listen(0, HOST, () => writeFileSync(portFile, String(server.address().port)));
