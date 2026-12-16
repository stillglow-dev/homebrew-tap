#!/usr/bin/env bash
# Tests for scripts/gen-lfrg-formula.py. Works with macOS /bin/bash 3.2.
#
#   test/run.sh
#
# 1. The committed Formula/lfrg.rb equals the generator's output for the
#    published v0.1.0 manifest (test/fixtures/lfrg/MANIFEST-0.1.0).
# 2. Every refusal exits non-zero, prints nothing on stdout, writes no
#    output file, leaves an existing output file as it was, and does not
#    crash (no Python traceback).
# shellcheck disable=SC2250,SC2312
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
GEN="$ROOT/scripts/gen-lfrg-formula.py"
FIX="$ROOT/test/fixtures/lfrg/MANIFEST-0.1.0"
VER=0.1.0
BASE=https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.0
T="$(mktemp -d "${TMPDIR:-/tmp}/tap-test.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); }
bad()
{
  FAIL=$((FAIL + 1))
  echo "FAIL: $1" >&2
}

gen() { python3 -I "$GEN" "$@"; }

# has_hidden DIR: true when DIR holds a dot file (the generator's temporary
# file is one).
has_hidden()
{
  local f
  for f in "$1"/.[!.]* "$1"/..?*
  do
    [[ -e "$f" ]] && return 0
  done
  return 1
}

# expect_refuse NAME MANIFEST VERSION BASE [extra args...]
expect_refuse()
{
  local name=$1 mf=$2 ver=$3 base=$4
  shift 4
  local out="$T/out-$PASS-$FAIL.rb" so="$T/so" se="$T/se" rc
  gen --manifest "$mf" --version "$ver" --base-url "$base" --out "$out" "$@" >"$so" 2>"$se"
  rc=$?
  if [[ "$rc" -eq 0 ]]
  then
    bad "$name: exited 0"; return
  fi
  if [[ -s "$so" ]]
  then
    bad "$name: wrote to stdout"; return
  fi
  if [[ -e "$out" ]]
  then
    bad "$name: left an output file"; return
  fi
  if has_hidden "$T"
  then
    bad "$name: left a temporary file"; return
  fi
  if [[ -n "${WANT:-}" ]] && ! grep -q -- "$WANT" "$se"
  then
    bad "$name: message lacks '$WANT': $(cat "$se")"; return
  fi
  if grep -q Traceback "$se"
  then
    bad "$name: crashed: $(tail -1 "$se")"; return
  fi
  if ! grep -q '^gen-lfrg-formula: ' "$se"
  then
    bad "$name: no 'gen-lfrg-formula:' message"; return
  fi
  ok
  # The same refusal must also leave an existing file alone.
  printf 'keep\n' >"$out"
  gen --manifest "$mf" --version "$ver" --base-url "$base" --out "$out" "$@" >/dev/null 2>&1
  if [[ "$(cat "$out")" != keep ]]; then bad "$name: damaged an existing output file"; else ok; fi
  rm -f "$out"
}

# mf NAME: write a manifest variant from stdin to $T/NAME and echo its path.
mf()
{
  cat >"$T/$1"
  echo "$T/$1"
}

line_for() { grep "  $1\$" "$FIX"; }
CLIENT_MAC=lanternfish-client-0.1.0-aarch64-apple-darwin.tar.gz
CLIENT_LA=lanternfish-client-0.1.0-aarch64-unknown-linux-musl.tar.gz
CLIENT_LX=lanternfish-client-0.1.0-x86_64-unknown-linux-musl.tar.gz
H1=aabba7be06a2b3f2318b8bb57dea34acfcb9357cb49620795a4cc95195e5ab10
H2=7a54720ddb238a471952fc59bb7ec56bb6a331d5cc7b1a45479a9b64c7240559
H3=abb9b51eb341693b4777cdc57cfa59110a10640b615ba1f1d07b48b3f60e311e

# --- 1. the committed formula is the generator's output ----------------
if [[ ! -f "$ROOT/Formula/lfrg.rb" ]]
then
  bad "Formula/lfrg.rb does not exist"
