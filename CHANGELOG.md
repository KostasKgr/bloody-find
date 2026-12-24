# Changelog

## 0.1.0

First public version.

- Checks GNU find arguments against an allowlist, then runs `/usr/bin/find` with the same arguments or refuses.
- Refuses actions that run programs, delete files or write to files, and searches that start at `/`.
- Supports GNU findutils 4.9.0 (Ubuntu 24.04) and 4.10.0 (Debian 13) on Linux x86-64.
