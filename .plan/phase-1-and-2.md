# Plan: bloody-find Phase 1 and Phase 2

Status: completed 2026-12-23. Results: [validation](../docs/records/2026-12-23-validation.md),
[routing recommendation](../docs/routing.md).

Phase 1 delivers `bloody-find`, a Blood program that validates its argument vector against an
allowlisted GNU find grammar and then replaces itself with `/usr/bin/find`. Phase 2 delivers a
design document only. Phase 3 (a validator-only interface) is listed as future work and nothing else.

## Findings

Observed on Debian 13 (x86-64) with disposable probes outside the repository.

| Subject | Observation |
| --- | --- |
| Blood release | v0.0.20 (2026-12-23) supersedes v0.0.19 and fixes memory-safety bugs in the ownership checker. |
| Build dependency | Blood needs Clang 16+. Clang 19 extracted from Debian packages into a user-owned directory works, without installation or root. |
| Raw arguments | `std.os.args_bytes()` returns the exact argument bytes. `std.os.args()` is lossy and must not be used. |
| Execution | `std.sys.exec_replace` calls `execve` with a fixed path, explicit argv and explicit environment. No shell and no `PATH` search. The process ID is unchanged, so exit status and signals are find's own. A closed pipe ended the probe and find alike, with status 141. |
| Non-UTF-8 arguments | `exec_replace` takes `str`, and `std` exposes no public unchecked conversion from bytes. `run_raw_inherit` accepts raw bytes but keeps a parent process, which weakens signal behaviour. |
| Effects | The compiler rejected a function that used `std.sys.ProcSys` without declaring it. The parser can have no effects, with exec authority granted only in `main`. The manifest needs `ffi: Ffi {}` for `ProcSys`. |
| Descriptors | The backend inherits every open descriptor of the caller, as it does when find is run directly. |
| Ubuntu 24.04 userland | An official Ubuntu base image runs under unprivileged `bwrap` with findutils 4.9.0. A binary built on Debian 13 ran there. |
| Backend failure tests | `bwrap` can mount another file over `/usr/bin/find` in a private namespace, so the production binary can be tested with a missing or wrong backend and needs no override. |
| GNU find 4.9.0 and 4.10.0 | The 25 parser probes gave the same results on both. A full comparison is task T2. |

## Decisions

### D1. Scans that start at the filesystem root

An unset variable turns `find "$dir/"` into `find /`. Only the wrapper sees the expanded value.

- [x] **Always block** a start point that is lexically `/`, including `//`, `/.` and `/..`, whatever other
  options are present. Decided 2026-12-23.

The check is lexical. A symlink to `/`, or enough `../` components, is not detected, and this is
documented as a guard against mistakes and not a boundary.

### D2. Backend identity

The path is fixed at `/usr/bin/find` in every option.

- [x] **A (chosen):** before an accepted search, check that the file is a regular,
  root-owned file that group and others cannot write, then run `/usr/bin/find --version` and require
  GNU findutils 4.9.0 or 4.10.0. Costs one extra fixed launch, estimated at 1 ms when planned and
  measured at about 5 ms on Debian 13 and 9 ms on WSL2. A findutils upgrade
  beyond those versions stops accepted searches until its grammar is reviewed and added.
  Further versions are added on demand.
- [ ] **B:** file checks only. No extra launch and no breakage on upgrade, but BusyBox or an
  unreviewed version is not detected.
- [ ] **C:** pin a SHA-256 digest at build time. Strongest identity, but each distribution needs its own
  build and each package rebuild breaks it.

### D3. Build and test isolation

- [x] **A (chosen):** a Git-ignored directory in the checkout holds the verified Blood release,
  extracted Clang and strace packages, and the Ubuntu base image. Tests run under unprivileged
  `bwrap`. Nothing is installed, and removing the directory removes everything.
- [ ] **B:** Docker images. More familiar to contributors, but uses the root-equivalent daemon and
  leaves images on the host.

