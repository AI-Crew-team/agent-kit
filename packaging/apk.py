"""Alpine packages and their index without apk, which the build machines lack. Run with python3 -I.

info PACKAGE PUBLIC-KEY       four lines: name, version, architecture, and ok, unsigned, wrong-key or damaged
index FOLDER PRIVATE-KEY      writes FOLDER/APKINDEX.tar.gz of the packages in FOLDER, signed
verify INDEX PUBLIC-KEY       fails unless the index is signed with that key
same PACKAGE PACKAGE          fails unless both hold the same, whatever their signatures are

A package and an index are gzip members joined together. The first one holds the signature, which covers the next
member as it stands in the file.
"""
import base64
import glob
import gzip
import hashlib
import io
import os
import subprocess
import sys
import tarfile
import tempfile
import time
import zlib

GZIP_WINDOW = 31
SIGN_PREFIX = ".SIGN."
# apk looks the public key up by the name behind the digest's name, in /etc/apk/keys.
KEY_NAME = "agent-kit.rsa.pub"
# apk-tools 2 and 3 both take these; Alpine's own repositories are signed as RSA, which is SHA-1.
DIGESTS = {"RSA": "-sha1", "RSA256": "-sha256"}
INDEX_DIGEST = "RSA"
PKGINFO, INDEX_FILE, INDEX_MEMBER = ".PKGINFO", "APKINDEX.tar.gz", "APKINDEX"
PACKAGES = "*.apk"
CHECKSUM_PREFIX = "Q1"
# The index's letter for each field of .PKGINFO that it takes over as it is.
FIELDS = (("P", "pkgname"), ("V", "pkgver"), ("A", "arch"), ("I", "size"), ("T", "pkgdesc"), ("U", "url"),
          ("L", "license"))
CHECKSUM_FIELD, SIZE_FIELD, DEPENDS_FIELD = "C", "S", "D"
STATUS_OK, STATUS_UNSIGNED, STATUS_WRONG_KEY, STATUS_DAMAGED = "ok", "unsigned", "wrong-key", "damaged"
SIGNED_MEMBERS = 3
FILE_MODE = 0o644
NAME_FIELD, VERSION_FIELD, ARCH_FIELD, HASH_FIELD, DEPENDS_KEY = "pkgname", "pkgver", "arch", "datahash", "depend"
PKGINFO_SEPARATOR, DIGEST_SEPARATOR, LINE_END, LIST_SEPARATOR = " = ", ".", "\n", " "
# The control member and the files' member are the last two, whether or not a signature is before them.
CONTROL, PAYLOAD = -2, -1
SIGN_OPTION, VERIFY_OPTION, SIGNATURE_OPTION = "-sign", "-verify", "-signature"
OWNER = "root"
READ_BYTES, WRITE_BYTES, WRITE_TAR = "rb", "wb", "w"
OPENSSL_DIGEST = ("openssl", "dgst")


def members(data):
    """The gzip members of a file, each as (bytes in the file, what they unpack to)."""
    found = []
    while data:
        unpacker = zlib.decompressobj(GZIP_WINDOW)
        content = unpacker.decompress(data)
        rest = unpacker.unused_data
        if not unpacker.eof:
            raise ValueError("a gzip member is cut off")
        found.append((data[:len(data) - len(rest)], content))
        data = rest
    return found


def read(path):
    with open(path, READ_BYTES) as handle:
        return handle.read()


def tar_of(content):
    return tarfile.open(fileobj=io.BytesIO(content), ignore_zeros=True)


def signature(parts):
    """(name, value) of the signature in the first member, or None."""
    with tar_of(parts[0][1]) as first:
        for member in first:
            if member.name.startswith(SIGN_PREFIX):
                return member.name, first.extractfile(member).read()
    return None


def signed_by(parts, public_key):
    """Whether the second member is signed with this key, under the name apk will look for."""
    name, value = signature(parts)
    digest, _, key_name = name[len(SIGN_PREFIX):].partition(DIGEST_SEPARATOR)
    if digest not in DIGESTS or key_name != KEY_NAME:
        return False
    with tempfile.NamedTemporaryFile() as handle:
        handle.write(value)
        handle.flush()
        command = [*OPENSSL_DIGEST, DIGESTS[digest], VERIFY_OPTION, public_key, SIGNATURE_OPTION, handle.name]
        return subprocess.run(command, input=parts[1][0], capture_output=True, check=False).returncode == 0


