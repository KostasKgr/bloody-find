# Supported syntax

The syntax is the subset common to GNU findutils 4.9.0 and 4.10.0 that reads and prints. The authoritative list
is `role_of` in [policy/grammar.blood](../policy/grammar.blood). For the meaning of each item, see the
[findutils manual](https://www.gnu.org/software/findutils/manual/).

An argument vector has three parts, in this order: leading options, start points, expression.

## Leading options

`-H`, `-L`, `-P`, `-O0` to `-O3`, and `--` to end them.

## Start points

Every argument up to the first that begins with `-` and has more characters, or is `(` or `!`. Without one, find
searches the current directory.

A start point is blocked when its text resolves to `/`: `/`, `//`, `/.`, `/..`, `/usr/..` and similar. It is
also blocked when it is the same directory as `/` in the file system: a symbolic link to `/`, `../..` that climbs
to it, or `.`, given or implied, when the working directory is `/`. A depth limit does not lift the block.

## Expression

| Group | Tokens |
| --- | --- |
| Operators | `(` `)` `!` `-not` `-a` `-and` `-o` `-or` `,` and implicit AND |
| Options | `-d` `-daystart` `-depth` `-follow` `-ignore_readdir_race` `-maxdepth` `-mindepth` `-mount` `-noignore_readdir_race` `-noleaf` `-nowarn` `-regextype` `-warn` `-xdev` |
| Name and path | `-name` `-iname` `-path` `-ipath` `-wholename` `-iwholename` `-regex` `-iregex` `-lname` `-ilname` |
| Type and size | `-type` `-xtype` `-size` `-empty` |
| Time | `-amin` `-atime` `-cmin` `-ctime` `-mmin` `-mtime` `-used` `-anewer` `-cnewer` `-newer` `-newerXY` |
| Ownership and access | `-user` `-group` `-uid` `-gid` `-nouser` `-nogroup` `-perm` `-readable` `-writable` `-executable` |
| Identity | `-inum` `-links` `-samefile` `-fstype` |
| Constants | `-true` `-false` |
| Actions | `-print` `-print0` `-printf` `-ls` `-prune` `-quit` |

`-L`, `-H` and `-follow` let a search leave the start point through symbolic links. The reference-file tests
(`-newer`, `-samefile` and similar) read the metadata of the file they name. Both are permitted because the
wrapper does not limit which files are read.

`-regex` with a costly pattern, or a search of a large tree, can use much time. The wrapper sets no resource
limits.

## Blocked capabilities

| Capability | Tokens |
| --- | --- |
| Running programs | `-exec` `-execdir` `-ok` `-okdir` |
| Deleting files | `-delete` |
| Writing to a file, including `/dev/stdout` and `/dev/null` | `-fprint` `-fprint0` `-fprintf` `-fls` |
| Reading start points from a file | `-files0-from` |

These are refused wherever they are expression tokens, even if find would never evaluate them.

## Unsupported syntax

Anything else, including `-D`, `-context`, `-help` and `-version` in an expression, optimization levels above 3,
and names that a later findutils release adds.

## Refusals and exit status

| Exit status | Meaning |
| --- | --- |
| 0, 1 | GNU find's own status |
| 125 | The arguments were refused |
| 126 | `/usr/bin/find` is unsuitable or could not be started |
| 127 | `/usr/bin/find` does not exist |

A refused argument produces three lines on standard error: the class (`blocked`, `unsupported` or `invalid`) with the
argument's position and text, the reason, and `No search was run.` Bytes outside printable ASCII are escaped.

A permitted search replaces the wrapper process with find, so output, exit status and signals are find's.

## Differences from GNU find

- Arguments that are not valid UTF-8 are refused. Files with such names are still found and printed.
- Only the locale variables and `TZ` are passed on. `POSIXLY_CORRECT`, `BLOCK_SIZE` and the rest have no effect.
- `--help` and `--version`, given alone, describe the wrapper.
- Each search also runs `/usr/bin/find --version`, which adds a few milliseconds.

## Stricter than GNU find

| Input | GNU find | bloody-find |
| --- | --- | --- |
| `)` or `,` as the first argument after the options | A file name | Invalid; use `./)` |
| `-(` `-)` `-!` `-,` | Operators | Unsupported |
| Time values such as `1e3`, `0x1` or `inf` | Accepted | Invalid; use decimal numbers |
| `-perm =644` | Accepted | Invalid; use `644` |
| Unknown `-printf` directives and escapes | A warning | Invalid |
| `-printf %Z` | An error without SELinux | Invalid |
| Arguments that are not valid UTF-8 | Accepted | Unsupported |

The wrapper does not check names, dates, regular expressions or the clauses of a symbolic mode. Find reports
errors in those itself.
