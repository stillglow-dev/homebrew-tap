# stillglow Homebrew tap

Homebrew formulae for [stillglow](https://github.com/stillglow-dev) tools.

| Formula | What it is |
|---|---|
| `lfrg` | The client of [lanternfish](https://github.com/stillglow-dev/lanternfish), a permission-aware code search engine. |

## Install

Install by the full name, which also taps this repository for you:

```sh
brew install stillglow-dev/tap/lfrg
```

or in two commands:

```sh
brew tap stillglow-dev/tap && brew install stillglow-dev/tap/lfrg
```

Always give the full name, `stillglow-dev/tap/<formula>`. After `brew tap`
alone, the short `brew install lfrg` is refused until you trust the formula
(see below).

## Trust

Homebrew 6 and later refuses to load a formula from a tap that is not an
official Homebrew tap until you trust it. A formula is Ruby code that Homebrew
runs on your machine, so trust is your decision to run this tap's code. See
[Tap Trust](https://docs.brew.sh/Tap-Trust).

- `brew install stillglow-dev/tap/lfrg` (the full name) trusts that one
  formula, nothing else in the tap. You do not need a separate step.
- `brew trust --formula stillglow-dev/tap/lfrg` does the same without
  installing, so that the short `brew install lfrg` and `brew upgrade` work.
- `brew trust stillglow-dev/tap` trusts the whole tap, including formulae it
  gets later. Prefer trusting only the formula you want.
- `brew trust` lists what is trusted; `brew untrust --formula
  stillglow-dev/tap/lfrg` takes trust back.

## lfrg

`lfrg` takes `rg`'s flags and searches only what you may see. This tap
installs the prebuilt client from the lanternfish GitHub release. It is for
macOS on Apple silicon and Linux on x86_64 or arm64. Intel Macs are not
supported: the formula refuses them with a message.

Check it:

```sh
lfrg --version
```

The formula pins the download by SHA-256, taken from the release's
manifest, so Homebrew refuses a file that differs from the one that was
released.

On Linux with a system glibc older than 2.39 (Ubuntu 22.04 has 2.35), Homebrew
first installs its own `glibc` and a compiler toolchain, about 600 MB in our
test. That is Homebrew's rule for every formula, not something this tap asks
for: `lfrg` is a static binary and needs neither.

### Upgrade

```sh
brew update && brew upgrade lfrg
```

### Uninstall

```sh
brew uninstall lfrg
brew untap stillglow-dev/tap                    # optional: removes the tap itself
brew untrust --formula stillglow-dev/tap/lfrg   # optional: takes back trust, if `brew trust` still lists it
```

Nothing else is left behind:
the tap installs only `bin/lfrg` and the licence files, writes no
configuration, and does not touch your shell start-up files.

## For maintainers

`scripts/gen-lfrg-formula.py` is lfrg's own generator; other formulae
need not use it. `Formula/lfrg.rb` is generated, never edited by hand. After each release, run
the generator on that release's `MANIFEST` (its signature checked first, by
whoever fetched it) and commit the result:

```sh
python3 -I scripts/gen-lfrg-formula.py \
  --manifest MANIFEST \
  --version 0.1.0 \
  --base-url https://github.com/stillglow-dev/lanternfish/releases/download/v0.1.0 \
  --out Formula/lfrg.rb
```

| Option | Meaning |
|---|---|
| `--manifest FILE` | The release `MANIFEST`: first line `lanternfish-release VERSION`, then `<sha256>  <file name>` lines. |
| `--version V` | `MAJOR.MINOR.PATCH`, digits only. Must equal the manifest's header. |
| `--base-url URL` | Where the assets are served: `https://`, ending in `/vVERSION`, no trailing slash, no query or special characters. |
| `--out FILE` | Written in full or not at all. Without it the formula goes to standard output. |

Exit status: 0 written; 1 input refused (a `gen-lfrg-formula:` line on standard
error says why); 2 wrong arguments. The script needs Python 3 and nothing
else. It reads only the three client archives
(`lanternfish-client-V-aarch64-apple-darwin`, `-aarch64-unknown-linux-musl`,
`-x86_64-unknown-linux-musl`, all `.tar.gz`) and ignores the other assets. It
refuses, and leaves any existing output file as it was: a missing, duplicate or
malformed line, a header that is not exactly `lanternfish-release V`, a missing
target, and a client archive it does not know (a new platform needs a decision
and a change to the script, not a silent skip).

Test it with `test/run.sh` (macOS `/bin/bash` 3.2 is enough). It checks that
the committed `Formula/lfrg.rb` equals the generator's output for the
published v0.1.0 manifest in `test/fixtures/lfrg/`, and every refusal. To check the
formula with Homebrew itself, use a throwaway Homebrew, not your own. `brew audit` refuses on a tap that is
not trusted (on Homebrew 7 `brew style` runs anyway), so run `brew trust stillglow-dev/tap` there first, then
`brew style stillglow-dev/tap`, `brew audit --strict --online
stillglow-dev/tap/lfrg` and `brew readall --os=all --arch=all stillglow-dev/tap`.

## Licence

Apache-2.0, see `LICENSE`. The installed client carries its own `LICENSE`,
`NOTICE` and third-party licence files.