def pkginfo(control):
    values = {}
    with tar_of(control) as entries:
        for line in entries.extractfile(PKGINFO).read().decode().splitlines():
            key, separator, value = line.partition(PKGINFO_SEPARATOR)
            if separator:
                values.setdefault(key, []).append(value)
    return values


def info(path, public_key):
    parts = members(read(path))
    control, payload = parts[CONTROL], parts[PAYLOAD]
    values = pkginfo(control[1])
    if len(parts) != SIGNED_MEMBERS or signature(parts) is None:
        status = STATUS_UNSIGNED
    elif not signed_by(parts, public_key):
        status = STATUS_WRONG_KEY
    # The signature covers only the control member, which names the hash of the files.
    elif values.get(HASH_FIELD) != [hashlib.sha256(payload[0]).hexdigest()]:
        status = STATUS_DAMAGED
    else:
        status = STATUS_OK
    print(*(values[field][0] for field in (NAME_FIELD, VERSION_FIELD, ARCH_FIELD)), status, sep=LINE_END)


def record(path):
    data = read(path)
    control = members(data)[CONTROL]
    values = pkginfo(control[1])
    checksum = CHECKSUM_PREFIX + base64.b64encode(hashlib.sha1(control[0]).digest()).decode()
    lines = [(CHECKSUM_FIELD, checksum)]
    lines += [(letter, values[key][0]) for letter, key in FIELDS if key in values]
    lines += [(SIZE_FIELD, str(len(data))), (DEPENDS_FIELD, LIST_SEPARATOR.join(values.get(DEPENDS_KEY, [])))]
    return "".join(f"{letter}:{value}{LINE_END}" for letter, value in lines) + LINE_END


def tar_member(name, content, cut):
    """One gzip member with a tar of one file. A cut one has no end mark, so the next member continues the tar."""
    buffer = io.BytesIO()
    writer = tarfile.open(fileobj=buffer, mode=WRITE_TAR, format=tarfile.USTAR_FORMAT)
    entry = tarfile.TarInfo(name)
    entry.size, entry.mode, entry.mtime = len(content), FILE_MODE, int(time.time())
    entry.uname = entry.gname = OWNER
    writer.addfile(entry, io.BytesIO(content))
    length = writer.offset
    writer.close()
    raw = buffer.getvalue()
    return gzip.compress(raw[:length] if cut else raw, mtime=0)


def index(folder, private_key):
    text = "".join(record(path) for path in sorted(glob.glob(os.path.join(folder, PACKAGES))))
    listing = tar_member(INDEX_MEMBER, text.encode(), False)
    command = [*OPENSSL_DIGEST, DIGESTS[INDEX_DIGEST], SIGN_OPTION, private_key]
    value = subprocess.run(command, input=listing, capture_output=True, check=True).stdout
    signed = tar_member(f"{SIGN_PREFIX}{INDEX_DIGEST}.{KEY_NAME}", value, True)
    with open(os.path.join(folder, INDEX_FILE), WRITE_BYTES) as handle:
        handle.write(signed + listing)


def verify(path, public_key):
    parts = members(read(path))
    if signature(parts) is None or not signed_by(parts, public_key):
        raise SystemExit(1)


def same(first, second):
    held = []
    for path in (first, second):
        parts = members(read(path))
        held.append([data for data, _ in (parts[1:] if signature(parts) else parts)])
    if held[0] != held[1]:
        raise SystemExit(1)


def main(arguments):
    handlers = {command.__name__: command for command in (info, index, verify, same)}
    if not arguments or arguments[0] not in handlers:
        raise SystemExit(__doc__)
    try:
        handlers[arguments[0]](*arguments[1:])
    except (OSError, ValueError, KeyError, zlib.error, tarfile.TarError) as error:
        raise SystemExit(f"apk.py: {error!r}") from error


if __name__ == "__main__":
    main(sys.argv[1:])
