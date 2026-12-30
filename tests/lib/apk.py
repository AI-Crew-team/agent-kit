"""Reads and writes Alpine packages and their index without apk, for the Linux package suites. Run with python3 -I.

info FILE                 JSON: signatures, pkginfo, checksum, datahash, size, members, files, scripts
extract FILE DIR          unpacks the data segment into DIR
signature FILE DIR        writes the signature to DIR/sig and the signed bytes to DIR/data; prints its digest's name
index FILE                JSON: the records of an APKINDEX.tar.gz, the signature's name and the members of the stream
make FILE VERSION ARCH MARK_FILE [KEY]    a small package as nFPM lays it out, signed when KEY is given
"""
import base64
import gzip
import hashlib
import io
import json
import os
import subprocess
import sys
import tarfile
import zlib

GZIP_WINDOW = 31
# The name of a signature member starts with this, then the digest's name, then the public key's file name.
SIGN_PREFIX = ".SIGN."
DIGESTS = {"RSA": "sha1", "RSA256": "sha256"}
PKGINFO, INDEX_NAME = ".PKGINFO", "APKINDEX"
SCRIPT_PREFIXES = (".pre-", ".post-", ".trigger")
CHECKSUM_PREFIX = "Q1"
SIGNING_ALGORITHM, SIGNING_DIGEST = "RSA", "sha1"
KEY_NAME = "agent-kit.rsa.pub"
MARK_PATH = "usr/share/doc/agent-kit/mark"
FOLDER_MODE, FILE_MODE = 0o755, 0o644
READ_BYTES, WRITE_BYTES = "rb", "wb"
WRITE_TAR = "w"
MODE_FORMAT = "{:04o}"
PATH_SEPARATOR, FIELD_SEPARATOR, RECORD_SEPARATOR, PKGINFO_SEPARATOR = "/", ":", "\n\n", " = "
NAME_PARTS = "."
INFO_KEYS = ("signatures", "segments", "pkginfo", "checksum", "datahash", "size", "members", "files", "scripts")
FILE_KEYS = ("path", "dir", "mode", "uid", "gid", "mtime")
INDEX_KEYS = ("segments", "signatures", "records", "members")
SIGNATURE_FILES = ("sig", "data")
INDEX_SIGNED_PARTS = 2
RELEASE_SUFFIX = "-r1"
FIXED_FIELDS = (("pkgdesc", "test"), ("url", "https://example.invalid"), ("depend", "bash"), ("license", "MIT"))
MADE_FIELDS = ("pkgname", "pkgver", "arch", "size", "datahash")
PACKAGE_NAME = "agent-kit"
SIGN_COMMAND = ("openssl", "dgst", "-" + SIGNING_DIGEST, "-sign")
COMMANDS = ("info", "index", "extract", "signature", "make")


def segments(data):
    """The gzip members of a file, each as (bytes in the file, what they unpack to)."""
    found = []
    while data:
        unpacker = zlib.decompressobj(GZIP_WINDOW)
        content = unpacker.decompress(data)
        rest = unpacker.unused_data
        found.append((data[:len(data) - len(rest)], content))
        data = rest
    return found


def archive(content):
    return tarfile.open(fileobj=io.BytesIO(content), ignore_zeros=True)


def read(path):
    with open(path, READ_BYTES) as handle:
        return handle.read()


def write(path, content):
    with open(path, WRITE_BYTES) as handle:
        handle.write(content)


def stream_names(data):
    """The members a reader of one tar stream sees: it stops at the first end mark."""
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(data))) as whole:
        return [member.name for member in whole]


def signature_names(parts):
    with archive(parts[0][1]) as first:
        return [name for name in first.getnames() if name.startswith(SIGN_PREFIX)]


def checksum(data):
    return CHECKSUM_PREFIX + base64.b64encode(hashlib.sha1(data).digest()).decode()


def parse_pkginfo(text):
    values = {}
    for line in text.splitlines():
        if PKGINFO_SEPARATOR in line:
            key, value = line.split(PKGINFO_SEPARATOR, 1)
            values.setdefault(key, []).append(value)
    return values