elif gen --manifest "$FIX" --version "$VER" --base-url "$BASE" >"$T/gen.rb" 2>"$T/gen.err"
then
  if cmp -s "$T/gen.rb" "$ROOT/Formula/lfrg.rb"; then ok; else
    bad "Formula/lfrg.rb differs from the generator's output"
    diff "$ROOT/Formula/lfrg.rb" "$T/gen.rb" | head -20 >&2
  fi
else
  bad "generator failed on the published manifest: $(cat "$T/gen.err")"
fi

# --out writes the same bytes, atomically, and replaces an old file.
printf 'old\n' >"$T/o.rb"
if gen --manifest "$FIX" --version "$VER" --base-url "$BASE" --out "$T/o.rb" >/dev/null 2>&1 &&
  cmp -s "$T/o.rb" "$ROOT/Formula/lfrg.rb" && ! has_hidden "$T"; then ok; else bad "--out did not write the formula"; fi

# Same input twice gives the same bytes.
gen --manifest "$FIX" --version "$VER" --base-url "$BASE" >"$T/g1" 2>/dev/null
gen --manifest "$FIX" --version "$VER" --base-url "$BASE" >"$T/g2" 2>/dev/null
if [[ -s "$T/g1" ]] && cmp -s "$T/g1" "$T/g2"; then ok; else bad "output is not deterministic"; fi

# Other assets (server archives, BUILDINFO files) are ignored; order does not matter.
sort -r "$FIX" >"$T/rev"
head -1 "$FIX" >"$T/rev2"
grep -v '^lanternfish-release' "$FIX" | sort -r >>"$T/rev2"
if gen --manifest "$T/rev2" --version "$VER" --base-url "$BASE" >"$T/g3" 2>/dev/null && cmp -s "$T/g3" "$T/g1"; then ok; else bad "line order changes the output"; fi

# The formula carries every hash and URL it should, and no server archive.
for h in $H1 $H2 $H3
do
  if grep -q "\"$h\"" "$T/g1"; then ok; else bad "formula lacks $h"; fi
done
for n in $CLIENT_MAC $CLIENT_LA $CLIENT_LX
do
  if grep -q "\"$BASE/$n\"" "$T/g1"; then ok; else bad "formula lacks url of $n"; fi
done
if grep -q 'BUILDINFO\|lanternfish-0\.1\.0-' "$T/g1"; then bad "formula mentions a server archive"; else ok; fi

# Intel macOS is refused with a message, not left to a load error.
if grep -q 'disable!.*Intel Macs' "$T/g1"; then ok; else bad "formula does not refuse Intel macOS"; fi

# Ruby syntax, when a ruby is installed.
if command -v ruby >/dev/null 2>&1
then
  if ruby -c "$ROOT/Formula/lfrg.rb" >/dev/null 2>&1; then ok; else bad "ruby -c rejects Formula/lfrg.rb"; fi
fi

# --- 2. refusals --------------------------------------------------------
# Missing, empty, oversized, unreadable input.
expect_refuse "manifest file missing" "$T/does-not-exist" "$VER" "$BASE"
: >"$T/empty"
expect_refuse "empty manifest" "$T/empty" "$VER" "$BASE"
expect_refuse "manifest is a directory" "$T" "$VER" "$BASE"
head -c 2000000 /dev/zero | tr '\0' 'a' >"$T/huge"
expect_refuse "oversized manifest" "$T/huge" "$VER" "$BASE"

# Header.
m=$(grep -v '^lanternfish-release' "$FIX" | mf nohdr)
expect_refuse "no header" "$m" "$VER" "$BASE"
m=$(sed '1s/.*/lanternfish-release 0.1.1/' "$FIX" | mf hdr-other)
expect_refuse "header version differs from --version" "$m" "$VER" "$BASE"
m=$(sed '1s/.*/lanternfish-release 0.1.0 /' "$FIX" | mf hdr-trail)
expect_refuse "header with trailing space" "$m" "$VER" "$BASE"
m=$(sed '1s/.*/lanternfish 0.1.0/' "$FIX" | mf hdr-name)
expect_refuse "wrong header word" "$m" "$VER" "$BASE"
expect_refuse "--version differs from header" "$FIX" 0.1.1 "$BASE"

