#!/usr/bin/env python3
"""Check the form of a brain: links, index, sources, dates and sizes. It cannot judge whether a note is true.

Exit codes: 0 no problems (warnings may be printed), 1 problems left or no index.md, 2 no folder given or bad options.
"""
import argparse
import os
import re
import sys
from pathlib import Path
from urllib.parse import quote, unquote

OPT_FIX, OPT_ROOT, SWITCH = "--fix", "--root", "store_true"
ENV_BRAIN = "BRAIN_DIR"
INDEX, TASTE, AGENTS, README = "index.md", "taste.md", "AGENTS.md", "README.md"
GUIDELINES, DECISIONS, NOTES, INBOX = "guidelines", "decisions", "notes", "inbox"
FOLDERS = ("intents", GUIDELINES, DECISIONS, "projects", NOTES)
NEED_SOURCE = frozenset((GUIDELINES, NOTES))
INBOX_FURNITURE = frozenset((README, ".gitkeep", ".DS_Store"))
MARKDOWN = "*.md"
HIDDEN = "."
COLON, ANCHOR, HYPHEN, SPACE, PERCENT = ":", "#", "-", " ", "%"
INDEX_LIMIT, TASTE_LIMIT = 40, 150
EXIT_USAGE = 2
ENCODING = "utf-8"
KEEP_BAD_BYTES, SHOW_BAD_BYTES = "surrogateescape", "replace"
KEEP_LINE_ENDS = ""
WRITE = "w"
CR, LF, CRLF = "\r", "\n", "\r\n"
FRONT_FENCE = "---"
CODE_FENCES = ("```", "~~~")
KEY_SOURCE, KEY_DATE, KEY_STATUS, KEY_DECLINED = "source", "date", "status", "declined"
OWN_SOURCE, SUPERSEDED = "own", "superseded"
QUOTES = "\"'"
PLACEHOLDER = "TODO"
SQUARE_BRACKET, ESCAPED = re.compile(r"[\[\]]"), r"\\\g<0>"
NEEDS_BRACKETS = re.compile(r"[\s()]")
# The part of a link after its text: (path), (path "title") or (<path with spaces>).
LINK = re.compile(r"\]\(\s*(?:<([^<>]*)>|((?:[^\s()]|\([^\s()]*\))*))(?:\s+[\"'(][^)]*)?\s*\)")
INLINE_CODE = re.compile(r"(`+).*?\1")
# A scheme, an absolute path or a home path: not a link between files of the brain.
NOT_RELATIVE = re.compile(r"[a-z][a-z0-9+.-]*:|[/~]", re.IGNORECASE)
LIST_LINE = re.compile(r"[-*+] ")
CONTINUATION = re.compile(r"\s+\S")
HEADING = re.compile(r"#{1,6}\s")
TITLE = re.compile(r"#\s+(.+)")
CITED = re.compile(r"sources/|https?://", re.IGNORECASE)
REASON = re.compile(r"\bbecause\b", re.IGNORECASE)
TASTE_ENTRY = "- "
TASTE_DATE = re.compile(r"\(\d{4}-\d{2}-\d{2}\)")
TASTE_PARTS = (("reason", REASON), ("date", TASTE_DATE))
FIXED, PROBLEMS, WARNINGS = "Fixed:", "Problems:", "Warnings:"


class Page:
    """A Markdown text: its lines, its front matter, and its lines with code blanked out."""

    def __init__(self, text):
        self.text = text
        self.line_end = CRLF if CRLF in self.text else LF
        self.lines = [line.rstrip(CR) for line in self.text.split(LF)]
        if self.lines[-1] == "":
            self.lines.pop()
        self.front, body_start = self._front_matter()
        self.prose = self._without_code(body_start)

    def _front_matter(self):
        if not self.lines or self.lines[0].rstrip() != FRONT_FENCE:
            return {}, 0
        values = {}
        for number, line in enumerate(self.lines[1:], 1):
            if line.rstrip() == FRONT_FENCE:
                return values, number + 1
            key, colon, value = line.partition(COLON)
            if colon:
                values[key.strip()] = value.strip().strip(QUOTES)
        return {}, 0  # never closed: ordinary text

    def _without_code(self, body_start):
        prose, fence, self.open_fence = [""] * body_start, "", 0
        for number, line in enumerate(self.lines[body_start:], body_start + 1):
            start = line.lstrip()
            if fence:
                if start.startswith(fence):
                    fence, self.open_fence = "", 0
                prose.append("")
            elif start.startswith(CODE_FENCES):
                fence = next(mark for mark in CODE_FENCES if start.startswith(mark))
                self.open_fence = number
                prose.append("")
            else:
                prose.append(INLINE_CODE.sub("", line))
        return prose

    def join(self, lines):
        return "".join(line + self.line_end for line in lines)

    def title(self, fallback):
        for line in self.prose:
            found = TITLE.match(line)
            if found:
                return found.group(1).strip()
        return fallback


