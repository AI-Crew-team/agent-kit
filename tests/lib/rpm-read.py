"""Reads an rpm without rpm, for tests/linux-package.test.sh. Run with python3 -I.

header FILE           JSON: name, version, release, arch, buildhost, requires, recommends, signed, files, postinstall,
                      postremove
extract FILE DIR      unpacks the payload (gzip or xz) into DIR
signature FILE DIR    writes the header signature to DIR/sig and the signed bytes to DIR/data
"""
import gzip
import json
import lzma
import os
import struct
import sys

LEAD_SIZE = 96
HEADER_MAGIC = b"\x8e\xad\xe8\x01"
PREAMBLE = struct.Struct(">4s4xII")
ENTRY = struct.Struct(">IIiI")
SIGNATURE_ALIGN = 8

# Data types of a header entry.
INT16, INT32, STRING, BINARY, STRING_ARRAY, I18N_STRING = 3, 4, 6, 7, 8, 9
INT_FORMATS = {INT16: "H", INT32: "I"}

TAG_NAME, TAG_VERSION, TAG_RELEASE, TAG_BUILDHOST, TAG_ARCH = 1000, 1001, 1002, 1007, 1022
TAG_POSTUN = 1026
TAG_POSTIN, TAG_FILEMODES, TAG_FILEMTIMES, TAG_FILEFLAGS = 1024, 1030, 1034, 1037
TAG_FILEUSER, TAG_FILEGROUP = 1039, 1040
TAG_DIRINDEXES, TAG_BASENAMES, TAG_DIRNAMES = 1116, 1117, 1118
REQUIRE_TAGS = (1049, 1048, 1050)
RECOMMEND_TAGS = (5046, 5048, 5047)
SIG_RSA_HEADER = 268

SENSE_LESS, SENSE_GREATER, SENSE_EQUAL = 2, 4, 8

# The keys of the JSON that `header` prints, and of each entry of its files.
HEADER_KEYS = ("name", "version", "release", "arch", "buildhost", "requires", "recommends", "signed", "files",
               "postinstall", "postremove")
FILE_KEYS = ("path", "dir", "mode", "flags", "owner", "mtime")
COMMANDS = ("header", "extract", "signature")
SIGNATURE_FILES = ("sig", "data")
OPERATORS = ((SENSE_LESS, "<"), (SENSE_GREATER, ">"), (SENSE_EQUAL, "="))
STORE_FORMAT = ">{}{}"
MODE_FORMAT = "{:04o}"
OWNER_JOIN = ":"
END_OF_STRING = b"\0"
TEXT_ENCODING, DECODE_ERRORS = "utf-8", "replace"
READ_BYTES, WRITE_BYTES = "rb", "wb"
ROOT_PREFIXES = ("./", "/")
PARENT = ".."
EXTRA_ARGUMENT = 2
PAYLOAD_PART = 3
ROOT_CHARACTERS = "./"

CPIO_MAGIC = b"070701"
CPIO_HEADER_SIZE, CPIO_FIELD_WIDTH, CPIO_ALIGN = 110, 8, 4
CPIO_MODE, CPIO_SIZE, CPIO_NAME_SIZE = 1, 6, 11
CPIO_END = "TRAILER!!!"
HEX = 16
TYPE_MASK, TYPE_DIR, TYPE_FILE, TYPE_LINK, PERMISSIONS = 0o170000, 0o040000, 0o100000, 0o120000, 0o7777

GZIP_MAGIC = b"\x1f\x8b"
XZ_MAGIC = b"\xfd7zXZ\x00"


def aligned(offset, boundary):
    return (offset + boundary - 1) // boundary * boundary


def read_header(data, offset):
    """Returns ({tag: value}, the header's own bytes, the offset behind it)."""
    magic, count, size = PREAMBLE.unpack_from(data, offset)
    if magic != HEADER_MAGIC:
        raise SystemExit("not an rpm header at offset %d" % offset)
    index = offset + PREAMBLE.size
    store = index + count * ENTRY.size
    end = store + size
    tags = {}
    for number in range(count):
        tag, kind, where, items = ENTRY.unpack_from(data, index + number * ENTRY.size)
        start = store + where
        if kind in INT_FORMATS:
            tags[tag] = list(struct.unpack_from(STORE_FORMAT.format(items, INT_FORMATS[kind]), data, start))
        elif kind == BINARY:
            tags[tag] = data[start:start + items]
        elif kind in (STRING, STRING_ARRAY, I18N_STRING):
            values = data[start:end].split(END_OF_STRING)[:1 if kind == STRING else items]
            texts = [value.decode(TEXT_ENCODING, DECODE_ERRORS) for value in values]
            tags[tag] = texts[0] if kind == STRING else texts
    return tags, data[offset:end], end


