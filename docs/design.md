# Design

## Architecture

```text
argument bytes
  -> UTF-8 check                       cli/main.blood
  -> grammar and policy                policy/
       refuse  -> diagnostic, 125      policy/report.blood
       permit  -> check /usr/bin/find  cli/backend.blood
               -> execve /usr/bin/find with the same arguments
```

| Package | Responsibility | Authority |
| --- | --- | --- |
| `policy` | Classifies tokens, checks the expression, formats diagnostics | None. `caps: []` and functions without `needs`, so the compiler rejects file, process and output calls |
| `bloody_find` (`cli/`) | Reads arguments, filters the environment, checks and starts the backend | `Env`, `Process`, `Stdio`, and the C library through `ffi` |

`launch` in `cli/backend.blood` is the only function that starts a program, and its path is a constant. There
is no option, environment variable or build setting that changes the path or relaxes the policy.

The compiler's capability checks keep the parts separate. They are an aid to review and not a security
boundary, because Blood is pre-alpha and its ownership checker
[accepts some unsafe programs](https://github.com/anomalyco/blood/blob/v0.0.22/.github/SECURITY.md).

## Policy

The policy is an allowlist of tokens. Each primary declares the operand it takes, so an operand is never read as
an action and an action is never skipped as an operand. The whole vector is checked before anything starts,
without regard to short-circuit evaluation.

The root is checked twice. The policy refuses every spelling that is `/` by its text. The command then
compares the device and inode of each start point, or of `.` when none is given, with those of `/`. This finds
symbolic links, `../..`, bind mounts of `/` and a working directory of `/`. A symbolic link to `/` is refused
even without `-H` or `-L`. The path could change between this check and the search; the check prevents mistakes
and is not a security boundary.

The scan has no recursion, so nested parentheses cannot exhaust the wrapper's stack.

## Execution

The wrapper starts `/usr/bin/find` twice for a permitted search, and never for a refused one:

1. `/usr/bin/find --version`, with an empty environment, to identify the backend.
2. The search, through `execve`. The process ID, standard streams, working directory, resource limits and other
   open descriptors stay the same, and no shell or `PATH` lookup is involved.

Find receives its name as `find`, so its messages begin with `find:`.

Blood's `exec_replace` takes text. The alternative that takes raw bytes, `run_raw_inherit`, keeps the wrapper
alive as a parent, and signals sent to the wrapper would then not reach find. The wrapper refuses arguments that
are not valid UTF-8 rather than accept that, convert them lossily or declare its own foreign function.

### Backend identity

Before the version query, the wrapper requires that `/`, `/usr`, `/usr/bin` and `/usr/bin/find` belong to root
and cannot be written by group or others, and that `/usr/bin/find` is a regular file. It then requires the exact
first line that findutils 4.9.0 or 4.10.0 prints.

The version identifies the grammar that the policy was reviewed against. It does not prove that the file is
unmodified. That rests on root's control of the path, which also closes the gap between check and use: only root
could replace the file in between.

A file check alone would accept BusyBox or a findutils version that was not reviewed. A digest fixed at build time would
identify the file exactly, but would need a build for each distribution and would break with each package rebuild.

In a user namespace that does not map root, root's files appear to belong to another user, and the wrapper
returns 126.

### Environment

Find receives the locale variables listed in `cli/environment.blood` and `TZ`, because they change matching and dates. A value
that could name a file, such as `TZ=/path`, is dropped. Everything else is dropped, including `PATH` and `LD_*`.

## Threat model

The wrapper reduces accidental damage by a model that makes mistakes or follows an injected instruction. It
applies only to searches that go through it.

It does not:

- stop a process from running `/usr/bin/find`, another program or an interpreter directly;
- limit which files a search can list, or how long it takes. The root check covers start
  points only: `/usr`, or a link to `/` that `-L` meets during the search, is not refused;
- protect against a changed loader environment, such as `LD_PRELOAD`, or a replaced executable. Both act
  before the wrapper's code runs;
- make the output safe. File names can hold newlines, terminal control sequences or text aimed at a model.
  Use `-print0` between programs;
- replace operating-system isolation.

A copy that an agent can overwrite restricts nothing. For use as a control, a trusted account has to own the
executable and every directory above it. [routing.md](routing.md) covers deployment.

## Trust boundary

The guarantee is: when the wrapper's own code runs as built, a refused vector does not start find, and find
receives a permitted vector unchanged. It depends on:

| Assumption | If it does not hold |
| --- | --- |
| The caller cannot change the executable or its directories | Any program can take its place |
| The caller's environment does not change how the wrapper loads (`LD_PRELOAD`, `LD_LIBRARY_PATH`, `LD_AUDIT`) | Foreign code runs before the policy |
| The kernel, C library and dynamic loader are intact | No user-space check is reliable |
| Root is trusted, and `/usr/bin/find` is the distribution's build | The backend can do anything |
| Blood compiles the policy correctly | A forbidden vector could pass |

The Blood runtime reads some `BLOOD_*` debugging variables in the wrapper process. They do not reach find.

## Adding a findutils version

1. Compare `find/parser.c`, `find/tree.c`, `find/print.c` and `find/util.c` with the last reviewed release. Look
   for new tokens, changed operands, new `-printf` directives and new environment variables.
2. Add or remove tokens in `policy/grammar.blood`, keeping only what every supported version accepts.
3. Add the version to `is_reviewed_version` in `cli/backend.blood`, its messages and tests.
4. Add an image with that version to `scripts/bootstrap.sh` and `tests/integration.sh`.
5. Run the full test suite and add a validation record.

## Tests

| Layer | Location | Subject |
| --- | --- | --- |
| Unit | `policy/*_tests.blood`, `cli/*_tests.blood` | Every token, operand rule, root spelling and diagnostic |
| Property | `policy/fuzz_tests.blood` | Random vectors; widen with `scripts/blood test policy/fuzz_tests.blood --seeds 0:100000` |
| Integration | `tests/integration.sh [SEED [COUNT]]` | The production executable against each findutils version |

The integration tests run in disposable `bwrap` images without a network. There, a script that logs each launch
replaces `/usr/bin/find`. That proves which launches happened without a test hook in the executable. On the host,
strace counts the programs that start.