def describe_file(member):
    values = (member.name, member.isdir(), MODE_FORMAT.format(member.mode), member.uid, member.gid, int(member.mtime))
    return dict(zip(FILE_KEYS, values))


def info(path):
    data = read(path)
    parts = segments(data)
    *_, control, payload = parts
    scripts = {}
    with archive(control[1]) as members:
        pkginfo = parse_pkginfo(members.extractfile(PKGINFO).read().decode())
        for member in members:
            if member.name.startswith(SCRIPT_PREFIXES):
                scripts[member.name] = members.extractfile(member).read().decode()
    with archive(payload[1]) as members:
        files = [describe_file(member) for member in members]
    values = (signature_names(parts), len(parts), pkginfo, checksum(control[0]),
              hashlib.sha256(payload[0]).hexdigest(), len(data), stream_names(data), files, scripts)
    return dict(zip(INFO_KEYS, values))


def extract(path, folder):
    with archive(segments(read(path))[-1][1]) as members:
        members.extractall(folder)


def signature(path, folder):
    parts = segments(read(path))
    name = signature_names(parts)[0]
    with archive(parts[0][1]) as first:
        value = first.extractfile(name).read()
    for target, content in zip(SIGNATURE_FILES, (value, parts[1][0])):
        write(os.path.join(folder, target), content)
    print(DIGESTS[name[len(SIGN_PREFIX):].split(NAME_PARTS, 1)[0]])


def index_records(data):
    with archive(segments(data)[-1][1]) as members:
        text = members.extractfile(INDEX_NAME).read().decode()
    records = []
    for block in text.split(RECORD_SEPARATOR):
        record = dict(line.split(FIELD_SEPARATOR, 1) for line in block.splitlines() if FIELD_SEPARATOR in line)
        if record:
            records.append(record)
    return records


def index(path):
    data = read(path)
    parts = segments(data)
    values = (len(parts), signature_names(parts), index_records(data), stream_names(data))
    return dict(zip(INDEX_KEYS, values))


def tar_segment(entries, cut):
    """One gzip member of a tar of (name, content, mode). A cut one has no end mark, as apk wants all but the last."""
    buffer = io.BytesIO()
    writer = tarfile.open(fileobj=buffer, mode=WRITE_TAR, format=tarfile.USTAR_FORMAT)
    for name, content, mode in entries:
        member = tarfile.TarInfo(name)
        member.mode = mode
        if content is None:
            member.type = tarfile.DIRTYPE
            writer.addfile(member)
        else:
            member.size = len(content)
            writer.addfile(member, io.BytesIO(content))
    length = writer.offset
    writer.close()
    raw = buffer.getvalue()
    return gzip.compress(raw[:length] if cut else raw, mtime=0)


def make(path, version, arch, mark, key=None):
    content = read(mark)
    folders = MARK_PATH.split(PATH_SEPARATOR)[:-1]
    parts = [(PATH_SEPARATOR.join(folders[:depth + 1]), None, FOLDER_MODE) for depth in range(len(folders))]
    payload = tar_segment(parts + [(MARK_PATH, content, FILE_MODE)], False)
    made = (PACKAGE_NAME, version + RELEASE_SUFFIX, arch, str(len(content)), hashlib.sha256(payload).hexdigest())
    fields = tuple(zip(MADE_FIELDS, made)) + FIXED_FIELDS
    text = "".join(key_name + PKGINFO_SEPARATOR + value + os.linesep for key_name, value in fields).encode()
    control = tar_segment([(PKGINFO, text, FILE_MODE)], True)
    signed = b""
    if key:
        value = subprocess.run([*SIGN_COMMAND, key], input=control, capture_output=True, check=True).stdout
        member = SIGN_PREFIX + SIGNING_ALGORITHM + NAME_PARTS + KEY_NAME
        signed = tar_segment([(member, value, FILE_MODE)], True)
    write(path, signed + control + payload)


def main(arguments):
    command, rest = arguments[0], arguments[1:]
    handlers = dict(zip(COMMANDS, (info, index, extract, signature, make)))
    if command not in handlers:
        raise SystemExit(__doc__)
    result = handlers[command](*rest)
    if result is not None:
        json.dump(result, sys.stdout)


if __name__ == "__main__":
    main(sys.argv[1:])
