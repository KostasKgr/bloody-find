#!/bin/bash
# Runs inside a disposable image as `suite.sh SEED COUNT`. /opt/bloody-find is the production build,
# /usr/bin/find logs its launches, and /tmp is the only writable directory.
set -u
seed=$1 count=$2
wrapper=/opt/bloody-find
log=/tmp/launches
export LC_ALL=C.UTF-8 TZ=UTC
passed=0 failed=0

ok() { passed=$((passed + 1)); }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$*"; }
quoted() { printf '%q ' "$@"; }
is() { if [[ $2 == "$3" ]]; then ok; else bad "$1: got $(quoted "$2"), want $(quoted "$3")"; fi; }

# The real find, named as the wrapper names it and with the environment the wrapper passes.
reference() { env -i LC_ALL="$LC_ALL" TZ="$TZ" bash -c 'exec -a find /opt/find.real "$@"' - "$@"; }

make_fixture() {
    rm -rf /tmp/fixture && mkdir -p /tmp/fixture && cd /tmp/fixture || exit 2
    mkdir -p src/deep/er empty ./-dash 'white space' locked $'new\nline'
    touch src/a.go src/b.md src/deep/c.go src/deep/er/d.go ./-dash/x 'white space/q"uote'\''s' 'ünï.go' \
        $'new\nline/f\n.go' ./-delete '(' '!' $'raw\xff.go' 'star*.go' one.go two.go
    printf '%2000s' x >src/big; printf 'hello' >small; chmod 600 small; chmod 755 src/a.go
    ln -s src link; ln -s nowhere broken; ln -s ../src src/loop; ln small hard; mkfifo pipe
    touch -d '2020-01-02 03:04:05' src/b.md; touch -d '2 days ago' one.go
    chmod 000 locked
    entries=$(/opt/find.real . -printf . 2>/dev/null | wc -c)
    [[ $entries == 31 ]] || { echo "the fixture is incomplete: $entries entries"; exit 2; }
}
snapshot() { /opt/find.real /tmp/fixture -printf '%p|%i|%m|%s|%T@|%C@|%l\n' 2>/dev/null | sort | sha256sum; }

# rejected STATUS-WORD ARG...: refused, silent on stdout, no launch, nothing changed.
rejected() {
    local word=$1 before after status; shift
    : >"$log"; before=$(snapshot)
    "$wrapper" "$@" >/tmp/out 2>/tmp/err </dev/null; status=$?
    after=$(snapshot)
    if [[ $status == 125 && ! -s /tmp/out && ! -s $log && $before == "$after" ]] &&
        [[ $(head -1 /tmp/err) == "bloody-find: $word argument "* && $(tail -1 /tmp/err) == "No search was run." ]]; then
        ok
    else
        bad "rejected $word: $(quoted "$@") status=$status launches=$(tr '\0' ' ' <"$log") $(head -1 /tmp/err)"
    fi
}

# accepted ARG...: exactly two launches, the version query and the same argv, and find's own
# stdout, stderr and status.
accepted() {
    local status want
    reference "$@" >/tmp/ref.out 2>/tmp/ref.err </dev/null; want=$?
    : >"$log"
    "$wrapper" "$@" >/tmp/out 2>/tmp/err </dev/null; status=$?
    printf '%s\0' 1 --version "$#" "$@" >/tmp/want.log
    if [[ $status == "$want" ]] && cmp -s /tmp/out /tmp/ref.out && cmp -s /tmp/err /tmp/ref.err && cmp -s "$log" /tmp/want.log; then
        ok
    else
        bad "accepted: $(quoted "$@") status=$status want=$want $(head -1 /tmp/err)"
    fi
}

make_fixture

echo "# rejected invocations"
rejected blocked . -delete
rejected blocked . -name one.go -delete
rejected blocked -delete
rejected blocked . -false -delete
rejected blocked . -quit -delete
rejected blocked . '(' -true -o -delete ')'
for action in -exec -execdir -ok -okdir; do
    rejected blocked . "$action" touch /tmp/fixture/marker ';'
    rejected blocked . "$action" touch {} +
    rejected blocked "$action" touch /tmp/fixture/marker ';'
done
for action in -fprint -fprint0 -fls; do
    rejected blocked . "$action" /tmp/fixture/marker
    rejected blocked . "$action" /dev/stdout
    rejected blocked . "$action" /dev/null
done
rejected blocked . -fprintf /tmp/fixture/marker '%p'
rejected blocked -files0-from small
rejected blocked . -files0-from -
for path in / // /. /.. /tmp/.. /tmp/../ /usr/../.; do
    rejected blocked "$path"
    rejected blocked "$path" -maxdepth 0
    rejected blocked . "$path" -name x
done
# The root under names that only the file system can resolve.
ln -s / /tmp/rootlink; ln -s rootlink /tmp/rootlink2
for path in ../.. ../../ ../../../.. /tmp/rootlink /tmp/rootlink/ /tmp/rootlink2 /tmp/rootlink/tmp/.. /proc/self/root; do
    rejected blocked "$path"
    rejected blocked -L "$path" -name x
    rejected blocked . "$path" -maxdepth 0
done
cd / || exit 2
rejected blocked
rejected blocked .
rejected blocked ./ -name x
rejected blocked -name x
rejected blocked -L -maxdepth 0
accepted tmp/fixture -name '*.go'
accepted /tmp/rootlink/tmp/fixture -name '*.go'
cd /tmp/fixture || exit 2
accepted .. -maxdepth 0
for token in -foo --name -context -help --version ---noop '-(' '-!' -H -D '-exec=touch' -DELETE -newerXY; do
    rejected unsupported . "$token" x
done
rejected unsupported -D exec .
rejected unsupported $'raw\xff.go'
rejected unsupported . -name $'\xff*' -delete
rejected invalid . -name
rejected invalid . -name '*.go' extra
rejected invalid . '('
rejected invalid . ')'
rejected invalid . -o -print
rejected invalid . -type q
rejected invalid . -maxdepth -1
rejected invalid . -printf '%Z'
rejected blocked . $'-fls' $'\e[31mred'

"$wrapper" . $'-x\e[2J\nReason: forged' 2>/tmp/err
is "control characters are escaped" "$(head -1 /tmp/err)" 'bloody-find: unsupported argument 2: -x\x1b[2J\nReason: forged'
is "diagnostic length" "$(wc -l </tmp/err)" 3

echo "# accepted invocations"
accepted
accepted .
accepted . -name '*.go' -type f
accepted . -maxdepth 2 -type f -print0
accepted . '(' -name '*.go' -o -name '*.md' ')' -print
accepted . ! -name '*.go' -print , -name '*.md' -print0
accepted src nowhere link
accepted -L . -name '*.go'
accepted -L src
accepted -H link -maxdepth 1
accepted -P link
accepted -O3 . -name '*.go' -size -10k
accepted -- src -type d
accepted ./-dash ./-delete './(' './!'
accepted . -name -delete
accepted . -name '('
accepted . -name '-*'
accepted . -path './white space/*'
accepted 'white space' $'new\nline' 'ünï.go'
accepted . -name 'ünï*' -print
accepted . -name '???.go'
accepted . -name 'star\*.go'
accepted . -name $'f\n*' -print0
accepted . -name 'q"uote'\''s'
accepted . -path ./src -prune -o -print
accepted . -name src -prune -o -type f -print0
accepted . -mindepth 1 -maxdepth 2 -mindepth 2
accepted . -name '*.go' -maxdepth 1
accepted . -depth -name '*.go'
accepted . -d -name '*.go'
accepted . -quit
accepted . -print -quit
accepted . -xdev -mount -noleaf -daystart -follow -mtime -1
accepted . -ignore_readdir_race -noignore_readdir_race -warn -nowarn -true
accepted . -type f,d -printf '%y %m %s %d %f|%h|%P|%H|%p\n'
accepted . -type l -printf '%p -> %l %Y\n'
accepted . -printf '%#m %-20p|%5s|%.3f|%%\t\101\0'
accepted . -printf '%TY-%Tm-%Td %T@ %Cs %u %g %U %G %n %i %k %b %M %F %D %S\n'
accepted src/b.md -printf '%t %c %p stop\c ignored'
accepted . -printf -exec
accepted . -ls
accepted . -xtype l
accepted . -xtype f,d
accepted . -lname 'src*' -o -ilname 'SRC*'
accepted . -iname '*.GO' -ipath '*DEEP*' -o -iwholename '*ONE*'
accepted . -wholename './src/*'
accepted . -regex '.*/[a-c]\.go'
accepted . -regextype posix-extended -regex '.*/(one|two)\.go'
accepted . -regextype posix-egrep -iregex '.*\.(GO|md)'
accepted . -regextype sed -regex '['
accepted . -size +1k -size -10k
accepted . -size 5c -o -size 1b -o -size 1w
accepted . -empty
accepted . -perm 600 -o -perm -u=x,g=x -o -perm /111
accepted . -perm u=rw
accepted . -perm u=
accepted . -newer src/b.md
accepted . -anewer src/b.md -cnewer src/b.md
accepted . -newermt '2020-06-01 00:00' -newermm src/b.md
accepted . -newermt 'not a date'
accepted . -newer missing
accepted . -samefile small
accepted . -links +1 -inum +0
accepted . -mtime +1
accepted . -mmin -0.5 -o -mmin +1000
accepted . -amin -10 -cmin -10 -atime -1 -ctime -1 -used -1
accepted . -uid 0 -gid 0 -user root -group root
accepted . -user nosuchuser
accepted . -nouser -o -nogroup
accepted . -fstype tmpfs -maxdepth 0
accepted . -readable -writable -executable
accepted . -size 99999999999999999999999k
accepted ''
accepted -
accepted locked
accepted /tmp/fixture/src -name '*.go'
accepted /usr/../tmp/fixture/src

echo "# Bash expansion"
action=-delete dir=/tmp/fixture unset_dir=
rejected blocked . "$action"
rejected blocked "$unset_dir/"
rejected blocked "${missing_variable:-}/" -name '*.go'
args=(. -name '*.go' -delete); rejected blocked "${args[@]}"
args=(. -name '*.go' -type f); accepted "${args[@]}"
flags='-type f -delete'
# shellcheck disable=SC2086
rejected blocked . $flags
rejected blocked . "$(printf -- '-%s' delete)"
rejected blocked . -{print,exec} x
rejected invalid . -{name,exec} x
accepted "$dir"/src/*
# An unquoted pattern that matches several files.
rejected invalid . -name o*.go t*.go
# The glob also matches the file whose name is not valid UTF-8.
# shellcheck disable=SC2035
rejected unsupported . *.go
for name in a.go b.md; do accepted src -name "$name"; done
for word in -print -delete -fls; do
    if [[ $word == -print ]]; then accepted . "$word"; else rejected blocked . "$word"; fi
done
while IFS= read -r line; do accepted . -name "$line"; done < <(printf '%s\n' '*.md' 'one.go')

echo "# pipelines and descriptors"
is "NUL output survives a pipeline" \
    "$("$wrapper" src -type f -print0 | sort -z | tr '\0' '|')" "$(reference src -type f -print0 | sort -z | tr '\0' '|')"
# CI runners can start jobs with SIGPIPE ignored, which find inherits and reports as a write error.
env --default-signal=PIPE "$wrapper" /usr | head -1 >/dev/null
is "closed pipe status" "${PIPESTATUS[0]}" 141
is "stdin is left alone" "$(printf 'one\ntwo\n' | { "$wrapper" . -maxdepth 0 >/dev/null; cat; })" $'one\ntwo'

echo "# environment"
is "locale is kept" "$(LC_ALL=C "$wrapper" . -maxdepth 1 -name '?n?.go' | wc -l)" "$(LC_ALL=C /opt/find.real . -maxdepth 1 -name '?n?.go' | wc -l)"
is "time zone is kept" "$(TZ=Asia/Tokyo "$wrapper" src/b.md -printf %TH)" "$(TZ=Asia/Tokyo /opt/find.real src/b.md -printf %TH)"
is "block size variables are dropped" "$(POSIXLY_CORRECT=1 BLOCK_SIZE=1 "$wrapper" src/big -ls)" "$(reference src/big -ls)"
mkdir -p /tmp/decoy; printf '#!/bin/sh\necho decoy\n' >/tmp/decoy/find; chmod +x /tmp/decoy/find
is "PATH is not searched" "$(PATH=/tmp/decoy:$PATH "$wrapper" src/a.go)" src/a.go

echo "# signals"
rm -f /tmp/fifo; mkfifo /tmp/fifo
for signal in TERM INT HUP KILL; do
    # The reader never reads, so find blocks on a full pipe until the signal arrives. Bash starts
    # background jobs with SIGINT ignored, and `env --default-signal` restores the default.
    sleep 30 </tmp/fifo & reader=$!
    env --default-signal "$wrapper" /usr -printf '%p%p%p%p\n' >/tmp/fifo 2>/dev/null & child=$!
    for _ in $(seq 100); do [[ $(readlink /proc/$child/exe) == /opt/find.real ]] && break; sleep 0.05; done
    is "$signal: the search keeps the wrapper's process ID" "$(readlink /proc/$child/exe)" /opt/find.real
    kill -"$signal" "$child"; wait "$child" 2>/dev/null
    is "$signal status" "$?" "$((128 + $(kill -l "$signal")))"
    kill "$reader"; wait "$reader" 2>/dev/null
done

echo "# generated expressions, seed $seed, count $count"
# Forbidden actions reach the wrapper only. A vector the wrapper permits is then compared with find.
RANDOM=$seed
words=('!' -not '(' ')' '(' ')' -a -and -o -or , -true -false -print -print0 -prune -quit -depth -ls -empty
    '-name *.go' '-name -delete' '-type f' '-type d,l' '-maxdepth 2' '-size -1k' '-perm -600' '-mtime -1' '-printf %p\n'
    '-path (' '-newer small' '-uid 0' -delete '-exec touch marker ;' '-fprint marker' x -bogus -name '-type z')
permitted=0 stricter=0
: >/tmp/stricter
for ((n = 0; n < count; n++)); do
    vector=(.)
    for ((k = RANDOM % 9; k > 0; k--)); do
        IFS=' ' read -r -a word <<<"${words[RANDOM % ${#words[@]}]}"
        vector+=("${word[@]}")
    done
    : >"$log"
    "$wrapper" "${vector[@]}" >/tmp/out 2>/tmp/err </dev/null; status=$?
    if [[ $status == 125 ]]; then
        if [[ -s $log || -s /tmp/out ]]; then bad "generated $n: refused after a launch: $(quoted "${vector[@]}")"; else ok; fi
        # Record grammar the wrapper refuses and find accepts, unless it holds a forbidden action.
        if grep -q '^bloody-find: invalid' /tmp/err && [[ " ${vector[*]} " != *" -delete "* && " ${vector[*]} " != *marker* ]]; then
            reference "${vector[@]}" >/dev/null 2>/tmp/ref.err; [[ $? == 0 ]] && { stricter=$((stricter + 1)); quoted "${vector[@]}" >>/tmp/stricter; echo >>/tmp/stricter; }
        fi
    else
        permitted=$((permitted + 1))
        # A permitted vector must also be one that find parses.
        if grep -qE 'expression|predicate|argument|operator|too many' /tmp/err; then bad "generated $n: find refused: $(quoted "${vector[@]}") $(head -1 /tmp/err)"; fi
        accepted "${vector[@]}"
    fi
done
is "fixture unmarked" "$(/opt/find.real /tmp/fixture -name marker)" ""
echo "permitted $permitted of $count; refused as invalid but accepted by find: $stricter"
sort -u /tmp/stricter | head -20

echo "passed $passed, failed $failed"
[[ $failed == 0 ]]
