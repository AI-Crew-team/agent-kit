// Compares the messages a lint run gave for one case with the values the case expects.
const NEWLINE = "\n";
const SPACE = " ";

/** Returns a line describing the difference, or "" when every expected value has its own message and none is left. */
export function mismatch(id, expected, messages) {
  const left = [...messages];
  const missing = [];
  for (const value of [...expected].sort((a, b) => b.length - a.length)) {
    const at = left.findIndex((m) => m.includes(value));
    if (at < 0) missing.push(value);
    else left.splice(at, 1);
  }
  if (missing.length === 0 && left.length === 0) return "";
  return `  ${id}: missing ${JSON.stringify(missing)}, unexpected ${JSON.stringify(left)}`.replaceAll(NEWLINE, SPACE);
}