def read_page(path):
    with open(path, encoding=ENCODING, errors=KEEP_BAD_BYTES, newline=KEEP_LINE_ENDS) as handle:
        return Page(handle.read())


def local_links(line):
    """Relative link targets in a line, without their anchors."""
    targets = []
    for bracketed, bare in LINK.findall(line):
        target = (bracketed or bare).partition(ANCHOR)[0]
        if target and not NOT_RELATIVE.match(target):
            targets.append(target)
    return targets


def find_target(target, bases):
    """The existing path a link means, or None."""
    for name in (target, unquote(target)):
        for base in bases:
            path = Path(os.path.normpath(base / name))
            if path.exists():
                return path
    return None


def content_files(root):
    """Pairs of folder name and file, in the index's order."""
    return [
        (folder, path)
        for folder in FOLDERS
        for path in sorted((root / folder).glob(MARKDOWN))
        if path.is_file() and path.name != README and not path.name.startswith(HIDDEN)
    ]


def linked_paths(index, root):
    found = (find_target(target, (root,)) for line in index.prose for target in local_links(line))
    return {path for path in found if path}


def index_line(root, path):
    target = path.relative_to(root).as_posix()
    if ANCHOR in target:
        target = target.replace(PERCENT, quote(PERCENT)).replace(ANCHOR, quote(ANCHOR))
    if NEEDS_BRACKETS.search(target):
        target = f"<{target}>"
    title = read_page(path).title(path.stem.replace(HYPHEN, SPACE))
    title = SQUARE_BRACKET.sub(ESCAPED, title)
    return f"- [{title}]({target}): {PLACEHOLDER} say what it is in one line"


def with_line(page, folder, new_line):
    """The page's text with new_line after the first list under the folder's heading, which is added if missing."""
    lines, prose = page.lines, page.prose
    heading = f"## {folder.capitalize()}"
    at = next((i for i, line in enumerate(prose) if line.strip().lower() == heading.lower()), None)
    if at is None:
        gap = [""] if lines and lines[-1].strip() else []
        return page.join([*lines, *gap, heading, "", new_line])
    end = next((i for i in range(at + 1, len(lines)) if HEADING.match(prose[i])), len(lines))
    first = next((i for i in range(at + 1, end) if LIST_LINE.match(prose[i])), None)
    if first is not None:
        after = first + 1
        while after < end and (LIST_LINE.match(lines[after]) or CONTINUATION.match(lines[after])):
            after += 1
        return page.join([*lines[:after], new_line, *lines[after:]])
    last_text = max(i for i in range(at, end) if lines[i].strip())
    gap = [""] if end < len(lines) else []
    return page.join([*lines[:last_text + 1], "", new_line, *gap, *lines[end:]])


def repair_index(root):
    """Drop list lines whose links are all dead and add a line for each file without one. Returns what changed."""
    path, done, kept = root / INDEX, [], []
    page = read_page(path)
    if page.open_fence:  # everything below it reads as code, so no line can be judged
        return done
    for line, prose in zip(page.lines, page.prose):
        targets = local_links(prose)
        if targets and LIST_LINE.match(prose) and not any(find_target(target, (root,)) for target in targets):
            done.append(f"index: removed a dead line: {line}")
        else:
            kept.append(line)
    linked = linked_paths(page, root)
    page = Page(page.join(kept))
    for folder, file in content_files(root):
        if file not in linked:
            page = Page(with_line(page, folder, index_line(root, file)))
            done.append(f"index: added {file.relative_to(root).as_posix()}")
    if done:
        with open(path, WRITE, encoding=ENCODING, errors=KEEP_BAD_BYTES, newline=KEEP_LINE_ENDS) as handle:
            handle.write(page.text)
    return done


def index_problems(root, index):
    if index.open_fence:
        return [f"index: the code block opened on line {index.open_fence} is never closed, so the lines below it were not checked"]
    problems = [
        f"index: dead link: {target} (line {number})"
        for number, line in enumerate(index.prose, 1)
        for target in local_links(line)
        if not find_target(target, (root,))
    ]
    linked = linked_paths(index, root)
    missing = [file for _, file in content_files(root) if file not in linked]
    return problems + [f"index: no line for {file.relative_to(root).as_posix()}" for file in missing]


