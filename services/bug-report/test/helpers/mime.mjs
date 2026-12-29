// A small MIME reader for the tests: the top headers and every leaf part with its decoded bytes.
//   node mime.mjs FILE   prints {headers, leaves:[{type, filename, text, sha256}]}
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const LATIN1 = 'latin1';
const UTF8 = 'utf8';
const BASE64 = 'base64';
const HEX_TEXT = 'hex';
const SHA256 = 'sha256';
const B_ENCODING = 'b';
const JOINED_WORDS = '?==?';
const CONTENT_TYPE = 'content-type';
const ENCODING_HEADER = 'content-transfer-encoding';
const DISPOSITION = 'content-disposition';
const SEVEN_BIT = '7bit';
const QUOTED_PRINTABLE = 'quoted-printable';
const PLAIN = 'text/plain';
const BETWEEN_WORDS = /\?=\s+=\?/g;
const ENCODED_WORD = /=\?utf-8\?([bq])\?([^?]*)\?=/gi;
const UNDERSCORE = /_/g;
const SOFT_BREAK = /=\r?\n/g;
const ESCAPED_OR_CHAR = /=([0-9A-F]{2})|([\s\S])/gi;
const BLANK_LINE = /\r?\n\r?\n/;
const FOLDING = /\r?\n[ \t]+/g;
const NEWLINE = /\r?\n/;
const BOUNDARY = /boundary="?([^";]+)"?/i;
const FILENAME = /filename="?([^";]+)"?/i;
const REGEX_SPECIAL = /[.*+?^${}()|[\]\\]/g;
const LEADING_BREAK = /^\r?\n/;
const ESCAPED_MATCH = '\\$&';
const SPACE = ' ';
const FILE_ARGUMENT = 2;
const COLON = ':';
const LINE_FEED = '\n';
const BOUNDARY_BEFORE = '\\r?\\n--';
const BOUNDARY_AFTER = '(?:--)?[ \\t]*';

const HEX = 16;
const words = (value) => value
  .replace(BETWEEN_WORDS, JOINED_WORDS)
  .replace(ENCODED_WORD, (_, kind, data) => (kind.toLowerCase() === B_ENCODING
    ? Buffer.from(data, BASE64).toString(UTF8)
    : unquote(data.replace(UNDERSCORE, SPACE)).toString(UTF8)));

function unquote(text) {
  const joined = text.replace(SOFT_BREAK, '');
  const bytes = [];
  for (const [, hex, other] of joined.matchAll(ESCAPED_OR_CHAR)) {
    bytes.push(hex ? Buffer.from([parseInt(hex, HEX)]) : Buffer.from(other, LATIN1));
  }
  return Buffer.concat(bytes);
}

// text is read as latin1 so that one character is one byte
function split(text) {
  const end = BLANK_LINE.exec(text);
  const head = end ? text.slice(0, end.index) : text;
  const headers = {};
  for (const line of head.replace(FOLDING, SPACE).split(NEWLINE)) {
    const colon = line.indexOf(COLON);
    const name = line.slice(0, colon).toLowerCase();
    headers[name] = words(Buffer.from(line.slice(colon + 1).trim(), LATIN1).toString(UTF8));
  }
  return { headers, body: end ? text.slice(end.index + end[0].length) : '' };
}

function leaves(part, out) {
  const type = part.headers[CONTENT_TYPE] ?? PLAIN;
  const boundary = BOUNDARY.exec(type)?.[1];
  if (boundary) {
    const escaped = boundary.replace(REGEX_SPECIAL, ESCAPED_MATCH);
    const pieces = (LINE_FEED + part.body).split(new RegExp(BOUNDARY_BEFORE + escaped + BOUNDARY_AFTER));
    for (const piece of pieces.slice(1, -1)) leaves(split(piece.replace(LEADING_BREAK, '')), out);
    return out;
  }
  const encoding = (part.headers[ENCODING_HEADER] ?? SEVEN_BIT).toLowerCase();
  let bytes;
  if (encoding === BASE64) bytes = Buffer.from(part.body, BASE64);
  else if (encoding === QUOTED_PRINTABLE) bytes = unquote(part.body);
  else bytes = Buffer.from(part.body, LATIN1);
  const disposition = part.headers[DISPOSITION] ?? '';
  const filename = FILENAME.exec(disposition)?.[1] ?? null;
  out.push({ type, filename, text: bytes.toString(UTF8), sha256: createHash(SHA256).update(bytes).digest(HEX_TEXT) });
  return out;
}

export function parseMail(raw) {
  const top = split(Buffer.from(raw).toString(LATIN1));
  return { headers: top.headers, leaves: leaves(top, []) };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(JSON.stringify(parseMail(readFileSync(process.argv[FILE_ARGUMENT]))));