def read_package(path):
    with open(path, READ_BYTES) as handle:
        data = handle.read()
    signature, _, end = read_header(data, LEAD_SIZE)
    main, raw, payload = read_header(data, aligned(end, SIGNATURE_ALIGN))
    return signature, main, raw, data[payload:]


def relations(tags, wanted):
    names, flags, versions = (tags.get(tag, []) for tag in wanted)
    found = []
    for name, flag, version in zip(names, flags, versions):
        operator = "".join(sign for bit, sign in OPERATORS if flag & bit)
        found.append("%s %s %s" % (name, operator, version) if version else name)
    return found


def files(tags):
    folders = tags.get(TAG_DIRNAMES, [])
    columns = zip(tags.get(TAG_BASENAMES, []), tags.get(TAG_DIRINDEXES, []), tags.get(TAG_FILEMODES, []),
                  tags.get(TAG_FILEFLAGS, []), tags.get(TAG_FILEUSER, []), tags.get(TAG_FILEGROUP, []),
                  tags.get(TAG_FILEMTIMES, []))
    return [dict(zip(FILE_KEYS, (folders[folder] + base, mode & TYPE_MASK == TYPE_DIR,
                                 MODE_FORMAT.format(mode & PERMISSIONS), flags, user + OWNER_JOIN + group, mtime)))
            for base, folder, mode, flags, user, group, mtime in columns]


def describe(path):
    signature, main, _, _ = read_package(path)
    values = (main.get(TAG_NAME), main.get(TAG_VERSION), main.get(TAG_RELEASE), main.get(TAG_ARCH),
              main.get(TAG_BUILDHOST, ""), relations(main, REQUIRE_TAGS), relations(main, RECOMMEND_TAGS),
              SIG_RSA_HEADER in signature, files(main), main.get(TAG_POSTIN, ""), main.get(TAG_POSTUN, ""))
    return dict(zip(HEADER_KEYS, values))


def decompress(payload):
    if payload.startswith(GZIP_MAGIC):
        return gzip.decompress(payload)
    if payload.startswith(XZ_MAGIC):
        return lzma.decompress(payload)
    raise SystemExit("this reader knows gzip and xz payloads only")


def extract(path, folder):
    archive = decompress(read_package(path)[PAYLOAD_PART])
    offset = 0
    while True:
        header = archive[offset:offset + CPIO_HEADER_SIZE]
        if not header.startswith(CPIO_MAGIC):
            raise SystemExit("not a cpio entry at offset %d" % offset)
        fields = [int(header[at:at + CPIO_FIELD_WIDTH], HEX)
                  for at in range(len(CPIO_MAGIC), CPIO_HEADER_SIZE, CPIO_FIELD_WIDTH)]
        start = offset + CPIO_HEADER_SIZE
        name = archive[start:start + fields[CPIO_NAME_SIZE] - 1].decode()
        start = aligned(start + fields[CPIO_NAME_SIZE], CPIO_ALIGN)
        if name == CPIO_END:
            return
        body = archive[start:start + fields[CPIO_SIZE]]
        offset = aligned(start + fields[CPIO_SIZE], CPIO_ALIGN)
        relative = os.path.normpath(name.lstrip(ROOT_CHARACTERS) if name.startswith(ROOT_PREFIXES) else name)
        if relative.startswith(PARENT):
            raise SystemExit("a path leaves the folder: " + name)
        target = os.path.join(folder, relative)
        kind = fields[CPIO_MODE] & TYPE_MASK
        if kind == TYPE_DIR:
            os.makedirs(target, exist_ok=True)
            continue
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if kind == TYPE_LINK:
            os.symlink(body.decode(), target)
        elif kind == TYPE_FILE:
            with open(target, WRITE_BYTES) as handle:
                handle.write(body)
            os.chmod(target, fields[CPIO_MODE] & PERMISSIONS)


def write_signature(path, folder):
    signature, _, raw, _ = read_package(path)
    for name, content in zip(SIGNATURE_FILES, (signature[SIG_RSA_HEADER], raw)):
        with open(os.path.join(folder, name), WRITE_BYTES) as handle:
            handle.write(content)


def main(arguments):
    command, path = arguments[0], arguments[1]
    header, unpack, signature = COMMANDS
    if command == header:
        json.dump(describe(path), sys.stdout)
    elif command == unpack:
        extract(path, arguments[EXTRA_ARGUMENT])
    elif command == signature:
        write_signature(path, arguments[EXTRA_ARGUMENT])
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