# Missing entries, one target at a time.
for n in $CLIENT_MAC $CLIENT_LA $CLIENT_LX
do
  m=$(grep -v "  $n\$" "$FIX" | mf "miss-$n")
  expect_refuse "missing $n" "$m" "$VER" "$BASE"
done
m=$(grep -v 'lanternfish-client-' "$FIX" | mf noclients)
expect_refuse "no client entries" "$m" "$VER" "$BASE"
m=$(head -1 "$FIX" | mf hdronly)
expect_refuse "header only" "$m" "$VER" "$BASE"

# Duplicates.
m=$({
  cat "$FIX"
  line_for "$CLIENT_MAC"
} | mf dup-same)
expect_refuse "duplicate entry, same hash" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  echo "$H2  $CLIENT_MAC"
} | mf dup-diff)
expect_refuse "duplicate entry, different hash" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  line_for lanternfish-0.1.0-x86_64-unknown-linux-gnu.tar.gz
} | mf dup-server)
expect_refuse "duplicate of an ignored asset" "$m" "$VER" "$BASE"
m=$({
  echo "lanternfish-release 0.1.0"
  echo "lanternfish-release 0.1.0"
  grep -v '^lanternfish-release' "$FIX"
} | mf dup-hdr)
expect_refuse "duplicate header" "$m" "$VER" "$BASE"

# Malformed lines.
# An ignored-looking extra line that is malformed must still be refused (the
# generator reads every line), and so must a damaged line for a real target.
X=lanternfish-0.1.0-extra.tar.gz
badline()
{ # NAME LINE: LINE is added to the real manifest
  local m
  m=$({
    cat "$FIX"
    printf '%b\n' "$2"
  } | mf "bad-$1")
  expect_refuse "malformed: $1" "$m" "$VER" "$BASE"
}
badreal()
{ # NAME LINE: LINE replaces the entry of the macOS client
  local m
  m=$(sed "s|^.*  $CLIENT_MAC\$|$2|" "$FIX" | mf "badreal-$1")
  expect_refuse "malformed real entry: $1" "$m" "$VER" "$BASE"
}
badline upper-hash "$(echo "$H1" | tr a-f A-F)  $X"
badline short-hash "${H1%?}  $X"
badline long-hash "${H1}0  $X"
badline nonhex-hash "${H1%?}g  $X"
badline one-space "$H1 $X"
badline three-spaces "$H1   $X"
badline tab "$H1\t$X"
badline star-binary-mode "$H1 *$X"
badline trailing-space "$H1  $X "
badline leading-space " $H1  $X"
badline no-name "$H1  "
badline no-hash "  $X"
badline slash-in-name "$H1  ../$X"
badline quote-in-name "$H1  a\"x"
badline interp-in-name "$H1  \${x}$X"
badline hash-only "$H1"
badline empty-fields "  "
badreal upper-hash "$(echo "$H1" | tr a-f A-F)  $CLIENT_MAC"
badreal short-hash "${H1%?}  $CLIENT_MAC"
badreal one-space "$H1 $CLIENT_MAC"
m=$({
  cat "$FIX"
  echo
} | mf blank-end)
expect_refuse "blank line at end" "$m" "$VER" "$BASE"
m=$({
  head -2 "$FIX"
  echo
  tail -n +3 "$FIX"
} | mf blank-mid)
expect_refuse "blank line in the middle" "$m" "$VER" "$BASE"
m=$(printf '%s' "$(cat "$FIX")" | mf no-final-newline)
expect_refuse "no final newline" "$m" "$VER" "$BASE"
# Every line valid, and the last one an ignored asset whose name is still valid
# with its last character cut off: without the newline check this would pass.
m=$({
  cat "$FIX"
  printf '%s  extra-asset.txt' "$H1"
} | mf no-final-newline-valid)
WANT='newline' expect_refuse "no final newline, every line valid" "$m" "$VER" "$BASE"
m=$(sed 's/$/\r/' "$FIX" | mf crlf)
expect_refuse "CRLF line ends" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  printf '%s  nul\000x\n' "$H1"
} | mf nul)
expect_refuse "NUL byte" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  printf '%s  \377bad\n' "$H1"
} | mf badutf8)
expect_refuse "invalid UTF-8" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  printf '%s  caf\303\251\n' "$H1"
} | mf nonascii)
expect_refuse "non-ASCII name" "$m" "$VER" "$BASE"

