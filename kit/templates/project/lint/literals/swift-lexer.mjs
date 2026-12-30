// Reads Swift source into a tree of tokens, without Swift tools: comments are dropped, a string keeps the code of its
// interpolations, and each bracket pair is one group. Source it cannot read to the end throws SwiftError.
export const Kind = Object.freeze({
  WORD: "word", INDEX: "index", NUMBER: "number", STRING: "string", REGEX: "regex", OPERATOR: "operator",
  PUNCTUATION: "punctuation", GROUP: "group",
});

const MESSAGES = Object.freeze({
  STRING: "a string without an end",
  COMMENT: "a comment without an end",
  REGEX: "a regex literal without an end",
  NAME: "a name in backticks without an end",
  UNCLOSED: "a bracket that is not closed",
  EXTRA: "a closing bracket without its opening one",
});
const PAIRS = Object.freeze({ "(": ")", "[": "]", "{": "}" });
const CLOSERS = Object.freeze(new Set(Object.values(PAIRS)));
const PAREN_OPEN = "(";
const PAREN_CLOSE = ")";
const BRACE_OPEN = "{";
const BRACE_CLOSE = "}";
const CLASS_OPEN = "[";
const CLASS_CLOSE = "]";
const NEWLINE = "\n";
const EMPTY = "";
const HASH = "#";
const QUOTE = '"';
const TRIPLE_QUOTE = '"""';
const SLASH = "/";
const BACKSLASH = "\\";
const BACKTICK = "`";
const DOT = ".";
const AT = "@";
const SHEBANG = "#!";
const LINE_COMMENT = "//";
const COMMENT_OPEN = "/*";
const COMMENT_CLOSE = "*/";
const UNICODE_ESCAPE = "u";
const ESCAPES = Object.freeze({ n: NEWLINE, t: "\t", r: "\r", 0: "\0", "\\": BACKSLASH, '"': QUOTE, "'": "'" });
const HEX = 16;
const LAST_CODE_POINT = 0x10ffff;
const PAIR = 2;
const Piece = Object.freeze({ RAW: "raw", ESCAPED: "escaped", CONTINUED: "continued", CODE: "code" });
export const GAP = "${…}";

