#!/usr/bin/env python3
"""Save one item in the inbox of the brain that $BRAIN_DIR names.

Prints the new file's path, relative to the brain, as the last line.
Exit codes: 0 saved, 1 nothing saved (the reason is on stderr), 2 bad options.
"""
import argparse
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

OPT_TITLE, OPT_FETCH, OPT_BY, OPT_SESSION, OPT_ROOT = "--title", "--fetch", "--by", "--session", "--root"
OPT_SOURCE, OPT_SOURCE_FILE = "--source", "--source-file"
OPT_NOTE, OPT_NOTE_FILE = "--note", "--note-file"
OPT_BODY_FILE = "--body-file"
ENV_BRAIN = "BRAIN_DIR"
ENV_SESSION = "CLAUDE_CODE_SESSION_ID"
INBOX = "inbox"
INDEX = "index.md"
SUFFIX = ".md"
ENCODING = "utf-8"
ON_BAD_TEXT = "replace"
KEEP_LINE_ENDS = ""
CREATE_ONLY = "x"
FETCH_OK, FETCH_BLOCKED, FETCH_TEXT_ONLY = "ok", "blocked", "text-only"
FETCH_STATES = (FETCH_OK, FETCH_BLOCKED, FETCH_TEXT_ONLY)
DEFAULT_BY = "agent"
SPACE, HYPHEN, LINE_END = " ", "-", "\n"
SLUG_LIMIT = 60
SLUG_FALLBACK = "item"
FIRST_COPY = 2
DAY_FORMAT = "%Y-%m-%d"
STAMP_FORMAT = "%Y-%m-%dT%H:%M:%SZ"
FENCE = "---"
DOUBLE_QUOTE, SINGLE_QUOTE = '"', "'"
NOT_SLUG = re.compile(r"[^a-z0-9]+")
CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f]")
# A value YAML reads back as the same text without quotes: no special first character, no ": ", " #" or final colon.
PLAIN_VALUE = re.compile(r"[A-Za-z0-9/~.](?!.*(?::\s|\s#|:$)).*")


class NotSaved(Exception):
    """A reason to stop, worded for the user."""


def parse_args():
    parser = argparse.ArgumentParser(description="Save one item in the brain's inbox.", allow_abbrev=False)
    parser.add_argument(OPT_TITLE, required=True, help="short title; the file name is made from it")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument(OPT_SOURCE, help="where the item comes from, such as: pasted, conversation")
    source.add_argument(OPT_SOURCE_FILE, help="file whose first line is the source; use it for an address")
    parser.add_argument(OPT_BODY_FILE, help="file with the item's text (default: stdin, unless it is a terminal)")
    note = parser.add_mutually_exclusive_group()
    note.add_argument(OPT_NOTE, default="", help="why the user wants it")
    note.add_argument(OPT_NOTE_FILE, help="file with the reason")
    parser.add_argument(OPT_FETCH, choices=FETCH_STATES, default=FETCH_TEXT_ONLY, help="whether the page was read")
    parser.add_argument(OPT_BY, default=DEFAULT_BY, help="who saves it")
    parser.add_argument(OPT_SESSION, default=os.environ.get(ENV_SESSION, ""), help="session id")
    parser.add_argument(OPT_ROOT, help="another brain folder; $BRAIN_DIR must be set too")
    return parser.parse_args()


def open_inbox(root_option):
    """Return the brain's root and its inbox. Never guesses a folder."""
    configured = os.environ.get(ENV_BRAIN, "")
    if not configured:
        raise NotSaved(f"no brain is attached: ${ENV_BRAIN} is not set")
    root = Path(root_option or configured).expanduser()
    if not root.is_dir():
        raise NotSaved(f"the brain folder does not exist: {root}")
    inbox = root / INBOX
    if not inbox.is_dir():
        if not (root / INDEX).is_file():
            raise NotSaved(f"{root} has no {INBOX}/ and no {INDEX}, so it does not look like a brain")
        inbox.mkdir()
    return root, inbox


def find_draft(name, root):
    """A relative path is tried from the current folder, then from the brain."""
    given = Path(name).expanduser()
    for path in (given, root / given):
        if path.is_file():
            return path
    raise NotSaved(f"file not found: {name}")


def read_text(path):
    with open(path, encoding=ENCODING, errors=ON_BAD_TEXT, newline=KEEP_LINE_ENDS) as handle:
        return handle.read()


def one_line(text):
    return SPACE.join(CONTROL.sub(SPACE, text).split())


def quoted(text):
    """A JSON string is also a valid double-quoted YAML string."""
    return json.dumps(text, ensure_ascii=False)


def value(text):
    line = one_line(text)
    return line if PLAIN_VALUE.fullmatch(line) else quoted(line)


def render(args, source, body, note, now):
    head = [
        FENCE,
        f"source: {value(source)}",
        f"captured_at: {now.strftime(STAMP_FORMAT)}",
        f"captured_by: {value(args.by)}",
        f"note: {quoted(one_line(note).replace(DOUBLE_QUOTE, SINGLE_QUOTE))}",
        f"fetch: {args.fetch}",
    ]
    if args.session:
        head.append(f"session: {value(args.session)}")
    head.append(FENCE)
    return LINE_END.join(head) + f"\n\n{body.strip() or source}\n"


def make_slug(title):
    return NOT_SLUG.sub(HYPHEN, title.lower()).strip(HYPHEN)[:SLUG_LIMIT].rstrip(HYPHEN) or SLUG_FALLBACK


def write_new(inbox, stem, text):
    """Create the file in one step, so two sessions with the same title both keep their item."""
    path, copy = inbox / f"{stem}{SUFFIX}", FIRST_COPY
    while True:
        try:
            with open(path, CREATE_ONLY, encoding=ENCODING, errors=ON_BAD_TEXT, newline=KEEP_LINE_ENDS) as handle:
                handle.write(text)
            return path
        except FileExistsError:
            path, copy = inbox / f"{stem}-{copy}{SUFFIX}", copy + 1


def remove_drafts(drafts, inbox):
    for path in drafts:
        if path.parent.resolve() != inbox.resolve():
            continue
        try:
            path.unlink()
        except FileNotFoundError:
            pass  # one file given for two options
        except OSError as error:
            print(f"warning: the draft {path} was not deleted: {error}", file=sys.stderr)


def save(args):
    root, inbox = open_inbox(args.root)
    drafts = []

    def draft(name):
        path = find_draft(name, root)
        drafts.append(path)
        return read_text(path)

    source, note = args.source, args.note
    if args.source_file:
        lines = draft(args.source_file).strip().splitlines()
        source = lines[0].strip() if lines else ""
    if not (source or "").strip():
        raise NotSaved("the source is empty")
    if args.note_file:
        note = draft(args.note_file)
    if args.body_file:
        body = draft(args.body_file)
    else:
        body = "" if sys.stdin is None or sys.stdin.isatty() else sys.stdin.read()

    now = datetime.now(timezone.utc)
    stem = f"{now.strftime(DAY_FORMAT)}-{make_slug(args.title)}"
    path = write_new(inbox, stem, render(args, source, body, note, now))
    remove_drafts(drafts, inbox)
    return path.relative_to(root)


def main():
    args = parse_args()
    try:
        print(save(args))
    except (NotSaved, OSError) as error:
        print(f"nothing saved: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
