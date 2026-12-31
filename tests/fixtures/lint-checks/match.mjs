// Compares the messages a lint run gave for one case with the values the case expects.
const NEWLINE = "\n";
const SPACE = " ";
const PLACEHOLDER = /\{(\w+)\}/g;
const DIFFERENCE = "  {id}: missing {missing}, unexpected {left}";

/** The text with each {name} replaced by that value. */
export const fill = (text, values) => text.replace(PLACEHOLDER, (_, name) => values[name]);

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
  const values = { id, missing: JSON.stringify(missing), left: JSON.stringify(left) };
  return fill(DIFFERENCE, values).replaceAll(NEWLINE, SPACE);
}
