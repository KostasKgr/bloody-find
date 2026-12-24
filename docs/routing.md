# Routing agents to bloody-find

**Status:** recommendation. Nothing described here is implemented or deployed.

This document is for the maintainer of a shell policy engine that parses Bash in Go, decides whether an agent's
command may run, and starts it locally or over SSH. It recommends how such an engine can send `find` to
`bloody-find`. **Verified** marks behaviour that was
[tested](records/2026-12-23-routing-experiments.md); **assumed** marks what a deployment still has to test.

## Recommendation

1. Install `bloody-find` at one root-owned absolute path, the same on every machine, for example
   `/usr/local/libexec/bloody-find/bloody-find`.
2. In the policy engine, rewrite each simple command whose literal name is `find`, `/usr/bin/find` or `/bin/find` to
   that path, and allow it with any arguments. The wrapper decides about the arguments after expansion.
3. Run the rewritten script in a Bash that the engine starts with a clean environment and without start-up files.
4. Leave every form that cannot be rewritten to the engine's existing decision. Never fall back to plain find.
5. Return status 125 and its message to the agent as an ordinary failed command, without asking the user.
6. Add Landlock as a second, independent layer where the launcher can apply it.

## Division of responsibility

| Question | Decided by |
| --- | --- |
| Which program does this command name? | Policy engine |
| Does the script redefine that name, or change how Bash finds it? | Policy engine |
| Where do redirections write? | Policy engine: `find . > file` writes although the wrapper permits `find .` |
| What do the other commands in the pipeline do? | Policy engine: `find … -print0 \| xargs -0 rm` deletes |
| What arguments does find receive after expansion? | bloody-find |
| Are those arguments permitted? | bloody-find |
| What may a process read, write, execute or connect to? | Operating system |

Command and process substitutions in the arguments run before the wrapper starts, so the engine must judge the
commands inside them.

## Execution flow

### Local

```text
agent: find "$dir" "${args[@]}" -type f | head
  |
policy engine
  | 1. parse; find literal command names, function and alias definitions, redirections
  | 2. rewrite: /usr/local/libexec/bloody-find/bloody-find "$dir" "${args[@]}" -type f | head
  | 3. judge every other command as before
  v
clean Bash: expands "$dir" and "${args[@]}"
  v
bloody-find: checks the expanded arguments
  |-- refuse: status 125, message on standard error --> agent corrects the command
  '-- permit: execve /usr/bin/find --> output
```

### Remote

```text
agent: ssh host 'find "$dir" -name "*.log"'
  |
policy engine (local)
  | 1. take the remote command as one string; parse and rewrite it as above
  | 2. quote the result as one word:
  |      /bin/bash --noprofile --norc -p -c '<rewritten script>'
  v
ssh --> sshd --> the account's login shell --> clean Bash
                  (its start-up files run)      expands on the remote machine
                                                 v
                                          bloody-find (remote copy, same path)
```

The local engine never sees the remote arguments. It does not need to, because it fixes which program receives them.
SSH carries one string to the remote login shell and enforces nothing about its content.

## Rewriting rules

Rewriting by source offset leaves quoting, expansion and layout as the agent wrote them (verified).

| Form | Treatment |
| --- | --- |
| `find`, `'find'`, `\find`, `/usr/bin/find`, `/bin/find` as the literal first word, at any depth | Rewrite and allow |
| `LC_ALL=C find …` | Rewrite, and judge the assignment. `LD_*`, `BASH_ENV`, `ENV`, `PATH`, `IFS` and `GCONV_PATH` must not be allowed |
| `$cmd …`, `"$(…)" …` | Existing decision for dynamic command names. An expanded name can be any program |
| `command find`, `env find`, `timeout 5 find`, `nice find`, `xargs find` | Existing decision for the outer command. Later, rewrite for a short list of outer commands whose option grammar the engine parses |
| `bash -c '…'`, `eval '…'`, `ssh host '…'` with a literal string | Existing decision. Later, apply the same parser to the string |
| `./find`, `/tmp/find`, `busybox find`, `bfs`, `fd` | Other programs. Existing decision |
| A script that defines a function or alias called `find`, or any function with `/` in its name | Do not rewrite or auto-allow. A Bash function can shadow an absolute path (verified) |
| A script that uses `hash -p`, `enable -f`, `source`, `trap` or `alias` | Not auto-allowed, unless the engine already models the builtin |

