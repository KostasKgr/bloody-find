# Validation, 2026-12-23

**Result:** all checks passed on Debian 13 and on Ubuntu 24.04 under WSL2, for bloody-find 0.1.0 at
commit `4b7f0af`. Runs marked † used commit `0ffd751`, which passed one more locale variable, `LC_IDENTIFICATION`, to find.

## Environments

| | Debian 13 | Ubuntu 24.04.5, WSL2 |
| --- | --- | --- |
| Kernel | 6.12.121+deb13-cloud-amd64 | 6.18.58.1-microsoft-standard-WSL2 |
| Host `/usr/bin/find` | GNU findutils 4.10.0 (4.10.0-3) | GNU findutils 4.9.0 (4.9.0-5build1) |
| Blood | 0.0.20 | 0.0.20 |
| Clang | 19.1.7 | 19.1.1 |
| strace | 6.13 | 6.8 |

Each machine also ran the image tests against both findutils versions: 4.10.0 in a Debian 13 image and 4.9.0 in
an Ubuntu 24.04.5 image.

## Commands and results

| Command | Result on each machine |
| --- | --- |
| `scripts/blood check` | Passed |
| `scripts/blood lint` | 0 findings |
| `scripts/blood test` | 20 passed, 0 failed |
| `scripts/blood build bloody_find.main -o build/bloody-find` | Built |
| `tests/integration.sh 1 3000` | Each image: 3190 passed, 0 failed. Backend and host checks passed |

Debian 13 only:

| Command | Result |
| --- | --- |
| `scripts/blood test policy/fuzz_tests.blood --seeds 0:100000`, and with `--seeds 100000:100000` | 4 properties, 200,000 cases each in total, passed |
| `tests/integration.sh 2 3000` and `tests/integration.sh 3 3000` † | Each image: 3190 passed, 0 failed |
| Build from a clean clone in another directory | Byte-identical executable, and `tests/integration.sh 4 1000` passed |

## Coverage of the integration tests

- **Refused invocations:** status 125, empty standard output, no backend launch in the log, and an unchanged
  fixture, judged by inode, mode, size, link target, modification time and change time.
- **Permitted invocations:** the same standard output, standard error and status as find, and exactly two
  launches: the version query and the unchanged argument vector.
- **Generated expressions:** 9,000 vectors per image on Debian 13, of which 2,708 were permitted. Find parsed all
  of those.
- **Host:** strace counted one started program for each refused action and three for a permitted search,
  including one that uses `-printf` and `-ls`.
- **Signals:** TERM, INT, HUP and KILL sent to the wrapper's process ID ended the search with status 128 plus the
  signal number.
- **Backends:** missing, symbolic link, writable file, writable directory, other owner, not executable, not a
  program, BusyBox, findutils 4.8.0, and a version query that fails. Each gave the expected status and reason, and
  no search.

## Defects found and corrected

- **Property test, seed 3722:** the test did not allow for `-printf` taking `-exec` as text. The wrapper was
  correct, and find prints `-exec`. The case is now a named test.
- **First integration runs:** the fixture was incomplete, and backend failures were not tied to a reason. The
  suite now verifies the fixture and the exact reason.

## Overhead

Mean † of 200 consecutive searches of a small directory with `-maxdepth 0`:

| | find | bloody-find |
| --- | --- | --- |
| Debian 13 | 1.0 ms | 5.8 ms |
| WSL2 | 0.7 ms | 9.9 ms |

This is one run on machines with other work, so it shows the scale and not a precise cost.

## Limits of this validation

- Generated vectors use a fixed vocabulary, so they do not cover every operand value.
- Time and access-time output was compared only where both runs could see the same values.
- Arm64, other distributions, SELinux systems and network file systems were not tested.
- No independent review took place.