const SPACE = /\s/;
const BLANKS_TO_LINE_END = /[ \t]*\n/y;
const LEADING_BLANKS = /^[ \t]+/;
const OPENING_LINE = /^[ \t]*\n/;
const CLOSING_LINE = /\n([ \t]*)$/;
const HASHES = /#*/y;
const UNICODE_BODY = /\{([0-9a-fA-F]+)\}/y;
const WORD = /[@#]?[\p{L}_$][\p{L}\p{N}\p{M}_$]*/uy;
const WORD_START = /[\p{L}_$]/u;
const DIGIT = /\d/;
const INDEX = /\d+/y;
const NUMBER = /0x[\da-fA-F_]+(?:\.[\da-fA-F_]+)?(?:[pP][+-]?\d+)?|0b[01_]+|0o[0-7_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d[\d_]*)?/y;
// a slash is part of an operator such as `+/-`, unless it begins a comment
const OPERATOR = /(?:[=\-+!*%<>&|^~?.]|\/(?![/*]))+/y;
const SLASH_OPERATOR = /\/[=\-+!*%<>&|^~?.]*/y;
const POSTFIX = /^[!?]+$/;
const NOT = "!";
// `!/re/` negates a regex, it is no operator of its own
const NEGATES_SLASH = "!/";
// any other operator is postfix when one of these, or the end of the file, follows it: `13...`, `Set<String>`
const AFTER_POSTFIX = /[\s)\]},;:]/;
// a slash that can only refer to the operator, where an expression begins: the line or the argument ends after it, as in
// `"/": /,` or `reduce(1, /)`; a comma with code against it, as in `/,\s*`, is the start of a regex
const REFERENCE = /\/[=\-+!*%<>&|^~?.]*(?=[ \t]*(?:$|[\n)\]}]|\/[/*]|,(?:\s|$|\/[/*])))/y;
// a case path such as `/Action.child`: a type and its members, then the end of the argument or line
const CASE_PATH = /\/\p{Lu}[\p{L}\p{N}_]*(?:\.{1,2}[\p{L}_][\p{L}\p{N}_]*)+(?=[ \t]*(?:$|[,)\]\n]|\/[/*]))/uy;
// a bare regex cannot begin with these; a slash before them is the operator
const NOT_A_REGEX_START = /[\s)\]]/;
const BLANK = /[ \t]/;
const DECLARES_OPERATOR = Object.freeze(new Set(["func", "operator"]));
// words after which an expression begins
const BEFORE_EXPRESSION = Object.freeze(new Set([
  "return", "try", "await", "in", "case", "where", "if", "guard", "while", "throw", "else", "switch", "is", "as", "yield",
  "repeat", "func", "operator", "consume", "copy",
]));

export class SwiftError extends Error {
  constructor(line, message) {
    super(message);
    this.line = line;
  }
}

function matchAt(expression, text, at) {
  expression.lastIndex = at;
  return expression.exec(text);
}

/** Does a value end with this token, so that a slash after it divides? */
export const isValue = (token) =>
  !!token && (token.kind === Kind.WORD ? !BEFORE_EXPRESSION.has(token.text) : token.kind !== Kind.PUNCTUATION && (token.kind !== Kind.OPERATOR || token.postfix));

class Lexer {
  constructor(source) {
    this.source = source;
    this.at = 0;
    this.line = 1;
  }

  fail(message, line = this.line) {
    throw new SwiftError(line, message);
  }

  starts(text) {
    return this.source.startsWith(text, this.at);
  }

  // is there a space here? A comment counts as one.
  blank() {
    return SPACE.test(this.source[this.at] ?? EMPTY) || this.starts(LINE_COMMENT) || this.starts(COMMENT_OPEN);
  }

  // moves to `to`, counting the lines passed
  move(to) {
    for (let at = this.source.indexOf(NEWLINE, this.at); at >= 0 && at < to; at = this.source.indexOf(NEWLINE, at + 1)) this.line += 1;
    this.at = to;
  }

  /** Skips whitespace and comments; true when there was a line break. */
  trivia() {
    const line = this.line;
    for (;;) {
      if (SPACE.test(this.source[this.at] ?? EMPTY)) this.move(this.at + 1);
      else if (this.starts(LINE_COMMENT)) {
        const end = this.source.indexOf(NEWLINE, this.at);
        this.move(end < 0 ? this.source.length : end);
      } else if (this.starts(COMMENT_OPEN)) this.blockComment();
      else return this.line !== line;
    }
  }

  blockComment() {
    const line = this.line;
    let depth = 0;
    do {
      if (this.at >= this.source.length) this.fail(MESSAGES.COMMENT, line);
      if (this.starts(COMMENT_OPEN)) {
        depth += 1;
        this.move(this.at + PAIR);
      } else if (this.starts(COMMENT_CLOSE)) {
        depth -= 1;
        this.move(this.at + PAIR);
      } else this.move(this.at + 1);
    } while (depth);
  }

  /** The tokens up to the closing bracket `closer`, or to the end of the source without one. */
  tokens(closer, openLine) {
    const items = [];
    for (;;) {
      const from = this.at;
      const newline = this.trivia();
      const space = this.at !== from;
      const char = this.source[this.at];
      if (char === undefined) {
        if (closer) this.fail(MESSAGES.UNCLOSED, openLine);
        return items;
      }
      if (CLOSERS.has(char)) {
        if (char !== closer) this.fail(MESSAGES.EXTRA);
        this.at += 1;
        return items;
      }
      const token = this.token(char, items.at(-1), newline);
      token.newline = newline;
      token.space = space;
      token.spaceAfter = this.blank();
      items.push(token);
    }
  }

  take(kind, text, line = this.line) {
    this.at += text.length;
    return { kind, text, line };
  }

  token(char, previous, newline) {
    const line = this.line;
    if (Object.hasOwn(PAIRS, char)) {
      this.at += 1;
      const items = this.tokens(PAIRS[char], line);
      return { kind: Kind.GROUP, text: char, line, items };
    }
    if (char === QUOTE) return this.string(0);
    if (char === HASH) {
      const hashes = matchAt(HASHES, this.source, this.at)[0].length;
      if (this.source[this.at + hashes] === QUOTE) return this.string(hashes);
      if (this.source[this.at + hashes] === SLASH) return this.extendedRegex(hashes);
    }
    if (char === SLASH) return this.slash(previous, newline);
    if (char === BACKTICK) return this.quotedName();
    if (DIGIT.test(char)) {
      const afterDot = previous?.text === DOT;
      const found = matchAt(afterDot ? INDEX : NUMBER, this.source, this.at)[0];
      return this.take(afterDot ? Kind.INDEX : Kind.NUMBER, found);
    }
    const word = char === AT || char === HASH || WORD_START.test(char) ? matchAt(WORD, this.source, this.at) : null;
    if (word) return this.take(Kind.WORD, word[0]);
    const run = matchAt(OPERATOR, this.source, this.at)?.[0];
    const operator = run?.startsWith(NEGATES_SLASH) ? NOT : run;
    if (!operator || operator === DOT) return this.take(Kind.PUNCTUATION, char);
    const token = this.take(Kind.OPERATOR, operator);
    const after = this.source[this.at];
    const ends = POSTFIX.test(operator) || after === undefined || AFTER_POSTFIX.test(after) || this.blank();
    token.postfix = ends && isValue(previous) && !SPACE.test(this.source[this.at - operator.length - 1]);
    return token;
  }

  quotedName() {
    const end = this.source.indexOf(BACKTICK, this.at + 1);
    const name = this.source.slice(this.at, end + 1);
    if (end < 0 || name.includes(NEWLINE)) this.fail(MESSAGES.NAME);
    return this.take(Kind.WORD, name);
  }

  // a regex literal or the division operator
  slash(previous, newline) {
    const next = this.source[this.at + 1];
    const value = isValue(previous) && !(previous.text === BRACE_OPEN && newline);
    const prefix = !value || (newline && next !== undefined && !SPACE.test(next));
    const reference = !value && !!matchAt(REFERENCE, this.source, this.at);
    if (prefix && !DECLARES_OPERATOR.has(previous?.text) && next !== undefined && !NOT_A_REGEX_START.test(next)) {
      const end = this.bareRegexEnd();
      if (end !== undefined) return this.take(Kind.REGEX, this.source.slice(this.at, end));
      // read as an operator, the rest of a regex would be lost or taken for code
      if (!value && !reference && !matchAt(CASE_PATH, this.source, this.at)) this.fail(MESSAGES.REGEX);
    }
    const token = this.take(Kind.OPERATOR, matchAt(SLASH_OPERATOR, this.source, this.at)[0]);
    // the operator as a value ends its expression: the next line does not go on with it
    token.postfix = reference;
    return token;
  }

  // the end of /.../ from here; undefined when there is none on this line
  bareRegexEnd() {
    let depth = 0;
    let inClass = false;
    for (let at = this.at + 1; ; at += 1) {
      const char = this.source[at];
      if (char === undefined || char === NEWLINE) return undefined;
      if (char === BACKSLASH) at += 1;
      else if (char === SLASH) return BLANK.test(this.source[at - 1]) ? undefined : at + 1;
      else if (inClass) inClass = char !== CLASS_CLOSE;
      else if (char === CLASS_OPEN) inClass = true;
      else if (char === PAREN_OPEN) depth += 1;
      else if (char === PAREN_CLOSE) {
        if (!depth) return undefined;
        depth -= 1;
      }
    }
  }

  extendedRegex(hashes) {
    const line = this.line;
    const start = this.at;
    const closer = SLASH + HASH.repeat(hashes);
    this.at += hashes + 1;
    const multiline = !!matchAt(BLANKS_TO_LINE_END, this.source, this.at);
    while (!this.starts(closer)) {
      const char = this.source[this.at];
      if (char === undefined || (char === NEWLINE && !multiline)) this.fail(MESSAGES.REGEX, line);
      this.move(this.at + (char === BACKSLASH ? PAIR : 1));
    }
    this.at += closer.length;
    return { kind: Kind.REGEX, text: this.source.slice(start, this.at), line };
  }

  string(hashes) {
    const line = this.line;
    this.at += hashes;
    const multiline = this.starts(TRIPLE_QUOTE) && !!matchAt(BLANKS_TO_LINE_END, this.source, this.at + TRIPLE_QUOTE.length);
    if (!hashes && !multiline && this.starts(TRIPLE_QUOTE)) this.fail(MESSAGES.STRING);
    const quote = multiline ? TRIPLE_QUOTE : QUOTE;
    const closer = quote + HASH.repeat(hashes);
    const escape = BACKSLASH + HASH.repeat(hashes);
    this.at += quote.length;
    const pieces = [];
    const add = (type, text) => {
      if (pieces.at(-1)?.type === type && type === Piece.RAW) pieces.at(-1).text += text;
      else pieces.push({ type, text });
    };
    while (!this.starts(closer)) {
      const char = this.source[this.at];
      if (char === undefined || (char === NEWLINE && !multiline)) this.fail(MESSAGES.STRING, line);
      if (!this.starts(escape)) {
        add(Piece.RAW, char);
        this.move(this.at + 1);
        continue;
      }
      this.at += escape.length;
      const next = this.source[this.at];
      const continued = multiline && matchAt(BLANKS_TO_LINE_END, this.source, this.at);
      if (next === PAREN_OPEN) {
        this.at += 1;
        const from = this.line;
        const items = this.tokens(PAREN_CLOSE, from);
        if (!multiline && this.line !== from) this.fail(MESSAGES.STRING, from);
        pieces.push({ type: Piece.CODE, text: GAP, items });
      } else if (continued) {
        add(Piece.CONTINUED, EMPTY);
        this.move(this.at + continued[0].length);
      } else {
        if (next === undefined || next === NEWLINE) this.fail(MESSAGES.STRING, line);
        add(Piece.ESCAPED, this.escaped(next));
      }
    }
    this.at += closer.length;
    if (multiline) stripLayout(pieces);
    const code = pieces.filter((piece) => piece.type === Piece.CODE);
    return {
      kind: Kind.STRING,
      line,
      text: pieces.map((piece) => piece.text).join(EMPTY),
      value: pieces.filter((piece) => piece.type !== Piece.CODE).map((piece) => piece.text).join(EMPTY),
      codes: code.map((piece) => piece.items),
    };
  }

  // the character an escape stands for; `at` is on the letter after the backslash
  escaped(letter) {
    this.at += 1;
    const body = letter === UNICODE_ESCAPE && matchAt(UNICODE_BODY, this.source, this.at);
    if (body) {
      this.at += body[0].length;
      const point = Number.parseInt(body[1], HEX);
      return point <= LAST_CODE_POINT ? String.fromCodePoint(point) : body[0];
    }
    return Object.hasOwn(ESCAPES, letter) ? ESCAPES[letter] : BACKSLASH + letter;
  }
}

// What a multi-line string holds: without the line breaks at its delimiters and the indentation of the closing one.
function stripLayout(pieces) {
  const last = pieces.at(-1);
  const indent = (last?.type === Piece.RAW && CLOSING_LINE.exec(last.text)?.[1]) || EMPTY;
  pieces.forEach((piece, index) => {
    if (piece.type !== Piece.RAW) return;
    piece.text = piece.text.replaceAll(NEWLINE + indent, NEWLINE);
    if (pieces[index - 1]?.type === Piece.CONTINUED) piece.text = piece.text.replace(LEADING_BLANKS, EMPTY);
  });
  const first = pieces[0];
  if (first?.type === Piece.RAW) first.text = first.text.replace(OPENING_LINE, EMPTY);
  if (last?.type === Piece.RAW && last.text.endsWith(NEWLINE)) last.text = last.text.slice(0, -1);
}

/** The token tree of a whole file. */
export function lex(source) {
  const lexer = new Lexer(source);
  if (source.startsWith(SHEBANG)) {
    const end = source.indexOf(NEWLINE);
    lexer.move(end < 0 ? source.length : end);
  }
  return lexer.tokens();
}