# Client entries the generator does not know: fail closed, never skip.
m=$({
  cat "$FIX"
  echo "$H1  lanternfish-client-0.1.0-x86_64-apple-darwin.tar.gz"
} | mf intel-mac)
expect_refuse "unknown client target (x86_64-apple-darwin)" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  echo "$H1  lanternfish-client-0.1.1-aarch64-apple-darwin.tar.gz"
} | mf other-ver)
expect_refuse "client archive of another version" "$m" "$VER" "$BASE"
m=$({
  cat "$FIX"
  echo "$H1  lanternfish-client-0.1.0-aarch64-apple-darwin.tar.gz.sig"
} | mf client-sig)
expect_refuse "unknown client-like name" "$m" "$VER" "$BASE"

# Version argument is Ruby source in the output: allowlist.
for v in "" v0.1.0 0.1 0.1.0.0 '0.1.0"' '0.1.0#{system(1)}' '0.1.0 ' ' 0.1.0' '0.1.0
' 0.1.0- 0.1.0-rc.1 0.1.0-rc/1 '٠.١.٠' 0.1.0+build
do
  WANT='--version' expect_refuse "version argument '$v'" "$FIX" "$v" "$BASE"
done

# Base URL is Ruby source in the output: allowlist.
for b in "" http://github.com/x/v0.1.0 "$BASE/" "ftp://x/v0.1.0" "https://" "https:///x" 'https://x/v0.1.0"' 'https://x/v0.1.0#{1}' 'https://x/v0.1.0#z' 'https://x/v0.1.0\z' 'https://x/v0.1.0 z' 'https://x/v0.1.0?a=b' 'https://x/v0.1.0%0a' "https://x/v0.1.0'" 'https://x/v0.1.0
' 'https://user@x/v0.1.0' 'https://x/v0.1.0;z' 'https://x/../v0.1.0' 'https://x//v0.1.0' 'https://x:99999999/v0.1.0' \
  'https://x:65536/v0.1.0' 'https://x:99999/v0.1.0' 'https://x:0/v0.1.0' 'https://x:/v0.1.0'
do
  WANT='--base-url' expect_refuse "base url '$b'" "$FIX" "$VER" "$b"
done

# The last path segment must be v<VERSION>: a URL for another release would
# put another release's archives (with this manifest's hashes) in the formula.
for b in https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.1 \
  https://github.com/stillglow-dev/lanternfish/releases/download/0.1.0 \
  https://github.com/stillglow-dev/lanternfish/releases/download \
  https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.0-rc1 \
  https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.0/assets \
  https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.00 \
  https://github.com/stillglow-dev/lanternfish/releases/download/V0.1.0 \
  https://example.com
do
  WANT='--base-url' expect_refuse "base url without /v$VER at the end '$b'" "$FIX" "$VER" "$b"
done
# Not over-tight: a mirror with a port and a short path still works.
if gen --manifest "$FIX" --version "$VER" --base-url https://example.com:65535/v0.1.0 >"$T/mirror.rb" 2>/dev/null &&
  grep -q '"https://example.com:65535/v0.1.0/lanternfish-client-0.1.0-aarch64-apple-darwin.tar.gz"' "$T/mirror.rb"; then ok; else bad "a valid base url with a port was refused"; fi

# Usage errors.
out="$T/u.rb"
for args in "" "--manifest $FIX" "--manifest $FIX --version $VER" "--version $VER --base-url $BASE" \
  "--manifest $FIX --version $VER --base-url $BASE --bogus" \
  "--manifest $FIX --manifest $FIX --version $VER --base-url $BASE" \
  "--manifest $FIX --version $VER --version $VER --base-url $BASE" \
  "--manifest $FIX --version $VER --base-url $BASE extra"
do
  # shellcheck disable=SC2086
  if gen $args --out "$out" >"$T/so" 2>"$T/se"; then bad "usage: accepted '$args'"; elif [[ -s "$T/so" ]] || [[ -e "$out" ]] || grep -q Traceback "$T/se"; then bad "usage: bad refusal of '$args'"; else ok; fi
done

echo "passed $PASS, failed $FAIL"
[[ "$FAIL" -eq 0 ]]
