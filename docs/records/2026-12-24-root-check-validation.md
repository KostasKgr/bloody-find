# Validation of the file-system root check, 2026-12-24

**Result:** all checks passed on Debian 13 and on Ubuntu 24.04 under WSL2, at commit `6eeedf5`. The machines are
those of the [first validation](2026-12-23-validation.md).

The change refuses start points that are the same directory as `/` by device and inode.

| Check | Debian 13 | WSL2 |
| --- | --- | --- |
| `scripts/build.sh` | 22 tests passed, no lint findings | The same |
| `tests/integration.sh 1 3000` | 3,222 passed in each image, host checks passed | The same |
| `scripts/blood test policy/fuzz_tests.blood --seeds 0:20000` | 4 properties passed | Not run |
| No arguments, with `/` as the working directory | Not run by hand | 125 |
| `. -name x`, with `/` as the working directory | 125 | Not run by hand |
| A recursive bind mount of `/` as the start point | 125 | Not run |

The integration suite covers `../..`, symbolic links and chains of links to `/`, `/proc/self/root`, and `.`, given
and implied, in `/`. It also checks that a directory below `/` is still searched when `/` is the working directory.

The bind mount was tested by hand and is not in the suite. The time cost of the added checks was not measured.
