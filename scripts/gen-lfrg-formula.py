#!/usr/bin/env python3
"""Write Formula/lfrg.rb from a lanternfish release MANIFEST.

    python3 -I scripts/gen-lfrg-formula.py --manifest MANIFEST --version VERSION \\
        --base-url BASE_URL [--out Formula/lfrg.rb]

--manifest   the release MANIFEST: a header line `lanternfish-release VERSION`,
             then one line `<64 lowercase hex sha256>  <file name>` per asset.
             Its signature (MANIFEST.sig) is checked by whoever fetched the
             file; this script reads the text only.
--version    the release version; it must equal the manifest header.
--base-url   where the assets are served, with no trailing slash, ending in
             /vVERSION (the release's own directory), e.g.
             https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.0
--out        the file to write. Without it the formula goes to standard output.
             The file is written in full or not at all (a temporary file in
             the same directory, then a rename); on any refusal an existing
             file is left as it was.

Exit status: 0 written, 1 input refused (a `gen-lfrg-formula:` line on standard
error says why), 2 wrong usage.

The formula is built only from the three client archives
`lanternfish-client-VERSION-TARGET.tar.gz`. Other assets in the manifest are
ignored. The script refuses (fail closed): a missing, duplicate or malformed
line, a header that is not exactly `lanternfish-release VERSION`, a missing
client target, and any client archive it does not know (a new target needs a
decision and a change here, never a silent skip). The version and the base URL
become Ruby source in double quotes, so both are checked against a strict
allowlist first. Standard library only.
"""

import os
import re
import sys
import tempfile

MAX_MANIFEST_BYTES = 1 << 20

# The client targets the formula serves. Intel macOS is not among them, on
# purpose: the template refuses it with a message.
TARGETS = (
    "aarch64-apple-darwin",
    "aarch64-unknown-linux-musl",
    "x86_64-unknown-linux-musl",
)

VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+", re.ASCII)
HASH_RE = re.compile(r"[0-9a-f]{64}", re.ASCII)
NAME_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*", re.ASCII)
# https://HOST[:PORT]/PATH with no query, fragment, userinfo or Ruby-significant
# character; no empty or dot segments; no trailing slash.
BASE_URL_RE = re.compile(
    r"https://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?(/[A-Za-z0-9_][A-Za-z0-9_.~-]*)+",
    re.ASCII,
)
CLIENT_PREFIX = "lanternfish-client-"


class Refused(Exception):
    pass


def refuse(message):
    raise Refused(message)


def check_version(version):
    if not VERSION_RE.fullmatch(version):
        refuse("--version %r is not MAJOR.MINOR.PATCH (digits only)" % version)


def check_base_url(base_url, version):
    if not BASE_URL_RE.fullmatch(base_url) or ".." in base_url.split("://", 1)[1]:
        refuse(
            "--base-url %r is not a plain https URL with no trailing slash, query, "
            "fragment, credentials or special characters" % base_url
        )
    host_port = base_url.split("://", 1)[1].split("/", 1)[0]
    if ":" in host_port and not 0 < int(host_port.rsplit(":", 1)[1]) < 65536:
        refuse("--base-url %r has a bad port" % base_url)
    if base_url.rsplit("/", 1)[1] != "v" + version:
        refuse("--base-url %r does not end in /v%s" % (base_url, version))


def read_manifest(path):
    try:
        with open(path, "rb") as handle:
            data = handle.read(MAX_MANIFEST_BYTES + 1)
    except OSError as err:
        refuse("cannot read the manifest: %s" % err.strerror)
    if len(data) > MAX_MANIFEST_BYTES:
        refuse("the manifest is larger than %d bytes" % MAX_MANIFEST_BYTES)
    if not data:
        refuse("the manifest is empty")
    if b"\0" in data or b"\r" in data:
        refuse("the manifest has a NUL or carriage-return byte")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        refuse("the manifest is not UTF-8")
    if not text.endswith("\n"):
        refuse("the manifest does not end with a newline")
    return text[:-1].split("\n")


