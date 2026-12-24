# bloody-find

**Let your coding agent use `find` without letting it delete files or run programs.**

`bloody-find` takes ordinary GNU `find` arguments. If the search only reads and prints, it runs the real `find`. If
not, it refuses, and says why:

```console
$ bloody-find . -name '*.go' -type f
./main.go
./server/http.go

$ action=-delete
$ bloody-find . -name '*.tmp' "$action"
bloody-find: blocked argument 4: -delete
Reason: deleting files is not permitted by bloody-find.
No search was run.
```

## Why not a rule on the command text?

A permission rule that reads `find . -name '*.tmp' "$action"` cannot know what `$action` holds. `bloody-find` checks the
arguments after Bash has expanded every variable, array and glob, so it sees exactly what `find` would receive.

It works from a list of what is allowed. Anything it does not recognize is refused, never passed on. And because it
understands the syntax, `-name -delete` is still a harmless search for a file called `-delete`.

## What it allows

| Allowed | Refused |
| --- | --- |
| Tests on name, path, type, size, time, owner and permissions | Running programs: `-exec`, `-execdir`, `-ok`, `-okdir` |
| `!`, `-a`, `-o`, parentheses, `-prune`, `-maxdepth` | Deleting files: `-delete` |
| `-print`, `-print0`, `-printf`, `-ls` | Writing to files: `-fprint`, `-fprintf`, `-fls` and similar |
| Pipelines, such as `-print0 \| xargs -0 wc -l` | Searches that start at `/`, such as `"$unset/"` |

A permitted search gives `find`'s own output and exit status. A refused one exits with 125.
[Full syntax reference](docs/syntax.md)

## Install

You need Linux on x86-64 (Intel Haswell, AMD Zen or newer), with **Debian 13**, **Ubuntu 24.04** or
**Ubuntu 26.04**. WSL2 has been tested with Ubuntu 24.04 only.

```bash
# On Ubuntu 26.04, replace libxml2 with libxml2-16.
sudo apt-get install git curl gcc libc6-dev libxml2
git clone https://github.com/KostasKgr/bloody-find.git
cd bloody-find
scripts/bootstrap.sh    # downloads the build tools into .toolchain/
scripts/build.sh        # tests and builds
sudo install -o root -g root -m 755 build/bloody-find /usr/local/bin/bloody-find
```

Installing it as root matters: a copy that the agent can overwrite restricts nothing.

## Use it with an agent

1. Allow `bloody-find` with any arguments in your agent's command permissions. Keep your existing rules for plain
   `find`, and for pipes and redirections: `bloody-find . | xargs rm` still deletes.
2. Add this to the agent's instruction file, such as `AGENTS.md`:

   ```text
   Use `bloody-find` instead of `find`. It takes the same arguments, but only permits searches that read and
   print. If it refuses a search, read the reason and correct the arguments.
   ```

To send plain `find` commands to it automatically, locally or over SSH, see the [routing design](docs/routing.md).

## Limits

- It is early software, written in [Blood](https://github.com/anomalyco/blood), a pre-alpha language. It has had no
  independent security review.
- It is a guard against mistakes and injected instructions, not a sandbox. It only covers searches that go through it,
  and does not stop an agent from running another program.
- It does not limit which files a search can list, or how long it takes.

The [threat model](docs/design.md#threat-model) has the details.

## More

- [Syntax](docs/syntax.md): everything supported and refused, exit statuses, and differences from GNU find
- [Design](docs/design.md): how it works and what it relies on
- [Validation records](docs/records/): what was tested, and where
- [Contributing](CONTRIBUTING.md): building, testing and adding a findutils version

Found a problem, or a way past the checks? [Open an issue](https://github.com/KostasKgr/bloody-find/issues).

[MIT licensed](LICENSE).
