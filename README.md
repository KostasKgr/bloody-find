# bloody-find

`bloody-find` is a restricted front end for GNU find, written in [Blood](https://github.com/anomalyco/blood).
It takes ordinary `find` arguments, checks all of them, and then either refuses the whole command or runs
`/usr/bin/find` with exactly the same arguments.

It is meant for coding agents that search through Bash, locally or over SSH. Bash expands variables, arrays
and globs first, so the check applies to the arguments that find would receive and not to the command text.

```bash
bloody-find . -name '*.go' -type f
bloody-find . -maxdepth 2 -type f -print0 | xargs -0 wc -l
bloody-find . \( -name '*.go' -o -name '*.md' \) -print
```

```console
$ action=-delete
$ bloody-find . -name '*.tmp' "$action"
bloody-find: blocked argument 4: -delete
Reason: deleting files is not permitted by bloody-find.
No search was run.
```

**Status:** early software, built with a pre-alpha compiler. It has had no independent security review.

## Behaviour

- Searches that only read and print are permitted. [docs/syntax.md](docs/syntax.md) lists the syntax.
- Actions that run programs, delete files or write to files are blocked, as is any search that starts at `/`.
- Syntax that is not listed is unsupported and refused. Nothing unknown is passed on to find.
- An action name used as an operand is only text: `bloody-find . -name -delete` searches for a file called
  `-delete`.
- A permitted search replaces the wrapper process with find, so output, exit status and signals are find's.

| Exit status | Meaning |
| --- | --- |
| 0, 1 | GNU find's own status |
| 125 | The arguments were refused |
| 126 | `/usr/bin/find` is unsuitable or could not be started |
| 127 | `/usr/bin/find` does not exist |

Refusals are written to standard error in three lines: the class (`blocked`, `unsupported` or `invalid`) with
the argument's position and text, the reason, and `No search was run.` Bytes outside printable ASCII are
escaped.

## Requirements

- Linux on x86-64, with a CPU that supports x86-64-v3 (Intel Haswell or AMD Zen, or newer).
- GNU findutils 4.9.0 (Ubuntu 24.04) or 4.10.0 (Debian 13), installed as `/usr/bin/find` and writable by root
  alone. With any other version the wrapper refuses to search. Further versions are added on demand; see
  [Adding a findutils version](docs/design.md#adding-a-findutils-version).

## Build

```bash
scripts/bootstrap.sh          # downloads the pinned tools into .toolchain/, without root
scripts/build.sh              # checks, lints, tests and builds build/bloody-find
tests/integration.sh          # needs bwrap; takes about a minute
```

`bootstrap.sh` needs `curl`, `tar`, `apt-get` and `gcc` with its C library headers. It pins the Blood release
and test images by SHA-256, and extracts Clang and strace from the host's package archive without installing
them. To undo it, delete `.toolchain/`.

To try the build from a directory that you own:

```bash
install -D -m 755 build/bloody-find "$HOME/bloody-find-test/bloody-find"
"$HOME/bloody-find-test/bloody-find" . -name '*.md'
```

A copy that an agent can overwrite restricts nothing. For use as a control, a trusted account has to own the
executable and every directory above it. [docs/routing.md](docs/routing.md) covers deployment.

## Install

Install a copy that only root can change, so that a caller cannot replace it:

```bash
sudo install -o root -g root -m 755 build/bloody-find /usr/local/bin/bloody-find
```

## Threat model

The wrapper reduces accidental damage by a model that makes mistakes or follows an injected instruction. It
applies only to searches that go through it.

It does not:

- stop a process from running `/usr/bin/find`, another program or an interpreter directly;
- limit which files a search can list, or how long it takes. The root check covers start
  points only: `/usr`, or a link to `/` that `-L` meets during the search, is not refused;
- protect against a changed loader environment, such as `LD_PRELOAD`, or a replaced executable. Both act
  before the wrapper's code runs;
- make the output safe. File names can hold newlines, terminal control sequences or text aimed at a model.
  Use `-print0` between programs;
- replace operating-system isolation.

[docs/design.md](docs/design.md) states the assumptions behind these limits.

## Differences from GNU find

- Arguments that are not valid UTF-8 are refused. Files with such names are still found and printed.
- Only the locale variables and `TZ` are passed on. `POSIXLY_CORRECT`, `BLOCK_SIZE` and the rest have no effect.
- `--help` and `--version`, given alone, describe the wrapper.
- Some input that find accepts is refused; see [docs/syntax.md](docs/syntax.md#stricter-than-gnu-find).
- Each search also runs `/usr/bin/find --version`, which adds a few milliseconds.

## Documentation

| Document | Content |
| --- | --- |
| [docs/syntax.md](docs/syntax.md) | Supported, blocked and unsupported syntax |
| [docs/design.md](docs/design.md) | Architecture, trust boundary and maintenance |
| [docs/routing.md](docs/routing.md) | Recommended design for making agents use the wrapper; not implemented |
| [docs/records/](docs/records/) | Dated research and validation results |

## Future work

A validator-only interface that reports a decision without running a search is deferred. It is not designed or
implemented.

## License

[MIT](LICENSE). The executable includes parts of Blood's runtime and standard library, which are also MIT
licensed; a binary distribution must carry Blood's notice too. No other third-party source is included.
