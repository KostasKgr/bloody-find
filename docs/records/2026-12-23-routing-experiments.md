# Routing experiments, 2026-12-23

These experiments support [routing.md](../routing.md). They ran in scratch directories on Debian 13 with Bash,
Python 3 and Go. No SSH server, shell configuration or policy engine was changed.

## Bash name resolution

| Experiment | Result |
| --- | --- |
| Define a function named `/usr/bin/true`, then run `/usr/bin/true` | The function ran. An absolute path does not bypass functions |
| The same under `bash --posix` and dash | The definition was refused |
| Import a function named `/usr/bin/true` through the environment | Bash refused the import |
| Import a function named `find` through the environment | `find` ran the function |
| `hash -p /bin/echo find`, then `find` | `/bin/echo` ran |
| `alias find=…` with aliases enabled | `find` ran the alias; `\find` and `'find'` did not |

## Start-up files

A temporary home directory held a `.bashrc` that defines `find`. Each case ran `bash -c 'find …'`.

| Condition | `.bashrc` read |
| --- | --- |
| Standard input is `/dev/null` | No |
| `SSH_CLIENT` set, as `sshd` does | Yes |
| Standard input is a socket | Yes |
| `BASH_ENV` names the file | Yes |
| `bash --noprofile --norc -p`, with `SSH_CLIENT`, `BASH_ENV` and an exported `find` function | No, and the function was not imported |

## Command rewriting

A Go prototype with `mvdan.cc/sh/v3` v3.11.0 replaced the first word of each simple command when its literal value
was `find`, `/usr/bin/find` or `/bin/find`, by source offset.

| Input | Result |
| --- | --- |
| `find`, `'find'`, `f"in"d`, `\find`, `/usr/bin/find` | Rewritten |
| Inside `$(…)`, `<(…)`, loops, pipelines, and after assignments | Rewritten; arguments such as `"$d"` and `"${args[@]}"` were unchanged |
| A here-document that contains `find .` | Unchanged |
| `$cmd . -delete` | Not rewritten; recognized as a dynamic command name |
| `env find`, `timeout 5 find`, `command find`, `xargs find`, `busybox find`, `bash -c 'find …'`, `eval "find …"`, `ssh h 'find …'` | Not rewritten; `find` visible as an argument |
| `./find .` | Not rewritten and not noticed |
| A script that defines a function `find` | The call was rewritten; the definition was visible |

## Landlock

A Python launcher applied a ruleset that handled all file-system rights of ABI 3 and allowed reading below `/`, and
execution of `/usr/bin/find`, the dynamic loader and the named program only. It then started the program.

| Command under the ruleset | Result |
| --- | --- |
| `/usr/bin/find d -name keep` | Worked |
| `bloody-find d -name keep` | Worked, including the version query |
| `find … -exec /usr/bin/id ;` | Permission denied |
| `find … -delete`, `find … -fprint d/out` | Permission denied |
| `find … -exec /lib64/ld-linux-x86-64.so.2 /usr/bin/id -u ;` | **`id` ran.** The loader is permitted, and it mapped the program itself |

The kernel reported Landlock ABI 6 on Debian 13 (Linux 6.12) and ABI 7 on Ubuntu 24.04 under WSL2 (Linux 6.18). The
ruleset itself was tried only on Debian 13.