def link_problems(root, path):
    name = path.relative_to(root).as_posix()
    return [
        f"dead link: {name}:{number} -> {target}"
        for number, line in enumerate(read_page(path).prose, 1)
        for target in local_links(line)
        if not find_target(target, (path.parent, root))
    ]


def record_problems(root, folder, path):
    """What a note, guideline or decision must say about itself."""
    page, name = read_page(path), path.relative_to(root).as_posix()
    problems = []
    if folder in NEED_SOURCE and page.front.get(KEY_SOURCE) != OWN_SOURCE and not CITED.search(page.text):
        problems.append(f"no source cited: {name}")
    if folder == DECISIONS:
        if not page.front.get(KEY_DATE):
            problems.append(f"no date: {name}")
        if page.front.get(KEY_STATUS, "").lower() == SUPERSEDED:
            problems.append(f"superseded decision kept: {name}")
    return problems


def find_problems(root, index):
    files = content_files(root)
    linking = [file for _, file in files]
    linking += [root / name for name in (TASTE, AGENTS)]
    linking += sorted(path for path in root.glob(f"*/{README}") if not path.parent.name.startswith(HIDDEN))
    problems = index_problems(root, index)
    for path in linking:
        if path.is_file():
            problems += link_problems(root, path)
    for folder, path in files:
        problems += record_problems(root, folder, path)
    return problems


def index_warnings(index):
    warnings = []
    if len(index.lines) > INDEX_LIMIT:
        warnings.append(f"{INDEX} has {len(index.lines)} lines, over {INDEX_LIMIT} lines")
    for number, line in enumerate(index.prose, 1):
        links = list(LINK.finditer(line))
        if links and PLACEHOLDER in line[links[-1].end():]:
            warnings.append(f"index: placeholder summary on line {number}: {line.strip()}")
    return warnings


def inbox_warnings(root):
    inbox = root / INBOX
    if not inbox.is_dir():
        return []
    items = [path for path in inbox.iterdir() if path.name not in INBOX_FURNITURE]
    declined = [p for p in items if p.is_file() and p.match(MARKDOWN) and KEY_DECLINED in read_page(p).front]
    return [f"inbox: {len(items)} files, {len(declined)} of them declined"] if items else []


def taste_warnings(root):
    path = root / TASTE
    if not path.is_file():
        return []
    page, warnings = read_page(path), []
    if len(page.lines) > TASTE_LIMIT:
        warnings.append(f"{TASTE} has {len(page.lines)} lines, over {TASTE_LIMIT} lines")
    for number, line in enumerate(page.prose, 1):
        if line.startswith(TASTE_ENTRY):
            lacks = [name for name, wanted in TASTE_PARTS if not wanted.search(line)]
            if lacks:
                warnings.append(f"{TASTE}:{number}: entry without a {' or '.join(lacks)}")
    return warnings


def parse_args():
    parser = argparse.ArgumentParser(description="Check the form of a brain.", allow_abbrev=False)
    parser.add_argument(OPT_FIX, action=SWITCH, help="repair the index: drop dead lines, add missing ones")
    parser.add_argument(OPT_ROOT, default=os.environ.get(ENV_BRAIN, ""), help="the brain folder (default: $BRAIN_DIR)")
    return parser.parse_args()


def main():
    args = parse_args()
    sys.stdout.reconfigure(errors=SHOW_BAD_BYTES)
    if not args.root:
        print(f"no brain is attached: set ${ENV_BRAIN} or pass --root", file=sys.stderr)
        return EXIT_USAGE
    root = Path(os.path.abspath(Path(args.root).expanduser()))
    if not (root / INDEX).is_file():
        print(f"no {INDEX} in {root}: not a brain", file=sys.stderr)
        return 1
    fixed = repair_index(root) if args.fix else []
    index = read_page(root / INDEX)
    problems = find_problems(root, index)
    warnings = index_warnings(index) + inbox_warnings(root) + taste_warnings(root)
    for heading, findings in ((FIXED, fixed), (PROBLEMS, problems), (WARNINGS, warnings)):
        if findings:
            print(heading)
            for finding in findings:
                print(f"  - {finding}")
    if not (fixed or problems or warnings):
        print("brain lint: clean")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
