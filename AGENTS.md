# Agent instructions

This is a public open source project. Do not add personal or local information, such as host names, home directory
paths or the names of private projects, to files or commit messages.

- [CONTRIBUTING.md](CONTRIBUTING.md) has the build and test commands, and what a change needs.
- [docs/design.md](docs/design.md) describes the architecture and the trust boundary. Read it before changing `policy/`
  or `cli/`.
- The policy is an allowlist. Never pass unrecognized syntax on to find, and never add a way to change the backend path
  or relax the policy.
- Files in `docs/records/` are dated evidence. Add a new record instead of updating an old one.
