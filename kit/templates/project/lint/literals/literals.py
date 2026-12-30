#!/usr/bin/env python3
"""Hard-coded value check for Python and shell (house rule: no hard-coded values, no magic numbers).

    literals.py py [--json] [--no-text] [--key=NAME]... [--] FILE...
                                                       Python, through ast: the rule of no-literal-values.js
    literals.py sh [--json] [--] FILE...               shell: numbers only (a shell word cannot be told from a value)

Python allows 0, 1, -1, "", True/False/None, docstrings, the keys of a dict literal, `__name__ == "__main__"`, and any
value inside an UPPER_CASE assignment (tuple targets too, a lambda body excepted). It also allows the names that must
stand as written: `__all__` entries, `Literal[...]`, string annotations, and the first argument of `_`, `gettext`,
`ngettext` (both messages) and of each --key function. An f-string with any literal part is a value. With --no-text,
strings that hold text a person reads are allowed and f-strings are not reported (a separator such as "\n" is a value
either way).
Shell is read with a scanner that knows quotes, `$(...)`, `${...}`, `$'...'`, comments and heredocs. A number may stand
only in a constant statement (`readonly`, `declare -r`, `local -r`, or only `NAME=value`), in a quoted value
given to an UPPER_CASE name, as 0 or 1, as a positional parameter or a file descriptor, in a comment or a heredoc body,
inside a word with letters, a slash or a backslash (`feature/7`, `-f2`, `\2`), or in a double-quoted string with a
space and a word of three letters or more (text a person reads). Single-quoted strings are code (awk, jq, sed, perl)
and are checked, except their own `#` comments.
In every language a constant named after its own value (`N_10 = 10`, `ITEM_669=669`) is a finding: name what it means.
Prints file:line: message for each finding (--json: a list of file, line, key, message).
Exits 1 when there is one, 2 when a file cannot be read or parsed.
"""
import ast
import json
import re
import sys

EXIT_FINDINGS = 1
EXIT_CANNOT = 2
ARGS_START = 2
MODE_ARG = 1
ALLOWED_NUMBERS = {0, 1, -1}
CONSTANT_NAME = re.compile(r"^_?[A-Z][A-Za-z0-9_]*$")
SHEBANG = "#!"
ATTR_ID = "id"
ATTR_VALUE = "value"
DECODE_ERRORS = "replace"
WHITESPACE = re.compile(r"\s")
MAIN_GUARD = {"__name__", "__main__"}
EXPORTS_NAME = "__all__"
LITERAL_TYPE = "Literal"
# how many leading arguments of a call are messages or keys
MESSAGE_ARGUMENTS = {"_": 1, "gettext": 1, "ngettext": 2}
KEY_ARGUMENTS = 1
FLAG_KEY = "--key="
ENCODING = "utf-8"
MODE_PY = "py"
MODE_SH = "sh"
NAMED_BY_VALUE = "named-by-value:"
FLAG_JSON = "--json"
FLAG_NO_TEXT = "--no-text"
END_OF_FLAGS = "--"
MESSAGE_NAMED = "constant {} is named after its value: name what the value means"
MESSAGE_VALUE = "hard-coded value {}: name it as an UPPER_CASE constant"
LINE_FORMAT = "{file}:{line}: {message}"
CANNOT_FORMAT = "literals.py cannot check {}: {}"

SH_NAMED_BY_VALUE = re.compile(r"^\s*(?:readonly\s+|declare\s+-\w*r\w*\s+|local\s+-\w*r\w*\s+|export\s+)?([A-Z][A-Z0-9_]*)=[\"']?(-?\d+)[\"']?\s*$")
NAME_GROUP = 1
VALUE_GROUP = 2
NAME_VALUE_JOIN = "_"
MINUS = "-"
SH_CONSTANT_STATEMENT = re.compile(r"^\s*(?:readonly|declare\s+-[a-zA-Z]*r[a-zA-Z]*|local\s+-[a-zA-Z]*r[a-zA-Z]*)\s")
SH_ONLY_ASSIGN = re.compile(r"^\s*(?:export\s+)?[A-Z][A-Z0-9_]*=\S*\s*$")
SH_POSITIONAL = re.compile(r"\$\{?#?\d+\}?|\$\{[@*]:\d+\}")
SH_FD = re.compile(r"\d+(?=[<>])|(?<=[<>]&)\d+")
SH_NUMBER = re.compile(r"(?<![\w.$/\\-])-?\d+(?:\.\d+)?(?![\w.?/-])")


