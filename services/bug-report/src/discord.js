// The Discord notice. Every value in it is treated as hostile: no mention may ping and no
// markdown or link may render.

const TITLE_MAX = 120;
const FIELD_MAX = 100;
const ELLIPSIS = "…";
const ZERO_WIDTH_SPACE = "\u200B";
// Control and format characters (newlines, bidi overrides) and line separators become a space.
const UNPRINTABLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+/gu;
const SPACE = " ";
const NEWLINE = "\n";
const TITLE_KEY = "title";
const MARKDOWN = /[\\*_~`|>#[\]()]/g;
const ESCAPED = "\\$&";
const MENTION_STARTS = /[@<]/g;
const BROKEN_MENTION = `$&${ZERO_WIDTH_SPACE}`;
const SCHEME = /:\/\//g;
const BROKEN_SCHEME = `:${ZERO_WIDTH_SPACE}//`;
const SUPPRESS_EMBEDS = 4;
const Label = Object.freeze({
  title: "Title",
  impact: "Impact",
  version: "Version",
  platform: "Platform",
  provider: "Provider",
});

function clean(value, max) {
  const chars = Array.from(String(value ?? "").replace(UNPRINTABLE, SPACE).trim());
  const cut = chars.length > max ? chars.slice(0, max - 1).join("") + ELLIPSIS : chars.join("");
  // Escape first: the mention breaker must not end up between a backslash and its character.
  return cut.replace(MARKDOWN, ESCAPED).replace(MENTION_STARTS, BROKEN_MENTION).replace(SCHEME, BROKEN_SCHEME);
}

export function buildMessage(summary, id, env) {
  const lines = [];
  for (const [key, label] of Object.entries(Label)) {
    const text = clean(summary?.[key], key === TITLE_KEY ? TITLE_MAX : FIELD_MAX);
    if (text) lines.push(`${label}: ${text}`);
  }
  lines.push(`Report ID: ${id}`);
  if (env.MAIL_LINK_BASE) lines.push(`Mail: ${env.MAIL_LINK_BASE}${id}`);
  return { content: lines.join(NEWLINE), allowed_mentions: { parse: [] }, flags: SUPPRESS_EMBEDS };
}
