# Contributing

Report problems, including ways past the checks, as [GitHub issues](https://github.com/KostasKgr/bloody-find/issues).
Include the arguments, the output of `bloody-find --version` and `find --version`, and your distribution.

## Build and test

```bash
scripts/bootstrap.sh          # downloads the pinned tools into .toolchain/, without root
scripts/build.sh              # checks, lints, tests and builds build/bloody-find
tests/integration.sh          # takes about a minute
```

`bootstrap.sh` needs `curl`, `tar`, `apt-get`, `gcc` with its C library headers, and `libxml2` (`libxml2-16` on Ubuntu
26.04), which Clang loads. It pins the Blood release and the test images by SHA-256, and extracts Clang and strace from
the host's package archive without installing them. To undo it, delete `.toolchain/`. After a change to a pinned version, delete `.toolchain/` and run it again.

The integration tests need `bwrap`, from the `bubblewrap` package, and unprivileged user namespaces.

### User namespaces on Ubuntu

Ubuntu 24.04 and 26.04 can restrict unprivileged user namespaces through AppArmor. If `bwrap` fails with
`setting up uid map: Permission denied`, this lifts the restriction for the whole machine until it restarts:

```bash
sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
```

WSL2 kernels without AppArmor do not have this setting and do not need it.

## Changes

- Add a test for every change to the policy: a unit test in `policy/`, and a case in `tests/suite.sh` when behaviour
  against the real find matters.
- Update [docs/syntax.md](docs/syntax.md) when the accepted syntax changes, and [CHANGELOG.md](CHANGELOG.md) for
  anything a user would notice.
- To support another findutils version, follow
  [Adding a findutils version](docs/design.md#adding-a-findutils-version).
- Keep personal and machine-specific information out of the repository.

[docs/design.md](docs/design.md) describes the architecture and the test layers.

## Binary distribution

The project distributes source only. The executable includes parts of Blood's runtime and standard library. Blood is MIT
licensed, and its `THIRD-PARTY-NOTICES.md` lists parts under other licenses. Anyone who distributes an executable has to
determine which notices apply and include them.