Show the original and the rewritten text wherever a user approves a command, and log both. A user must not approve text
that differs from what runs.

## Clean Bash

The launcher should start Bash as `/bin/bash --noprofile --norc -p -c SCRIPT` with an environment built from a list
of permitted names. `-p` ignores `BASH_ENV` and exported functions (verified). Debian's and Ubuntu's Bash reads
`.bashrc` even for `bash -c` when `SSH_CLIENT` is set or standard input is a socket (verified on Debian 13), so
the options are necessary for non-interactive use as well.

The cost is that aliases, functions and `PATH` additions from the user's profile disappear. A launcher that needs
them has to treat the profile as trusted and keep it out of the agent's reach.

On a remote machine the login shell runs the account's start-up files first. They must be outside the agent's control.
If they are not, use a server-side forced command: `command="…"` in `authorized_keys`, or `ForceCommand`, with a
root-owned helper that reads `SSH_ORIGINAL_COMMAND` and starts the clean Bash. This enforces the entry point for that
key (assumed, not tested here).

## Refusals and failures

| Status | Message starts with | Treatment |
| --- | --- | --- |
| 125 | `bloody-find: … argument` | Give it to the agent. No prompt, no retry with plain find |
| 126 or 127 | `bloody-find: cannot run the search` | Report a deployment problem to the operator. Refuse find on that machine until it is fixed |
| 127 | A Bash message that the path does not exist | The wrapper is not installed. Treat it the same way |
| 255 from SSH | An SSH message | Connection failure |

Decide by status and message together, because another command in the script can return the same numbers. In a
pipeline, only the last command's status is visible without `pipefail`.

After an agent receives 125, a request for `find` through another route, such as `env find … -delete`, goes to the
engine's ordinary approval. The user then sees one meaningful question instead of one for each search.

## Installation and versions

- A trusted account installs the executable, owned by root with mode 755, below directories that only root can write.
  Neither the agent's account nor its sandbox may write there. A copy in a home directory is not a control if the
  agent runs as that user without a sandbox.
- Record each machine's SHA-256 digest at installation. Check it and `bloody-find --version` from the engine's
  diagnostic command, not for each search.
- A machine without a recorded installation has no find rewriting, and its `find` commands keep the existing decision.
- Replace the file by an atomic rename. Upgrade the wrapper before a distribution upgrade that changes findutils,
  because the wrapper refuses versions it does not know.
- Log the time, machine, original text, rewritten text and status. The expanded arguments are known only to the
  wrapper, which does not log them.

## Operating-system reinforcement

Argument checks cannot stop a process that is allowed to start other programs. These controls are independent of them.

| Goal | Control | Enforceable? |
| --- | --- | --- |
| No writes or deletions by find | Landlock without write rights, or a read-only bind mount in a mount namespace | Yes. Landlock blocked `-delete` and `-fprint` (verified). Landlock does not cover `chmod`, `chown`, `utime` or `setxattr` |
| No programs started by find | Landlock with execute rights for `bloody-find`, `/usr/bin/find` and the dynamic loader only | Partly. It blocked `-exec id`, but running the loader with a program as its argument succeeded (verified) |
| Same | seccomp filter that rejects `execve` | Only after the backend has started. A filter persists across `execve` and cannot read the path argument, so one installed earlier also blocks the launch |
| Limited reading | Landlock read rights for named directories, or a mount namespace | Yes for opening files and listing directories. Landlock does not restrict `stat` |
| No network | Network namespace, or a seccomp filter on `socket` | Yes. Landlock covers TCP bind and connect only, from ABI 4 |
| Bounded resources | A systemd scope or cgroup with CPU, memory and task limits, and a timeout | Yes. The wrapper sets none |