def is_text(value):
    return bool(WHITESPACE.search(value) and value.strip())


def outside_lambdas(node):
    """The node and what is under it, without the bodies of lambdas."""
    yield node
    for child in ast.iter_child_nodes(node):
        if not (isinstance(node, ast.Lambda) and child is node.body):
            yield from outside_lambdas(child)


def strings_in(node):
    if node is None:
        return
    for sub in ast.walk(node):
        if isinstance(sub, ast.Constant) and isinstance(sub.value, str):
            yield sub


def name_of(node):
    if isinstance(node, ast.Name):
        return node.id
    return node.attr if isinstance(node, ast.Attribute) else None


def keys_in(node):
    """A key may be chosen by `a if x else b`; then each branch is a key."""
    if isinstance(node, ast.IfExp):
        yield from keys_in(node.body)
        yield from keys_in(node.orelse)
    elif isinstance(node, ast.Constant) and isinstance(node.value, str):
        yield node


def names_as_written(node, message_arguments):
    """The constants at this node that code or a translation tool needs where they stand."""
    if isinstance(node, (ast.Assign, ast.AnnAssign, ast.AugAssign)):
        targets = node.targets if isinstance(node, ast.Assign) else [node.target]
        if any(name_of(target) == EXPORTS_NAME for target in targets):
            yield from strings_in(node.value)
    if isinstance(node, (ast.arg, ast.AnnAssign)):
        yield from strings_in(node.annotation)
    if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
        yield from strings_in(node.returns)
    if isinstance(node, ast.Subscript) and name_of(node.value) == LITERAL_TYPE:
        yield from (sub for sub in ast.walk(node.slice) if isinstance(sub, ast.Constant))
    if isinstance(node, ast.Call):
        for argument in node.args[: message_arguments.get(name_of(node.func), 0)]:
            yield from keys_in(argument)


def py_findings(path, text_mode, key_functions):
    tree = ast.parse(open(path, encoding=ENCODING).read(), path)
    allowed = set()
    formatted = []
    format_specs = set()
    message_arguments = {**MESSAGE_ARGUMENTS, **{name: KEY_ARGUMENTS for name in key_functions}}
    for node in ast.walk(tree):
        allowed.update(id(found) for found in names_as_written(node, message_arguments))
        if isinstance(node, ast.FormattedValue) and node.format_spec:
            format_specs.add(id(node.format_spec))
        if isinstance(node, ast.Dict):
            allowed.update(id(key) for key in node.keys if isinstance(key, ast.Constant))
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) and node.body:
            first = node.body[0]
            if isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant):
                allowed.add(id(first.value))
        if isinstance(node, (ast.Assign, ast.AnnAssign)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            names = [n for t in targets for n in (t.elts if isinstance(t, ast.Tuple) else [t])]
            if isinstance(node.value, ast.Constant) and len(names) == 1 and isinstance(names[0], ast.Name):
                v = node.value.value
                if isinstance(v, int) and not isinstance(v, bool) and names[0].id.endswith(NAME_VALUE_JOIN + str(abs(v))):
                    yield node.lineno, NAMED_BY_VALUE + names[0].id
            if all(isinstance(n, ast.Name) and CONSTANT_NAME.match(n.id) for n in names):
                allowed.update(id(sub) for sub in outside_lambdas(node))
        if isinstance(node, ast.JoinedStr):
            formatted.append(node)
            for sub in node.values:
                allowed.add(id(sub))
        if isinstance(node, ast.Compare):
            names = {getattr(n, ATTR_ID, None) for n in [node.left, *node.comparators]} | {
                getattr(n, ATTR_VALUE, None) for n in [node.left, *node.comparators]
            }
            if MAIN_GUARD <= names:
                for sub in ast.walk(node):
                    allowed.add(id(sub))
        if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub) and isinstance(node.operand, ast.Constant):
            if node.operand.value == 1:
                allowed.add(id(node.operand))
    for node in ast.walk(tree):
        if not isinstance(node, ast.Constant) or id(node) in allowed:
            continue
        v = node.value
        if v is None or isinstance(v, bool) or v is Ellipsis:
            continue
        if isinstance(v, (int, float)) and v in ALLOWED_NUMBERS:
            continue
        text = v.decode(ENCODING, DECODE_ERRORS) if isinstance(v, bytes) else v
        if isinstance(text, str) and (len(text) == 0 or (not text_mode and is_text(text))):
            continue
        yield node.lineno, repr(v)
    for node in formatted:
        if id(node) in format_specs:
            continue
        parts = [part.value for part in node.values if isinstance(part, ast.Constant)]
        if text_mode and id(node) not in allowed and any(parts):
            yield node.lineno, ast.unparse(node)


