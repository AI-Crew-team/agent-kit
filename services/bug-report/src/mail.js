// Builds the raw MIME mail. Header values are either validated here or encoded, so no CR or LF
// from outside can start a new header.

const CRLF = "\r\n";
// A line that starts with a space continues the header above it.
const FOLD = `${CRLF} `;
const AT = "@";
const WORD_START = "=?UTF-8?B?";
const WORD_END = "?=";
const DASHES = "--";
const LINE_LENGTH = 76;
const LINE_PATTERN = new RegExp(`.{1,${LINE_LENGTH}}`, "g");
// UTF-8 bytes per encoded word: keeps each header line within the 76 characters of RFC 2047.
const WORD_BYTES = 39;
const BINARY_CHUNK = 0x8000;
const HEX_BASE = 16;
const HEX_WIDTH = 2;
const HEX_PAD = "0";
const HASH = "SHA-256";
const ADDRESS = /^[A-Za-z0-9.!#$%&'*+=?^_`{|}~-]+@[A-Za-z0-9.-]+$/;
const SAFE_TOKEN = /^[A-Za-z0-9._-]+$/;
const MEDIA_TYPE = /^(text|image|application|audio|video|font)\/[A-Za-z0-9.+-]+$/;
const FALLBACK_TYPE = "application/octet-stream";
const BOUNDARY_PREFIX = "=_agent-kit_";
const GMT_ZONE = /GMT$/;
const NUMERIC_ZONE = "+0000";

const encoder = new TextEncoder();

export async function sha256Hex(data) {
  const bytes = typeof data === "string" ? encoder.encode(data) : data;
  const hash = new Uint8Array(await crypto.subtle.digest(HASH, bytes));
  return Array.from(hash, (b) => b.toString(HEX_BASE).padStart(HEX_WIDTH, HEX_PAD)).join("");
}

function base64(bytes) {
  let binary = "";
  for (let i = 0; i < bytes.length; i += BINARY_CHUNK) {
    binary += String.fromCharCode(...bytes.subarray(i, i + BINARY_CHUNK));
  }
  return btoa(binary);
}

const wrap = (text) => (text.match(LINE_PATTERN) ?? []).join(CRLF);

function encodedWords(text) {
  const words = [];
  let chunk = "";
  let size = 0;
  // Iterating a string gives whole code points, so no character is split between words.
  for (const char of text) {
    const length = encoder.encode(char).length;
    if (size + length > WORD_BYTES && chunk) {
      words.push(chunk);
      chunk = "";
      size = 0;
    }
    chunk += char;
    size += length;
  }
  words.push(chunk);
  return words.map((w) => WORD_START + base64(encoder.encode(w)) + WORD_END).join(FOLD);
}

function checked(value, pattern) {
  if (typeof value !== "string" || !pattern.test(value)) throw new Error("unsafe mail header value");
  return value;
}

export const isAddress = (value) => typeof value === "string" && ADDRESS.test(value);

export const domainOf = (address) => checked(address, ADDRESS).split(AT)[1];

// attachments: [{name, type, content_base64}] with base64 already validated by the caller.
export function buildMime({ from, to, subject, body, messageId, reportId, date, attachments = [] }) {
  checked(from, ADDRESS);
  checked(to, ADDRESS);
  const boundary = BOUNDARY_PREFIX + (reportId ? checked(reportId, SAFE_TOKEN) : crypto.randomUUID());
  const delimiter = DASHES + boundary;
  const lines = [
    `From: ${from}`,
    `To: ${to}`,
    `Subject: ${encodedWords(subject)}`,
    `Date: ${new Date(date).toUTCString().replace(GMT_ZONE, NUMERIC_ZONE)}`,
    `Message-ID: <${checked(messageId, ADDRESS)}>`,
    ...(reportId ? [`X-Agent-Kit-Report: ${reportId}`] : []),
    "MIME-Version: 1.0",
    `Content-Type: multipart/mixed; boundary="${boundary}"`,
    "",
    delimiter,
    "Content-Type: text/plain; charset=utf-8",
    "Content-Transfer-Encoding: base64",
    "",
    wrap(base64(encoder.encode(body))),
  ];
  for (const a of attachments) {
    const name = checked(a.name, SAFE_TOKEN);
    const type = MEDIA_TYPE.test(a.type) ? a.type : FALLBACK_TYPE;
    lines.push(
      delimiter,
      `Content-Type: ${type}; name="${name}"`,
      `Content-Disposition: attachment; filename="${name}"`,
      "Content-Transfer-Encoding: base64",
      "",
      wrap(a.content_base64),
    );
  }
  lines.push(delimiter + DASHES, "");
  return lines.join(CRLF);
}