Both use kernel namespaces on the host kernel, so Docker adds no threat coverage. If a defect let a
destructive command through, only a disposable fixture would be writable. WSL2 is covered by D7.

### D4. Commit identity

- [x] Keep the configured Git identity and the existing history. Decided 2026-12-23.

### D5. License

- [x] MIT, copyright "bloody-find contributors". Decided 2026-12-23.

### D6. Phase 2 document

- [x] `docs/` holds a generic design for a Go shell policy engine. Notes for any specific private
  integration are kept outside this repository, which does not name one. Decided 2026-12-23.

### D7. WSL2 verification

A read-only inspection of an Ubuntu 24.04 WSL2 machine found findutils 4.9.0, with the same
`/usr/bin/find` digest as the Ubuntu base image, and working unprivileged `bwrap`.

- [x] Mirror the checkout on that machine and build and test in it directly. Nothing outside the checkout
  is installed or configured. Decided 2026-12-23.

## Defaults

- **Pin:** Blood 0.0.20, with its published SHA-256.
- **Non-UTF-8 arguments:** rejected before launch, with a distinct message. No custom FFI.
- **Grammar:** the subset common to findutils 4.9.0 and 4.10.0. Every token is parsed before launch.
- **Supported:** name, path, regex, type, size, time, permission, owner, link and reference-file tests;
  `-H`, `-L`, `-P`, `-follow`, `-O0` to `-O3`; operators, `-prune`, `-quit`, depth options;
  `-print`, `-print0`, `-printf`, `-ls`.
- **Blocked:** `-exec`, `-execdir`, `-ok`, `-okdir`, `-delete`, `-fprint`, `-fprint0`, `-fprintf`,
  `-fls`, `-files0-from`.
- **Unsupported:** `-D`, `-context`, `-printf %Z`, and anything not listed.
- **Help:** a sole `--help` or `--version` prints the wrapper's own text and does not launch find.
- **Environment:** the backend receives only `LANG`, `LC_*` and `TZ`. `PATH`, `LD_*` and the rest are dropped.
- **Statuses:** 125 for a rejected invocation, 126 for an unsuitable backend or failed launch, 127 for a
  missing backend. GNU find's statuses pass through.
- **Git:** milestone commits pushed to the private `master`. No releases, packages, CI workflows or
  visibility changes. No remote hosts beyond D7.

## Tasks

- [x] T1: Toolchain bootstrap script, manifest, ignore rules, license.
- [x] T2: Research records: Blood APIs, GNU grammar from both source versions, prior art, trust boundary.
- [x] T3: Effect-free parser and policy, with table-driven tests.
- [x] T4: Diagnostics with control-character escaping.
- [x] T5: Backend check and exec component.
- [x] T6: Differential tests on both findutils versions, Bash expansion tests, no-launch proof with
  strace, backend failures, signals and pipelines.
- [x] T7: Property and fuzz tests with recorded seeds.
- [x] T8: README, supported-syntax reference and dated validation record.
- [x] T9: Phase 2 recommendation: flow diagrams, threat matrix, strategy comparison, rollout, test plan.
- [x] T10: Self-review, a scan for private information, and a clean-clone build and test.

## Verification

- `blood check`, `blood lint`, `blood test` and `blood build` pass from a clean clone.
- A start point of `/` is rejected in every spelling listed in D1.
- Accepted invocations match `/usr/bin/find` in output, stderr and status on both versions.
- For every rejected case, strace shows no `execve` after the wrapper's own, and the fixture is unchanged.
- Accepted invocations show only the wrapper, the version check (D2-A) and the search.

## Stop conditions

Work stops and is reported, without a language switch or weaker check, if a Blood defect prevents exact
argv handling or safe rejection, or if a step would need root, a host change or a new external service.

## Known limits

- Blood is pre-alpha and its ownership checker has documented gaps.
- WSL2 was verified on one Ubuntu 24.04 machine under D7.
- The wrapper governs only invocations that reach it. Routing is the subject of Phase 2.
- The wrapper does not limit which readable files a search may list.