NEWLINE = "\n"
BLANK = " "
SINGLE = "'"
DOUBLE = '"'
BACKSLASH = "\\"
DOLLAR = "$"
HASH = "#"
OPEN_PAREN = "("
CLOSE_PAREN = ")"
OPEN_BRACE = "{"
CLOSE_BRACE = "}"
HEREDOC_OP = "<<"
HERESTRING_OP = "<<<"
COMMENT_STARTERS = set(" \t\n;|&(")
CONSTANT_BEFORE = re.compile(r"(?:^|[\s;])[A-Z][A-Z0-9_]*=$")
TEXT_WORDS = re.compile(r"(?=.*\s)(?=.*[A-Za-z]{3,})", re.S)
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
HEREDOC_WORD = 2
LOOKBACK = 64
PAIR = 2  # a two-character token: an escape, `$(`, `${` or `$'`
PROGRAM_COMMENT = re.compile(r"(?:^|(?<=[ \t\n]))(#[^\n]*)")
PROGRAM_COMMENT_BODY = 1
STATEMENT_BREAK = "\0"
SEPARATORS = set(";&|")
REDIRECT_STARTERS = set("<>")
REDIRECT_OUT = ">"


class Ctx:
    """One level of nesting: code (from the file or a $( ), a ${ }, or a double-quoted string."""

    def __init__(self, kind, constant=False):
        self.kind = kind
        self.constant = constant
        self.literal = []
        self.depth = 0


CODE, PARAM, DQ = "code", "param", "dq"


def blank_text(source):
    """Returns source with comments, heredoc bodies, constant values and double-quoted text blanked.

    Line breaks stay where they are, so line numbers still match. Single-quoted strings are code and stay.
    A `;`, `&` or `|` that ends a statement outside quotes and brackets becomes STATEMENT_BREAK.
    """
    out = list(source)
    stack = [Ctx(CODE)]
    i, n = 0, len(source)
    heredocs = []

    def blank(a, b):
        for k in range(a, b):
            if out[k] != NEWLINE:
                out[k] = BLANK

    while i < n:
        c = source[i]
        top = stack[-1]
        if c == NEWLINE and heredocs and top.kind == CODE:
            start = i + 1
            for word in heredocs:
                j = start
                while j < n:
                    end = source.find(NEWLINE, j)
                    end = n if end < 0 else end
                    if source[j:end].strip() == word:
                        blank(start, j)
                        start = end + 1
                        break
                    j = end + 1
                else:
                    blank(start, n)
                    start = n
            heredocs = []
            i = start
            continue
        if top.kind == DQ:
            if c == BACKSLASH:
                top.literal += [i, i + 1]
                i += PAIR
                continue
            if c == DOUBLE:
                stack.pop()
                text = "".join(source[k] for k in top.literal if k < n)
                if top.constant or TEXT_WORDS.search(text):
                    for k in top.literal:
                        if k < n and out[k] != NEWLINE:
                            out[k] = BLANK
                i += 1
                continue
            if c == DOLLAR and source.startswith(OPEN_PAREN, i + 1):
                stack.append(Ctx(CODE))
                i += PAIR
                continue
            if c == DOLLAR and source.startswith(OPEN_BRACE, i + 1):
                stack.append(Ctx(PARAM))
                i += PAIR
                continue
            top.literal.append(i)
            i += 1
            continue
        if c == BACKSLASH:
            i += PAIR
            continue
        if c == SINGLE:
            end = source.find(SINGLE, i + 1)
            end = n if end < 0 else end
            before = source[max(0, i - LOOKBACK):i]
            if top.kind == CODE and CONSTANT_BEFORE.search(before):
                blank(i, end + 1)
            else:
                for m in PROGRAM_COMMENT.finditer(source, i + 1, end):
                    blank(m.start(PROGRAM_COMMENT_BODY), m.end())
            i = end + 1
            continue
        if c == DOUBLE:
            before = source[max(0, i - LOOKBACK):i]
            stack.append(Ctx(DQ, constant=bool(CONSTANT_BEFORE.search(before))))
            i += 1
            continue
        if c == DOLLAR and source.startswith(OPEN_PAREN, i + 1):
            stack.append(Ctx(CODE))
            i += PAIR
            continue
        if c == DOLLAR and source.startswith(OPEN_BRACE, i + 1):
            stack.append(Ctx(PARAM))
            i += PAIR
            continue
        if c == DOLLAR and source.startswith(SINGLE, i + 1):
            j = i + PAIR
            while j < n and source[j] != SINGLE:
                j += PAIR if source[j] == BACKSLASH else 1
            i = j + 1
            continue
        if c == DOLLAR:
            i += PAIR
            continue
        if top.kind == PARAM:
            if c == OPEN_BRACE:
                top.depth += 1
            elif c == CLOSE_BRACE:
                if top.depth == 0:
                    stack.pop()
                else:
                    top.depth -= 1
            i += 1
            continue
        if c in SEPARATORS and len(stack) == 1 and top.depth == 0:
            redirect = (i > 0 and source[i - 1] in REDIRECT_STARTERS) or source.startswith(REDIRECT_OUT, i + 1)
            if not redirect:
                out[i] = STATEMENT_BREAK
            i += 1
            continue
        if c == OPEN_PAREN:
            top.depth += 1
            i += 1
            continue
        if c == CLOSE_PAREN:
            if top.depth == 0 and len(stack) > 1:
                stack.pop()
            else:
                top.depth = max(0, top.depth - 1)
            i += 1
            continue
        if c == HASH and (i == 0 or source[i - 1] in COMMENT_STARTERS):
            end = source.find(NEWLINE, i)
            end = n if end < 0 else end
            blank(i, end)
            i = end
            continue
        if source.startswith(HEREDOC_OP, i) and not source.startswith(HERESTRING_OP, i):
            m = HEREDOC.match(source, i)
            if m:
                heredocs.append(m.group(HEREDOC_WORD))
                i = m.end()
                continue
        i += 1
    return "".join(out)