def parse_manifest(lines, version):
    """Return {target: sha256} for the client archives."""
    if lines[0] != "lanternfish-release " + version:
        refuse("the manifest header is not exactly 'lanternfish-release %s'" % version)
    entries = {}
    for number, line in enumerate(lines[1:], start=2):
        parts = line.split("  ")
        if len(parts) != 2 or not HASH_RE.fullmatch(parts[0]) or not NAME_RE.fullmatch(parts[1]):
            refuse("manifest line %d is not '<64 lowercase hex>  <file name>'" % number)
        digest, name = parts
        if name in entries:
            refuse("manifest line %d repeats the entry for %s" % (number, name))
        entries[name] = digest
    prefix = CLIENT_PREFIX + version + "-"
    found = {}
    for name, digest in entries.items():
        if not name.startswith(CLIENT_PREFIX):
            continue
        target = name[len(prefix):-len(".tar.gz")] if name.startswith(prefix) and name.endswith(".tar.gz") else None
        if target not in TARGETS:
            refuse("the manifest lists a client archive this generator does not know: %s" % name)
        found[target] = digest
    for target in TARGETS:
        if target not in found:
            refuse("the manifest has no client archive for %s" % target)
    return found


TEMPLATE = """\
# Generated by scripts/gen-lfrg-formula.py from the release manifest. Do not edit by hand.
class Lfrg < Formula
  desc "Permission-aware code search client with ripgrep-compatible flags"
  homepage "https://github.com/stillglow-dev/lanternfish"
  license "Apache-2.0"

  on_macos do
    on_arm do
      url "@BASE@/lanternfish-client-@VERSION@-aarch64-apple-darwin.tar.gz"
      sha256 "@SHA_aarch64-apple-darwin@"
    end
    on_intel do
      # No Intel build exists. The Apple silicon file is named only so that
      # the formula loads; the formula is disabled here and is never fetched.
      disable! date: "2026-12-15", because: "has no build for Intel Macs, only for Apple silicon"
      url "@BASE@/lanternfish-client-@VERSION@-aarch64-apple-darwin.tar.gz"
      sha256 "@SHA_aarch64-apple-darwin@"
    end
  end

  on_linux do
    on_arm do
      url "@BASE@/lanternfish-client-@VERSION@-aarch64-unknown-linux-musl.tar.gz"
      sha256 "@SHA_aarch64-unknown-linux-musl@"
    end
    on_intel do
      url "@BASE@/lanternfish-client-@VERSION@-x86_64-unknown-linux-musl.tar.gz"
      sha256 "@SHA_x86_64-unknown-linux-musl@"
    end
  end

  def install
    bin.install "bin/lfrg"
    prefix.install "LICENSE", "NOTICE", "THIRD-PARTY-LICENSES.md", "THIRD-PARTY-LICENSE-TEXTS.txt"
  end

  test do
    assert_match "lfrg #{version}", shell_output("#{bin}/lfrg --version")
  end
end
"""


def render(version, base_url, digests):
    out = TEMPLATE.replace("@BASE@", base_url).replace("@VERSION@", version)
    for target, digest in digests.items():
        out = out.replace("@SHA_%s@" % target, digest)
    if "@" in out:
        refuse("internal error: an unfilled placeholder")
    return out


def write_atomically(path, text):
    directory = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(prefix=".lfrg.", suffix=".tmp", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def parse_args(argv):
    wanted = {"--manifest", "--version", "--base-url", "--out"}
    values = {}
    i = 0
    while i < len(argv):
        flag = argv[i]
        if flag in ("-h", "--help"):
            print(__doc__)
            sys.exit(0)
        if flag not in wanted or i + 1 >= len(argv) or flag in values:
            usage()
        values[flag] = argv[i + 1]
        i += 2
    if not {"--manifest", "--version", "--base-url"} <= set(values):
        usage()
    return values


def usage():
    sys.stderr.write(
        "usage: gen-lfrg-formula.py --manifest MANIFEST --version VERSION --base-url BASE_URL [--out FILE]\n"
        "gen-lfrg-formula: wrong arguments (see --help)\n"
    )
    sys.exit(2)


def main(argv):
    args = parse_args(argv)
    try:
        version, base_url = args["--version"], args["--base-url"]
        check_version(version)
        check_base_url(base_url, version)
        digests = parse_manifest(read_manifest(args["--manifest"]), version)
        text = render(version, base_url, digests)
        if "--out" in args:
            write_atomically(args["--out"], text)
        else:
            sys.stdout.write(text)
    except Refused as err:
        sys.stderr.write("gen-lfrg-formula: %s\n" % err)
        return 1
    except OSError as err:
        sys.stderr.write("gen-lfrg-formula: %s\n" % (err.strerror or err))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
