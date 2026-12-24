# Clean installation test, 2026-12-24

**Result:** the README's installation steps work in fresh `debian:13` and `ubuntu:24.04` containers once `libxml2` is
installed. Without it, `scripts/bootstrap.sh` failed on both, because the extracted Clang could not load
`libxml2.so.2`. The README and CONTRIBUTING prerequisites now include it.

The steps ran as an unprivileged user with sudo, at commit `d1d9032`. The repository was cloned from a local bundle and not
from GitHub. In each container the build passed its 22 tests, the installed executable belonged to root with mode 755,
a permitted search ran, and `-delete` was refused with status 125. The integration tests were not run there.