Landlock is the best fit: it needs no root, survives `execve`, and permits the wrapper's two launches while
restricting what follows. The launcher should apply it to the whole script when everything in the script is read-only,
or to `bloody-find` alone through a small root-owned launcher. The kernels tested report ABI 6 (Debian 13) and ABI 7
(WSL2). A launcher must query the ABI, and refuse rather than continue when it is too old.

[Nono](https://github.com/nolabs-ai/nono) can supply such a sandbox around a whole agent. An agent already confined
there gains little from the wrapper inside the sandbox. The wrapper matters most where commands leave it: on the host
and over SSH.

## Threat matrix

| Vector | Control | Enforcement point | Residual risk | Verification |
| --- | --- | --- | --- | --- |
| `find … -delete`, `-exec`, `-fprint` | Token policy | bloody-find | A defect in the wrapper or compiler | Integration tests; add Landlock |
| Dangerous token from a variable, array, glob or substitution | Check after expansion | bloody-find | None known | Bash expansion tests |
| Unset variable turns `"$dir/"` into `/` | Root check | bloody-find | Large directories below `/`; links to `/` that `-L` meets | Unit and integration tests; resource limits |
| Dynamic command name | Never auto-allowed | Policy engine | The user approves without knowing the value | Engine tests |
| Function, alias or `hash` entry | Refuse scripts that define them; clean Bash | Policy engine, launcher | A construct that the parser misreads | Differential tests against Bash |
| `PATH` change | Absolute path | Policy engine | None for rewritten commands | Engine tests |
| Start-up files, `BASH_ENV`, exported functions | `--noprofile --norc -p`, listed environment | Launcher | The remote login shell's own start-up | Start-up tests on each machine |
| `LD_PRELOAD` and similar | Listed environment; refuse such assignments | Launcher, policy engine | Remote `~/.ssh/environment` where the server permits it | Environment tests |
| `env`, `timeout`, `xargs`, nested shells | Existing decision | Policy engine | More prompts for these forms | Engine tests |
| `busybox find`, interpreters, other tools | Existing decision; Landlock | Policy engine, kernel | Any allowed general-purpose program can do what find is refused | Review the allow rules |
| `find … \| xargs rm`, `find … > file` | Judge each command and redirection | Policy engine | Rules that are too broad | Engine tests |
| Wrapper replaced by the agent | Root ownership; sandbox | File system | Any root access | Digest check |
| Wrapper absent or backend unsupported | Refuse | Shell, bloody-find | Lost convenience | Remove it in a test image |
| Backend replaced or upgraded | Ownership and version check | bloody-find | A modified file that root installed | Backend tests |
| Remote arguments not visible locally | Remote check | Remote bloody-find | A remote machine under hostile control | Remote tests in a disposable machine |
| Hostile file names in output | Not controlled | Agent harness | Injection through names | Treat output as data |
| Very large or slow search | Timeout, cgroup | Launcher | Load until the limit | Limit tests |

### Stronger adversary

This is an additional assessment and not a claim about the recommendation. An adversary who controls the agent and
can run one general-purpose program outside a sandbox does not need find. Python, a compiler, an editor or `tar` is
enough. Against that adversary, only isolation helps: a separate account or machine, a sandbox without write access or
credentials, and SSH keys limited by forced commands. The wrapper then only narrows one tool.

## Strategies compared

| Strategy | Robustness | GNU and Bash compatibility | Operation | WSL2 and Debian 13 | Change to the Go engine |
| --- | --- | --- | --- | --- | --- |
| A. Agents write `bloody-find` themselves | Good for commands that name it; plain `find` still prompts | Full | Install and instruct | Both | One allow rule |
| B. Literal rewriting to a fixed path | Good; the engine fixes the program | Full for literal names. Indirect forms keep their old treatment | Install everywhere; log both texts | Both | Moderate: rewriting, function checks, launcher |
| C. A directory with a `find` link first in `PATH` | Weak alone: absolute paths, functions and `PATH` changes avoid it | Covers `env find`, `xargs find` and nested shells | Control of `PATH` in every session | Both | Small, but the engine cannot know that it holds |
| D. Replace `/usr/bin/find` | Broad, and unsafe for the system | Breaks package scripts, and the wrapper's own backend path | Diversion after each upgrade | Both | None |
| E. OS isolation only | Strongest against effects | Full | Profiles for each use; no explanation for the agent | Landlock on both | Launcher work |
| F. Judge literal arguments in Go | Good for literals only | Prompts for every variable and glob | No remote installation | Both | Large: a second grammar |

**Default:** B, introduced through A, with E as reinforcement. C is an optional convenience for indirect forms when the
launcher controls the environment, and must never be the reason a command is allowed. The wrapper ignores its own name
and uses a fixed backend path, so a link called `find` cannot make it call itself. D and F are not recommended.

## Rollout

| Step | Change | Move on when |
| --- | --- | --- |
| 1. Explicit use | Install on one local machine. Allow the absolute path with any arguments. Tell agents to use it | A week without a 126 or 127, and refusals that agents correct themselves |
| 2. Observation | Compute the rewriting and log it, but run the original under the existing decision | The logged rewrites match a manual review, and every skipped form has a known reason |
| 3. Local rewriting | Rewrite and allow on that machine, with a switch that restores the existing decision | Fewer prompts, and no search that should have been refused |
| 4. One remote machine | Install, record the digest, rewrite remote commands | The remote tests pass on that machine |
| 5. Other machines | Repeat step 4 for each | |
| 6. Reinforcement | Apply Landlock and resource limits. Consider literal `bash -c`, `timeout` and `env` | |

Turning off a step returns to prompting, never to unrestricted find.

## Implementation and test plan

### Prerequisites

- Root access to install one file on each machine.
- A policy engine that exposes the syntax tree with source offsets, as `mvdan.cc/sh/v3` does.
- A launcher that controls the command line and environment of the Bash it starts.
- findutils 4.9.0 or 4.10.0 on every machine that takes part.

### Work items

1. `rewriteFind(script) (rewritten, edits, reasons)` in Go: pure, by offset, refusing scripts with the definitions
   listed above. Parse the result again and require that only the edited words differ.
2. An allow decision tied to an edit made by the engine, and not to a text pattern an agent can imitate.
3. The clean Bash launcher for local and remote commands, with one quoting function for the remote string.
4. Mapping of the statuses and messages above to agent output and operator reports.
5. A diagnostic that checks presence, digest, version and a harmless search on each machine.
6. The Landlock launcher, after items 1 to 5 are stable.

### Tests

- Table tests for every row of the rewriting rules, and property tests that rewriting changes only command names.
- Differential tests: run original and rewritten read-only scripts in a disposable image and compare the results.
- A logging stand-in for `/usr/bin/find`, as in [tests/integration.sh](../tests/integration.sh), to prove that only
  the wrapper starts it.
- Remote tests against an SSH server in a disposable machine, with a hostile `.bashrc`, a different login shell, a
  missing wrapper and an unsupported findutils.
- Failure tests: remove the wrapper, change its owner, and make the backend unsuitable. No case may run plain find.

### Verified facts

- The rewriting prototype handles the literal forms listed, and leaves arguments and here-documents unchanged.
- A Bash function can shadow an absolute path, and clean Bash options stop start-up files and imported functions.
- Landlock permits the wrapper's launches and blocks direct execution and writes, with the loader exception.
- The wrapper checks expanded arguments and passes its tests on Debian 13 and on Ubuntu 24.04 under WSL2.

### Hypotheses

- Most agent uses of find are literal commands. Step 2 measures this.
- Agents correct a refused search from the message alone, small models included. Step 1 measures this.
- The added milliseconds do not matter in practice. Loops that start many searches are the case to watch.
- Remote quoting survives login shells other than Bash. Test each shell in use, or require Bash.
- Forced commands work with the engine's other SSH uses, such as `git` over SSH.
- The Landlock ruleset behaves the same under WSL2. Only its ABI version was read there.