def sh_findings(path, _text_mode, _key_functions):
    source = open(path, encoding=ENCODING).read()
    if source.startswith(SHEBANG):
        cut = source.find(NEWLINE)
        source = BLANK * cut + source[cut:]
    original = source.split(NEWLINE)
    for lineno, line in enumerate(blank_text(source).split(NEWLINE), 1):
        named = SH_NAMED_BY_VALUE.match(original[lineno - 1])
        if named and named.group(NAME_GROUP).endswith(NAME_VALUE_JOIN + named.group(VALUE_GROUP).lstrip(MINUS)):
            yield lineno, NAMED_BY_VALUE + named.group(NAME_GROUP)
        for statement in line.split(STATEMENT_BREAK):
            if SH_CONSTANT_STATEMENT.match(statement) or SH_ONLY_ASSIGN.match(statement):
                continue
            code = SH_POSITIONAL.sub("", statement)
            code = SH_FD.sub("", code)
            for m in SH_NUMBER.finditer(code):
                if float(m.group(0)) not in ALLOWED_NUMBERS:
                    yield lineno, m.group(0)


def message_of(value):
    if value.startswith(NAMED_BY_VALUE):
        return MESSAGE_NAMED.format(value[len(NAMED_BY_VALUE):])
    return MESSAGE_VALUE.format(value)


def main(argv):
    if len(argv) < ARGS_START or argv[MODE_ARG] not in (MODE_PY, MODE_SH):
        print(__doc__, file=sys.stderr)
        return EXIT_CANNOT
    finder = py_findings if argv[MODE_ARG] == MODE_PY else sh_findings
    paths = argv[ARGS_START:]
    flags = []
    while paths and paths[0].startswith(END_OF_FLAGS):
        flag = paths.pop(0)
        if flag == END_OF_FLAGS:
            break
        flags.append(flag)
    keys = [flag[len(FLAG_KEY):] for flag in flags if flag.startswith(FLAG_KEY)]
    found = []
    for path in paths:
        try:
            for lineno, value in sorted(finder(path, FLAG_NO_TEXT not in flags, keys)):
                found.append({"file": path, "line": lineno, "key": value, "message": message_of(value)})
        except (OSError, SyntaxError, ValueError) as error:
            print(CANNOT_FORMAT.format(path, error), file=sys.stderr)
            return EXIT_CANNOT
    if FLAG_JSON in flags:
        print(json.dumps(found))
    else:
        for one in found:
            print(LINE_FORMAT.format(**one))
    return EXIT_FINDINGS if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
