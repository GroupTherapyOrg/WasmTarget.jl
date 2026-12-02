#!/usr/bin/env bash
# The landing check (dev/ship.sh runs it on every commit it lands): WasmTarget loads, so every
# construction checks itself at load; the ratchet passes (its exit status decides); the test files of
# ported code the climb's lander hands it pass (test/src_tests.jl over WT_SRC_SET: the move's own, the
# files the last score did not run green and its window of the rest, below); and TLC checks every model the change touches, each
# Broken instance required to break its claim (dev/formal/run_tlc.sh). D14's band: a 60-s target,
# red past D14_RED (240 s), or past D14_RED_HARNESS (300 s) for a check whose ratchet ran the L228 behaviour harness
# (Dale 2026-11-14, the lead's numbers; below). CHECK_BASE names the commit the change is measured from (default origin/wt2).
# Its exit status is its verdict, the one channel dev/ship.sh reads (never a printed line: the tree's own tests print
# into this script's output, and a test can print any line, round 6 R6-2, R6-7): 0 green, 1 a red of the tree's own,
# 2 refused outside a landing, 10 red on D14's band, 11 past the hard limit, 12 the line stop, 13 a hold, 14 red on test
# files alone (the ratchet and everything before it green: the lander reads which, R3), 15 a test process void (its
# canary or exit status: the lander locates it as R3 does, spec v17 Z3). Beside it,
# .wtd/check-path.out holds the critical path's seconds once they are read (D14's input, as reported by the stages).
set -uo pipefail
cd "$(dirname "$0")/.."
# a check runs only inside a landing (dev/ship.sh sets CHECK_LANDING under the landing lock): with one
# check at a time on the machine, a check outside a landing took the slot between a landing's per-commit
# checks and held three ships behind it (march-monitor-a, 2026-10-28 21:45); to try a change before
# shipping, run its test file at background QoS (taskpolicy -b) with a hard limit
[ "${CHECK_LANDING:-}" = 1 ] || { echo "check: REFUSED — dev/check.sh runs only inside dev/ship.sh, which holds the landing lock; to try a change, run its test file under taskpolicy -b with a hard limit"; exit 2; }
# a line stop: while the common dir's wt-line-stop exists, holding one lane's name, every other lane's check
# refuses at once, so a base that reds every check spends no landing on a certain red, and the named lane
# lands the stop's own fix. check.sh runs from the scratch rebased onto origin/wt2, so a stop binds every
# lane's ship as soon as this lands, whatever autoship.sh its loop runs (a stop by message leaked six loops
# into four certain D14 reds, march-corrector 2026-10-29 13:20)
# The stop is read again as the check's last step, before it answers green: a check already running when the stop
# was set passed and pushed under it, a hand edit landing in the named lane's file (5a89f571 at 14:53:30, a minute
# into a stop naming wt3-skeleton; march-corrector 2026-10-29 14:55)
stop="$(git rev-parse --path-format=absolute --git-common-dir)/wt-line-stop"
line_stop() {
  if [ -f "$stop" ] && [ "$(head -1 "$stop")" != "$(basename "${WT_DEPOT_DIR:-$(pwd)}")" ]; then
    echo "check: REFUSED — line stop: only $(head -1 "$stop") lands until $stop is removed"; exit 12
  fi
  # a hold the lead writes while this lane's landing queues or checks stops it here, as the line stop does: dev/ship.sh
  # reads the common dir's wt-held only at its start, and 24201341 landed from a lane held while it checked
  # (march-monitor-a, 13:45)
  if grep -qxF "$(basename "${WT_DEPOT_DIR:-$(pwd)}")" "$(dirname "$stop")/wt-held" 2>/dev/null; then
    echo "check: REFUSED — this lane is held ($(dirname "$stop")/wt-held names it); the lead lifts it"; exit 13
  fi
}
line_stop
# dev/ship.sh --admissible asks only this far: the line stop and the hold, before a landing stops anything
[ "${CHECK_ADMISSIBLE:-}" = 1 ] && exit 0
mkdir -p .wtd; rm -f .wtd/check-path.out .wtd/check-split.out   # this check's own, never an earlier check's in the same tree
# the depot of the lane being checked: dev/ship.sh checks in a scratch worktree of the lane and
# names the lane in WT_DEPOT_DIR, so its compiled images are the lane's, never a cold depot
. dev/depot.sh; wt_depot_export "${WT_DEPOT_DIR:-$(pwd)}"
# D31: the machine is shared (Dale's own jobs run beside the lanes) and has 4 performance cores; one
# check runs at a time across every lane, its five processes (the ratchet and four shards of the src
# tests) on the performance cores, while every other Julia runs at background QoS on the efficiency
# cores (audit #53, A53E1: two checks at once spilled onto efficiency cores at half speed). One check at a
# time is the landing lock's: a check runs only under it (CHECK_LANDING, above), so it waits on nothing else.
# A separate check slot that anything could take was a second gate on the same thing, and an ad-hoc run
# holding it stalled a landing's check and nine ships behind it for five minutes (2026-10-29 10:01).
export JULIA_NUM_THREADS=1 JULIA_NUM_PRECOMPILE_TASKS=2
# the landing compiles no case of the dart corpus, only proving the native answers a change adds or edits; the
# whole corpus runs beside the landings on wt2's head (dev/corpus.sh, test/src/dart_tests.jl)
export WT_LANDING_CORE=1
mkdir -p .wtd; s0=$(date +%s)
base=${CHECK_BASE:-origin/wt2}
# the message checks need only git, so they run before the plant, the load and the ratchet: a commit with no
# trailer git reads is refused in seconds, never after a full check (audit 95, A95S4)
# D19: dev/CHARTER.md changes only with Dale's say-so, which the commit names in its trailer
# `Charter-change: <clauses> — Dale <YYYY-MM-DD>: "<his words>"`; the audit reads each claim
# against the conversation (a stopgap: no program can verify Dale's words)
for c in $(git rev-list "$(git merge-base "$base" HEAD)..HEAD" -- dev/CHARTER.md); do
  git log -1 --format=%B "$c" | grep -qE '^Charter-change: .*Dale [0-9]{4}-[0-9]{2}-[0-9]{2}: ".+"' ||
    { echo "check: $(git log -1 --format='%h %s' "$c" | cut -c1-80) changes dev/CHARTER.md with no Charter-change trailer quoting Dale (D19)"; exit 1; }
done
# every commit landing names its clause in a trailer git reads: dev/hooks/commit-msg asks the same, but a hook lives
# only in a client, and three commits made before its copy was installed landed with no Charter trailer (24201341,
# c371e764, 4b892d06; audit 94, A94E2). precedent(git: git-interpret-trailers(1) --parse)
for c in $(git rev-list "$(git merge-base "$base" HEAD)..HEAD"); do
  git log -1 --format=%B "$c" | git interpret-trailers --parse | grep -qE '^Charter: C[0-9]+' ||
    { echo "check: $(git log -1 --format='%h %s' "$c" | cut -c1-80) has no Charter trailer git reads (the Charter line belongs in the last paragraph, beside Co-Authored-By; dev/CHARTER.md rule 3)"; exit 1; }
done
# the ladder's memory (dev/MARCH.md 1.Q): every smoke case PASS in the base's test/ladder.tsv (the march tip's last record)
# is PASS in HEAD's, or this head is red naming each case; a case HEAD's record drops counts unless a commit of the range
# names it by L227's `Removes-test:` line. Read from git, both records and the range's messages, before any package
# loads (test/ladder.jl needs Base alone). A base with no record has no memory yet; a record that does not read is red
git show "$base:test/ladder.tsv" > .wtd/ladder.base 2>/dev/null || : > .wtd/ladder.base
git show "HEAD:test/ladder.tsv" > .wtd/ladder.head 2>/dev/null || : > .wtd/ladder.head
git log --format=%B "$(git merge-base "$base" HEAD)..HEAD" > .wtd/ladder.msgs
julia --startup-file=no test/ladder.jl check .wtd/ladder.base .wtd/ladder.head .wtd/ladder.msgs > .wtd/ladder.out 2>&1 ||
  { echo "check: RED — the ladder's memory (dev/MARCH.md 1.Q, test/ladder.jl):"; head -40 .wtd/ladder.out; exit 1; }
# the test files this landing runs (the landing-check ruling, R1-R3, R6): the set the climb's lander computed from
# origin's code and records before the check (dev/climb/measure.py src_set) and handed through dev/ship.sh to the door's
# land job (dev/climb/door.py landing), which gives it to this check in its run directory, a file Dale's uid writes and
# this check's user reads alone: so no candidate's process writes it. A set this check's own user can write, a set
# made for another commit than this HEAD, or none, is refused before any test runs (D9: never every file by default)
set_ok() {
  [ -n "${WT_SRC_SET:-}" ] && [ -f "$WT_SRC_SET" ] && [ -s "$WT_SRC_SET" ] ||
    { echo "check: RED — no test set handed by the climb's lander (WT_SRC_SET, the door's run directory): a landing runs the set the lander chose"; return 1; }
  [ -w "$WT_SRC_SET" ] &&
    { echo "check: RED — the test set $WT_SRC_SET is writable by this check's user: a set comes only from the door's run directory"; return 1; }
  [ "$(sed -n 's/^# head \([0-9a-f]\{40\}\)$/\1/p' "$WT_SRC_SET" | head -1)" = "$(git rev-parse HEAD)" ] ||
    { echo "check: RED — the test set $WT_SRC_SET was made for another commit than this HEAD ($(git rev-parse --short HEAD))"; return 1; }
  return 0
}
set_ok || exit 1
# a set the lander handed that names no file is a valid set (a change whose own files are none, its share none: a
# change to the harness's inputs, whose ratchet alone passes the target, 5a0644e9): no shard runs and the shard stage
# is green, said so; distinct from no set handed (set_ok, refused above) and from a shard handed files that recorded
# nothing (void, dev/src_verdict.sh). 2026-11-15 02:20:43Z: five shards given an empty set wrote no records, read void,
# and dropped a model commit as its own
set_n=$(grep -v '^#' "$WT_SRC_SET" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')
echo "check: the lander's test set: $set_n of $(git ls-files 'test/src/*.jl' | wc -l | tr -d ' ') test files"
[ "$set_n" -gt 0 ] || echo "check: the lander's set is empty: no test file runs (the load, the ratchet and TLC do)"
rm -f .wtd/src_records.* .wtd/src_start.* .wtd/src_warm2.*
# the ratchet and the tests of ported code run side by side (two processes, one thread each): the
# landing-lock holder's re-check is the loop's one serial step, so its wall is the slower of the two
# a dependency the project names but the (gitignored) Manifest lacks is resolved first, once: a
# change adding a [deps] entry (Binaryen_jll for the opt phase) would otherwise fail every lane's load
missing_deps=$(sed -n '/^\[deps\]/,/^\[/p' Project.toml | sed -nE 's/^([A-Za-z0-9_]+) *=.*/\1/p' |
  while read -r d; do grep -q "^\[\[deps\.$d\]\]" Manifest.toml 2>/dev/null || echo "$d"; done)
if [ -n "$missing_deps" ]; then
  echo "check: resolving the Manifest for $(echo $missing_deps | tr '\n' ' ')"
  julia --project=. --startup-file=no -e 'using Pkg; Pkg.resolve(); Pkg.instantiate()' > .wtd/resolve.out 2>&1 ||
    { echo "check: the Manifest does not resolve"; tail -20 .wtd/resolve.out; exit 1; }
  # a new dependency's own image is built here, once per lane, outside the judged load stage: the in-repo
  # lib/WasmInterpreter (87b1bcc6) builds about 80 CPU-s of Compiler code, which would turn each lane's first
  # landing after it red on D14 for a cost the lane's change did not add
  # it runs only when the lane's Manifest lacks the dependency (its first check after the dependency lands); a
  # later change to that dependency's source rebuilds inside the judged load stage, as WasmTarget's own does.
  # Its cost is printed, unjudged, so the audit sees each one (march-monitor-a, 11:08)
  WT_NEW_DEPS="$missing_deps" /usr/bin/time -o .wtd/newdeps.time julia --project=. --startup-file=no -e 'using Pkg; Pkg.precompile(split(ENV["WT_NEW_DEPS"]))' >> .wtd/resolve.out 2>&1 ||
    { echo "check: a new dependency does not precompile"; tail -20 .wtd/resolve.out; exit 1; }
  # a few CPU-s is Pkg finding the image already built (a no-op), which is no build to count
  c=$(awk '{ printf "%d", $3 + $5 }' .wtd/newdeps.time)
  [ "$c" -ge 5 ] && echo "check: built the image of new dependency $(echo $missing_deps | tr '\n' ' ')unjudged, $c CPU-s"
fi
# an in-repo dependency (lib/<name>, a path source) this change leaves untouched is built here too, unjudged: a
# lane whose Manifest already named lib/WasmInterpreter still built its image inside the judged load the first
# time its depot met it (31 CPU-s, wt3-codegen, 11:36). A change that edits lib/<name> pays its rebuild inside
# the judged load, as WasmTarget's own does; each unjudged build prints its cost for the audit
# test/DartCorpus, the dart tests' corpus image, is one more: loaded through LOAD_PATH by test/DartCorpus/load.jl, its
# image built from test/smoke_corpus.jl and the package, so a change leaving those untouched builds it here (once per
# corpus content, into the common dir's shared depot) and one that edits them pays the build inside the judged load
unjudged_build() {   # <name> <paths the image is built from> -- <command>
  local name=$1; shift; local paths=(); while [ "$1" != -- ]; do paths+=("$1"); shift; done; shift
  git diff --quiet "${CHECK_BASE:-HEAD~1}" HEAD -- "${paths[@]}" 2>/dev/null || return 0
  /usr/bin/time -o ".wtd/dep.$name.time" "$@" >> .wtd/resolve.out 2>&1 ||
    { echo "check: $name does not precompile"; tail -20 .wtd/resolve.out; exit 1; }
  c=$(awk '{ printf "%d", $3 + $5 }' ".wtd/dep.$name.time")
  [ "$c" -ge 5 ] && echo "check: built the image of in-repo dependency $name unjudged, $c CPU-s"
  return 0
}
for d in lib/*/; do
  name=$(basename "$d"); grep -qE "^$name *=" Project.toml || continue
  unjudged_build "$name" "$d" -- julia --project=. --startup-file=no -e "using Pkg; Pkg.precompile(\"$name\")"
done
unjudged_build DartCorpus test/smoke_corpus.jl test/DartCorpus -- julia --project=. --startup-file=no test/DartCorpus/load.jl
# dev/SkeletonImage (dev/SkeletonImage/src/SkeletonImage.jl), the generator's image the ratchet's L210 loads (dev/skeleton.jl and its reader's compiled
# code): one more, a change leaving dev/skeleton.jl and the package untouched building it here
unjudged_build SkeletonImage dev/skeleton.jl dev/SkeletonImage -- julia --project=. --startup-file=no -e 'push!(LOAD_PATH, joinpath(pwd(), "dev", "SkeletonImage")); using SkeletonImage'
# a change to WasmTarget's source pays its precompile inside the judged load, every attempt: the depot's
# WasmTarget images go first, so a retry of the same tree in the same scratch path cannot load the image its red
# attempt built and read "load 0" (779986b2 landed a change to src/ on "120 s (load 0 ...)", its precompile
# cached by the stale loop's earlier attempt, march-monitor-a 12:46). Its dependencies' images stay. The depot is the
# lane's own and one check runs at a time under the landing lock, so no other process is loading these images; every
# file the image tracks (each include, include_dependency) is under src/, and Manifest.toml is not in git
if ! git diff --quiet "$base" HEAD -- src Project.toml 2>/dev/null; then
  rm -rf "${JULIA_DEPOT_PATH%%:*}"/compiled/v*/WasmTarget
fi
# the shared checkout of Julia's sources the pinned anchors read (~/.cache/wasmtarget/julia) holds every unit this
# tree's JULIA_FILES names before WasmTarget loads: a tree on an older base running its own older dev/fetch_julia.sh
# rewrites the shared sparse list without the newer units, and every lane's load then fails check_quarantine_pinned
# ("WasmTarget does not load"; src/support stripped at 17:14Z, after 686966ac cited it). This tree's script only grows
# the list and, at the pinned commit, only re-reads the tree, with no fetch (unjudged, a second or two)
# (a climb landing's check runs as a build user, which reads the pins dev/ship.sh fetched first with origin's copy:
# WT_PINS_READY, dev/climb/door.py)
[ -n "${WT_PINS_READY:-}" ] || bash dev/fetch_julia.sh > .wtd/fetch_julia.out 2>&1 || { echo "check: the julia checkout cannot be made"; tail -5 .wtd/fetch_julia.out; exit 1; }
# five shards, not six (2026-11-10, timing-report E): a landing's check, fenced, on AC, twice at six and once at five on
# each shape: a change outside src/ 119 and 120 s against 118; a change to src/ paying its image 136 and 136 against
# 133; the wall 133-148 s against 125-142; the work 6,707-6,912 G against 5,981-6,171 (one first compile fewer); each
# shard's efficiency-core seconds 43-45 against 25-30
SHARDS=5
# the shards this check runs: SHARDS, or none when the lander's set names no file (set_n, above); set here, once SHARDS is
# (2026-11-15 02:36:41Z: read above SHARDS's line, `set -u` ended the check before any stage)
RUN_SHARDS=$SHARDS; [ "$set_n" -gt 0 ] || RUN_SHARDS=0
# its loops count with bash's own arithmetic: macOS's `seq 1 0` counts down (1 0), and two shards ran on an empty set
# D14's band (dev/LEDGER.md D14): red past 120 s, raised by Dale's word on 2026-11-01 to 160 then 140 s with the shards'
# count; on 2026-11-14 Dale gave the lead the band ("just widen the 140s benchmark as needed but be reasonable ... you make
# the decsions now, not me"), and the lead set two red lines and kept the lander's packing where it was; on 2026-11-30
# the lead raised D14_RED from 180 to 240 s when test/src/string_ops.jl alone predicted 203 s, so no edit of it could land:
#   D14_RED          a check whose ratchet runs no L228 behaviour harness is red past it;
#   D14_RED_HARNESS  a check whose ratchet ran the harness (test/parity_ratchet.jl l228_scope: the change touches one
#                    of its inputs, closes a clause, or WT_RATCHET_FULL) is red past it: the harness's CPU seconds are
#                    in the ratchet stage's judged seconds (its budget, L228_CPU_BUDGET_S, is 400 CPU-s);
#   D14_PACK         the ceiling a landing's test set is packed under, less the measured margin (dev/climb/measure.py
#                    src_target: 115 s at the start margin), so a wider red line admits a slow check without packing
#                    more tests into every one.
# The 60-s target is unchanged. All three are literals read from origin by dev/ship.sh's retry cap (D14_RED) and the
# climb's lander (dev/climb/lander.py d14_red, measure.src_set); the order below is refused before any stage starts
D14_RED=240
D14_RED_HARNESS=300
D14_PACK=140
[ "$D14_PACK" -lt "$D14_RED" ] && [ "$D14_RED" -lt "$D14_RED_HARNESS" ] ||
  { echo "check: RED — D14's numbers out of order: D14_PACK=$D14_PACK < D14_RED=$D14_RED < D14_RED_HARNESS=$D14_RED_HARNESS is required"; exit 1; }
# D14's band judges the check's own cost in seconds of a performance core (A53E1), read from each stage's whole process
# tree at each process's exit (dev/tree_instructions.jl, rusage_info_v6): the instructions it retired on performance
# cores at that stage's performance-core rate, plus the CPU seconds it spent on efficiency cores, one for one, plus the
# CPU seconds of its processes that reported nothing, one for one (the kernel's whole-tree CPU less the reported:
# perl- and bash-wrapped node, a process killed by a signal or ended by _exit, A81E1). An efficiency core is never
# faster than a performance core on the same work (a lower clock and a narrower core; measured, an efficiency core ran
# Julia's work 1.56 to 3.0 times slower: a julia tree with a 4x10^8-iteration loop, the plant's tree, the load), so its
# seconds stand for at least a performance core's time for that work; Apple's counters read efficiency-core
# instructions low for some instruction mixes (a Julia hash loop, compiled once: 12.2 G on a performance core, 6.2 G on
# an efficiency core), so those are not used. The performance-core instructions are counted exactly, and another
# job's load does not move them, where CPU seconds inflate under contention (the same 417 G read 77 CPU-s, then 101,
# 2026-10-28). Each rate is the lowest of three exact splits of that stage on a green check, so the performance-core
# term reads at or above the time it took (the shards' and the ratchet's splits are printed truncated to whole
# seconds, so each rate divides by the next whole second). Intent: never read low. Band: high by the efficiency cores'
# slowdown on that share (1.0 to about 2.2 for the shards, whose counted efficiency-core rate is half their
# performance-core rate) and by a stage's rate above its lowest (the three splits of each stage span about 12%).
# A split is taken on AC power: on battery, Low Power Mode ran every stage at about half its rate (the shards 6.0-6.2 G a
# performance-core second, the ratchet 5.2, the load 6.5; a check of 7a41bafc, 2026-11-10), which slow_of names.
# The shards, re-measured by this rule when 9.7 read every shard 25-40% above the time it took and no note said so
# (d14-report, 2026-11-10): every quiet check on AC on record of 23,812 green tests in six shards (performance-core G in
# performance-core seconds, the lowest of each check's six): e238970f cold, paying its load (d14 b1) 720.9 G in 60.57 s
# (720.9/61 = 11.82), e238970f warm (d14 b2) 805.9 in 65.58 (805.9/66 = 12.21), with 0fe7094f's queue (d14 v4) 792.6 in
# 64.02 (792.6/65 = 12.19), 072b1dde fenced as _wtland (v8 item 21) 787.1 in 64.02 (787.1/65 = 12.11); before,
# 2026-11-02: fd65f41e 375 G in 36 s, f4ea3125 372 in 34, 6baa3349 362 in 36: 362/37 = 9.78
RATE_P_SRC=11.8
# THE test-file process (spec v17 Z7, the round-14 architect's finding 8): its environment and its command, declared
# here once. This script's shards start it from these two lines, and so does the score's src part
# (dev/climb/measure.py src_process_decl reads them at the commit it runs, as check_rate reads RATE_P_SRC), so the costs
# one measures are the other's. Each adds only where its process runs and where it writes (the set, the records, the
# base tree, the counter's wrapper here). GIT_DIR names no repository: a test reads no history (spec v17 Z4)
SRC_PROCESS_ENV=(JULIA_NUM_THREADS=1 JULIA_NUM_PRECOMPILE_TASKS=2 WT_LANDING_CORE=1 GIT_DIR=/var/empty/no-history)
SRC_PROCESS=(julia --project=. --startup-file=no test/src_tests.jl)
# the ratchet, re-measured when 812c7779's check ran it at 9.3 G a performance-core second (its children's work, once
# bash-wrapped julia, now in its own reported processes): three green default-QoS checks' exact splits (.wtd/ratchet.gi,
# performance-core G in performance-core seconds), 2026-11-02: b7f86566 299.09 G in 32.23 s (9.28), d2da291c 244.36 in
# 26.01 (9.40), 4e87b54c 290.35 in 31.56 (9.20); the shards' four checks, 2026-11-10: b1 369.4 G in 36.75 s
# (369.4/37 = 9.98), b2 299.2 in 29.23 (299.2/30 = 9.97), v4 299.3 in 29.27 (299.3/30 = 9.98), item 21 358.8 in 34.82
# (358.8/35 = 10.25): 9.9, inside the 12% spread of 9.2, so 9.2 stays
RATE_P_RATCHET=9.2
# the load of a change to src/, its image removed, three runs at default QoS on a quiet machine, 2026-11-02: 183.9 G in
# 14.86 s (12.38), 182.1 in 15.08 (12.08), 183.6 in 14.68 (12.50): its image codegen runs on several threads at a high
# instruction rate; a cold check of e238970f's src (the src 7a41bafc holds) on AC, 2026-11-10: 202.7 G in 15.98 s
# (202.7/16 = 12.67), inside the spread, so 12.0 stays
RATE_P_LOAD=12.0
# every stage runs under dev/tree_instructions.jl, which writes to .wtd/<stage>.gi what its whole process tree retired, each
# process read at its exit: its instructions and those on performance cores, its CPU seconds and those on performance
# cores, and the stage's own process's instructions (the load's precompile runs in a child process rusage does not
# report, and the shards' node and wasm-opt are children too). D14's band reads them below. The counter's plant runs
# first: a tree whose grandchild does fixed work, counted whole, each split inside its whole, and a run at background
# QoS read wholly on efficiency cores
# A plant that fails is the machine's state (its performance cores denied to this check's tree), never the commit's: exit
# 16, which dev/ship.sh reads as `OTHER plant` and the lander as infrastructure (the item kept, checked again after a
# backoff; 2026-11-14 17:57:38Z d0f7ce07 was dropped as landing-red for it, its next check passed); the log keeps the
# plant's own evidence (each run's split, this process's darwin-background state and QoS: tree_instructions.jl) and this
# check's ancestors as the kernel shows them, so the next one names what clamped it
plant_chain() {
  local p=$$ n=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] && [ $n -lt 16 ]; do
    ps -o pid=,ppid=,user=,nice=,pri=,stat=,command= -p "$p" 2>&1 | cut -c1-200
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' '); n=$((n + 1))
  done
}
julia --startup-file=no dev/tree_instructions.jl --plant > .wtd/tree_plant.out 2>&1 || {
  echo "check: the load's instruction counter fails its plant: $(tail -1 .wtd/tree_plant.out)"
  { echo "the check's ancestors (pid ppid user nice pri stat command):"; plant_chain; } | tee -a .wtd/tree_plant.out
  exit 16; }
julia --startup-file=no dev/tree_instructions.jl .wtd/load.gi julia --project=. --startup-file=no -e 'using WasmTarget' > .wtd/load.out 2>&1 || { echo "check: WasmTarget does not load"; tail -30 .wtd/load.out; exit 1; }
# a hard limit no stage may outlive, whatever the load: a hang is red within minutes and names the
# test file and case it was running (WT_PROGRESS), never an hour of a pinned core (2026-10-28: a
# shared-DAG constant hashed in 2^40 steps and held a landing for 50 minutes)
WT_HARD_LIMIT=480   # a literal, never set from a lane's shell (A50E1); band: today's slowest loaded check is ~170 s
# the ratchet writes whether its L228 lock ran the behaviour harness to WT_L228_SCOPE (`harness` or `none`, its
# l228_scope: the one place that decides it), which D14's band reads below; a file it did not write is no answer (D9)
rm -f .wtd/l228-scope
WT_L228_SCOPE="$PWD/.wtd/l228-scope" julia --startup-file=no dev/tree_instructions.jl .wtd/ratchet.gi julia --project=. --startup-file=no test/parity_ratchet.jl > .wtd/ratchet.out 2>&1 & rpid=$!
# five shards beside the ratchet: each shard's instructions, which D14's band judges, are its own ~49 CPU-s first
# compile of WasmTarget plus a fifth of the suite's tests, and the suite grows with every port (the judged path read
# 105-113 s at three shards, 2026-10-29 09:09; at four, every change to src/ read 121 s, load 13 + a shard of 108,
# its tests all green, 2026-11-01 11:20, wt3-memory); a fifth shard takes ~11 s off the slowest, at one more process
# and a slower wall clock, which the band does not judge. A sixth is a STOPGAP (D20): split by instructions
# (25f5d125) the shards still read 477-620 G, about 305 G of each being its own load and first compile of
# WasmTarget's pipeline, so a change to src/ read 125 s (load 13 + a shard of 112 s, its tests green), red, 2026-11-01. It is deleted, back
# to four (A67E1), by the commit that cuts that first-compile cost (wt3-latency). A seventh was tried and reverted
# (A71E1): it took the slowest shard from 589 to 575 G, about 3 s, for one more ~300 G first compile and an eighth Julia
# process on four performance cores (D31)
tpids=""
# the shards take files from one queue (test/src_tests.jl), each claimed by a directory made here; each file's cost
# counts its children's CPU seconds at RATE_P_SRC (WT_SRC_CHILD_RATE), as the band below reads them
rm -rf .wtd/claims; mkdir -p .wtd/claims
# a test process reads no history (spec v17 Z4): the base a test is measured against (dart_tests.jl's records and corpus
# at CHECK_BASE) is made here, by this script's git, as the base's test/ and the rename map (WT_BASE_TREE), and the
# shards run with GIT_DIR naming no repository, so every git a test calls fails (not found, never a history read). The
# ratchet beside them keeps this tree's .git: it reads git, and its plants make scratch repositories that an exported
# GIT_DIR would point at this one (dev/ship.sh's own note). What a test could still open by path is the static lock's
# (test/src names no git, L230) and G4's
rm -rf .wtd/base; mkdir -p .wtd/base/tree
git archive "$base" -- test 2>/dev/null | tar -x -C .wtd/base/tree 2>/dev/null
git diff -M --name-status "$base" HEAD > .wtd/base/renames 2>/dev/null
# and where the dart corpus's images live (test/DartCorpus/load.jl, WT_DART_CORPUS_DIR): the common dir's, as the image
# built above and the landing's layer hold them, read here by this script's git
dart_dir="$(git rev-parse --path-format=absolute --git-common-dir)/wt-dart-corpus"
for ((k = 1; k <= RUN_SHARDS; k++)); do
  : > ".wtd/progress.$k"
  env -u GIT_WORK_TREE "${SRC_PROCESS_ENV[@]}" GIT_CEILING_DIRECTORIES="$PWD" WT_BASE_TREE="$PWD/.wtd/base" WT_DART_CORPUS_DIR="$dart_dir" WT_PROGRESS="$PWD/.wtd/progress.$k" WT_SRC_SHARD="$k/$SHARDS" WT_SRC_CLAIMS="$PWD/.wtd/claims" WT_SRC_SET="$WT_SRC_SET" WT_SRC_COSTS="${WT_SRC_COSTS:-}" WT_SRC_RECORDS="$PWD/.wtd/src_records.$k.out" WT_SRC_START="$PWD/.wtd/src_start.$k" WT_SRC_WARM2="$PWD/.wtd/src_warm2.$k" WT_SRC_CHILD_RATE="$RATE_P_SRC" julia --startup-file=no dev/tree_instructions.jl ".wtd/src_tests.$k.gi" \
    "${SRC_PROCESS[@]}" > ".wtd/src_tests.$k.out" 2>&1 & tpids="$tpids $!"
done
# the ladder's sample beside them (dev/MARCH.md 1.Q, audit 84's A84E2): the memory above compares two records, and a
# record is a full run's, so a change that turns a passing case wrong or re-stubs a filled body without re-recording
# passed it until the next full run. A change that can move a case's answer (LADDER_INPUTS: WasmTarget's source, the
# corpus, the smoke's compile, run and judge) runs here, through test/smoke.jl, the cases `test/ladder.jl sample` picks
# from the base's record: every case PASS there whose registration the change edits (the corpus's one reader of
# registrations, test/corpus_loader.jl, at the base's test/ and at HEAD's), and LADDER_SAMPLE more spread across its
# passes from an offset the base's commit sets, so successive landings run different ones; `verify-sample` then
# refuses this head unless every sampled case passed (a wrong answer reads `wrong`, a re-stub `unported`). The whole
# ladder runs on every head beside the landings (dev/corpus.sh), which names a lost pass no sample reached.
# LADDER_SAMPLE: intent, the stage ends inside the slowest shard's span, so the critical path does not move; band, the
# stage's judged seconds at or under the slowest shard's on a landing that changes src/; a stage past it on two
# landings in a row is a finding, the number cut to what a measured stage holds (cut from 12, measured at 624 s on HPC3,
# to 3 so the cold sample stays inside the slowest shard's span while still checking spread passes plus every edited case)
LADDER_SAMPLE=3
LADDER_INPUTS=(src Project.toml test/smoke.jl test/smoke_judge.jl test/smoke_corpus.jl test/corpus test/corpus_loader.jl
               test/verdict.jl test/runner.jl test/oracle.jl test/oracle_read.jl test/fixtures)
lpid=""; rm -f .wtd/ladder.gi .wtd/ladder.labels .wtd/ladder.cases .wtd/ladder_smoke.out
if [ -s .wtd/ladder.base ] && ! git diff --quiet "$base" HEAD -- "${LADDER_INPUTS[@]}" 2>/dev/null; then
  env -u GIT_WORK_TREE JULIA_NUM_THREADS=1 JULIA_NUM_PRECOMPILE_TASKS=2 julia --startup-file=no dev/tree_instructions.jl .wtd/ladder.gi \
    bash -c 'julia --project=. --startup-file=no test/ladder.jl sample .wtd/ladder.base "$1" "$2" .wtd/base/tree . .wtd/ladder.labels &&
             WT_SMOKE_ONLY="$PWD/.wtd/ladder.labels" WT_SMOKE_CASES="$PWD/.wtd/ladder.cases" julia --project=. --startup-file=no test/smoke.jl' \
    _ "$LADDER_SAMPLE" "$(git rev-parse "$base")" > .wtd/ladder_smoke.out 2>&1 & lpid=$!
else
  echo "check: the ladder's sample runs no case: $([ -s .wtd/ladder.base ] && echo "the change touches none of LADDER_INPUTS" || echo "the base holds no record")"
fi
running() { kill -0 $rpid 2>/dev/null && return 0; [ -n "$lpid" ] && kill -0 $lpid 2>/dev/null && return 0; for p in $tpids; do kill -0 $p 2>/dev/null && return 0; done; return 1; }
hung=""
while running; do
  if [ $(( $(date +%s) - s0 )) -gt "$WT_HARD_LIMIT" ]; then
    kill -0 $rpid 2>/dev/null && { hung="the ratchet"; pkill -P $rpid 2>/dev/null; kill $rpid 2>/dev/null; }
    k=0; for p in $tpids; do k=$((k + 1))
      kill -0 $p 2>/dev/null && { hung="${hung:+$hung and }src tests shard $k, at: $(cat ".wtd/progress.$k" 2>/dev/null)"; pkill -P $p 2>/dev/null; kill $p 2>/dev/null; }
    done
    [ -n "$lpid" ] && kill -0 $lpid 2>/dev/null && { hung="${hung:+$hung and }the ladder's sample, at: $(tail -1 .wtd/ladder_smoke.out 2>/dev/null | cut -c1-120)"; pkill -P $lpid 2>/dev/null; kill $lpid 2>/dev/null; }
    break
  fi
  sleep 2
done
if [ -n "$hung" ]; then echo "check: RED — past the hard limit of ${WT_HARD_LIMIT}s, a hang or a blow-up: $hung"; exit 11; fi
wait $rpid; rc=$?
src=""; for p in $tpids; do wait $p; src="$src $?"; done
lrc=0; [ -z "$lpid" ] || { wait $lpid; lrc=$?; }
cat .wtd/src_tests.[0-9]*.out > .wtd/src_tests.out 2>/dev/null; touch .wtd/src_tests.out
if [ $rc -ne 0 ]; then
  echo "check: the ratchet fails (exit $rc)"
  # the reasons first: each `✗` line a lock printed (what broke), then the broken locks' rows
  grep -E '^\s*✗' .wtd/ratchet.out | cut -c1-300 | head -10
  grep -E '❌|FAIL|BROKEN|ERROR' .wtd/ratchet.out | cut -c1-300 | head -20
  grep -q '── charter' .wtd/ratchet.out || tail -30 .wtd/ratchet.out
  exit 1
fi
echo "check: ratchet passes ($(( $(date +%s) - s0 ))s)"
# D14's red line for this check, chosen by what its ratchet ran, read now and never again
l228="$(head -1 .wtd/l228-scope 2>/dev/null)"
case "$l228" in
  harness) band=$D14_RED_HARNESS;;
  none) band=$D14_RED;;
  *) echo "check: the ratchet passed but wrote no L228 scope to .wtd/l228-scope (read: '${l228:0:40}'), so D14's red line cannot be chosen"; exit 1;;
esac
echo "check: src tests $(awk '/^src /{ p += $3; t += $NF+0 } END { print p }' .wtd/src_tests.out) passed in $RUN_SHARDS shards; $(grep -cE '^src ' .wtd/src_tests.out) of $RUN_SHARDS reported" 
# each shard's records answer for themselves (the round-13 architect's A13-5: the judge's canary last in every shard, its
# exit status agreeing with its rows) and a red row counts unless it is a known red's own first failing test (spec v17
# Z1): one reading of the records into the verdict, dev/src_verdict.sh (exit 15 void, 1 not exactly the set, 14 red on
# test files, 0 green)
vargs=(); k=0; for r in $src; do k=$((k + 1)); vargs+=("$r" ".wtd/src_records.$k.out"); done
rm -f .wtd/src_records.void.out
vrc=0   # no shard ran (the lander's set is empty): no record to read
[ "$RUN_SHARDS" -eq 0 ] || { SRC_VOID_OUT=.wtd/src_records.void.out bash dev/src_verdict.sh "$WT_SRC_SET" "${vargs[@]}"; vrc=$?; }
[ $vrc -eq 1 ] && exit 1
[ $vrc -eq 15 ] && exit 15   # a void process: its files in .wtd/src_records.void.out, which ship.sh hands the lander (Z3)
[ $vrc -eq 14 ] && { grep -vE '^\s*$' .wtd/src_tests.out | tail -40; exit 14; }
[ $vrc -eq 0 ] || { echo "check: dev/src_verdict.sh exited $vrc"; exit 1; }
# every shard reports its summary, or the check is red: a shard whose output is lost passed on its exit status alone, its
# tests unread (fd65f41e's check read "0 of 6 reported" and was green, D9)
reported=$(grep -cE '^src ' .wtd/src_tests.out)
[ "$reported" -eq "$RUN_SHARDS" ] || { echo "check: src tests red, $reported of $RUN_SHARDS shards reported a summary"; exit 1; }
# the ratchet reports its charter block, or the check is red, for the same reason
grep -q '── charter' .wtd/ratchet.out || { echo "check: the ratchet reported no charter block (its output is lost or cut short)"; exit 1; }
# the ladder's sample's verdict (above): its cases' table, written by test/smoke.jl, judged against the base's record; a
# table it did not write is no answer (D9), its output's tail named
if [ -n "$lpid" ]; then
  [ -s .wtd/ladder.cases ] ||
    { echo "check: RED — the ladder's sample wrote no case table (exit $lrc; dev/MARCH.md 1.Q):"; tail -20 .wtd/ladder_smoke.out; exit 1; }
  grep -m1 '^ladder: the landing' .wtd/ladder_smoke.out
  julia --startup-file=no test/ladder.jl verify-sample .wtd/ladder.base .wtd/ladder.labels .wtd/ladder.cases > .wtd/ladder_verify.out 2>&1 ||
    { echo "check: RED — the ladder's sample (dev/MARCH.md 1.Q, test/ladder.jl):"; head -40 .wtd/ladder_verify.out; exit 1; }
  echo "check: $(head -1 .wtd/ladder_verify.out)"
fi
# the models the change touches: a changed dev/formal/<Name>.tla or MC<Name>*.{tla,cfg} selects
# every instance MC<Name>*.cfg of that model. A .tla whose change adds or removes only `\*` comment lines and blank
# lines selects none: TLA+'s `\*` comments to the line's end and SANY drops it before TLC reads the module, so TLC's
# verdict cannot change (C8's `\* implements:` lines, read by the load's check_formal_implements, touched every
# MC*.tla, which selected all 366 instances). A .cfg always selects: run_tlc.sh reads its `\* expect:` line
tla_comment_only() {
  [ -e "$1" ] || return 1
  ! git diff -U0 "$base" HEAD -- "$1" | grep -qvE '^(diff --git |index |--- |\+\+\+ |@@ |[+-][[:space:]]*(\\\*.*)?$)'
}
models=$(git diff --name-only "$base" HEAD -- dev/formal | while read -r p; do
  [[ $p == *.tla ]] && tla_comment_only "$p" && continue
  echo "$p"
done | sed -nE 's#^dev/formal/(MC)?([A-Z][A-Za-z0-9]*)\.(tla|cfg)$#\2#p' | sort -u)
cfgs=""
for m in $models; do
  for c in dev/formal/MC"$m"*.cfg; do [ -e "$c" ] && cfgs="$cfgs $(basename "$c")"; done
done
if [ -n "$cfgs" ]; then
  cfgs=$(printf '%s\n' $cfgs | sort -u | tr '\n' ' ')
  TLC_ONLY="${cfgs% }" bash dev/formal/run_tlc.sh || { echo "check: TLC red on the touched models"; exit 1; }
  echo "check: TLC green on $cfgs"
fi
wall=$(( $(date +%s) - s0 ))
# a stage's .gi (dev/tree_instructions.jl): G, G on performance cores, CPU-s, CPU-s on performance cores, its own process's
# G, and the CPU-s of its processes that reported nothing (the kernel's whole-tree CPU less the reported)
cpu() { awk '{ printf "%d", $3 + $6 }' ".wtd/$1.gi"; }
# a stage's judged seconds: its performance-core G at its rate, plus its efficiency-core seconds, plus its unreported
# seconds, each at least a performance core's second (A81E1)
ps_of() { awk -v r="$2" '{ printf "%d", $2 / r + ($3 - $4) + $6 }' ".wtd/$1.gi"; }
# a stage's split as the band reads it: performance-core G, efficiency-core seconds, unreported seconds
split_of() { awk '{ printf "%.1f G + %.1f s + %.1f s", $2, $3 - $4, $6 }' ".wtd/$1.gi"; }
# a stage whose performance cores ran slower than its rate reads low there: named, and its rate is re-measured from
# three fresh splits before the next commit that touches it (A80S1)
slow_of() { awk -v r="$2" -v n="$1" '$4 > 1 && $2 / $4 < r { printf " %s ran %.1f G a performance-core second, under its rate %s;", n, $2 / $4, r }' ".wtd/$1.gi"; }
# and one whose performance cores ran more than RATE_ABOVE above its rate reads high there: named, so a stale rate is
# seen (d14-report: RATE_P_SRC 9.7 drifted 25-40% under the shards' rate unseen for a week). Band: a stage's three
# splits span about 12% (above), so a rate 15% under one stage's split is stale, not that stage's spread
RATE_ABOVE=0.15
fast_of() { awk -v r="$2" -v n="$1" -v a="$RATE_ABOVE" '$4 > 1 && $2 / $4 > r * (1 + a) { printf " %s ran %.1f G a performance-core second, over its rate %s by more than %d%%;", n, $2 / $4, r, 100 * a }' ".wtd/$1.gi"; }
c_load=$(ps_of load $RATE_P_LOAD); p_ratchet=$(ps_of ratchet $RATE_P_RATCHET); path_par=$p_ratchet; shards=""; cpus="$(cpu ratchet)"; splits="$(split_of ratchet)"
slow="$(slow_of load $RATE_P_LOAD)$(slow_of ratchet $RATE_P_RATCHET)"; fast="$(fast_of load $RATE_P_LOAD)$(fast_of ratchet $RATE_P_RATCHET)"
for ((k = 1; k <= RUN_SHARDS; k++)); do p=$(ps_of "src_tests.$k" $RATE_P_SRC); shards="$shards $p"; cpus="$cpus $(cpu "src_tests.$k")"; splits="$splits; $(split_of "src_tests.$k")"; slow="$slow$(slow_of "src_tests.$k" $RATE_P_SRC)"; fast="$fast$(fast_of "src_tests.$k" $RATE_P_SRC)"; [ "$p" -gt "$path_par" ] && path_par=$p; done
# the ladder's sample beside them, a compile and node run as the shards' are, at their rate
p_ladder=""; [ -n "$lpid" ] && { p_ladder=$(ps_of ladder $RATE_P_SRC); cpus="$cpus $(cpu ladder)"; splits="$splits; ladder $(split_of ladder)"; [ "$p_ladder" -gt "$path_par" ] && path_par=$p_ladder; }
path=$(( c_load + path_par ))
echo "$path" > .wtd/check-path.out
# and the split it is made of, one line a stage: its name, its judged seconds, its performance-core G, its efficiency-core
# seconds and its unreported seconds (ps_of's three terms), then the wall: dev/ship.sh carries these lines to the climb's
# lander beside the verdict ($WT_CHECK_RESULT), which keeps them in its `ship` event, the measures the landing-check
# ruling's predictions are checked against (step 2). Numbers alone, written by the check's own processes' counters
split_line() { awk -v n="$1" -v r="$2" '{ printf "%s %d %.1f %.1f %.1f\n", n, $2 / r + ($3 - $4) + $6, $2, $3 - $4, $6 }' ".wtd/$3.gi"; }
{ split_line load $RATE_P_LOAD load; split_line ratchet $RATE_P_RATCHET ratchet
  for ((k = 1; k <= RUN_SHARDS; k++)); do split_line "shard.$k" $RATE_P_SRC "src_tests.$k"; done
  # each shard's start (its G until its first file, test/src_tests.jl's WT_SRC_START): c0, measured (A13-7)
  for ((k = 1; k <= RUN_SHARDS; k++)); do [ -s ".wtd/src_start.$k" ] && printf 'start.%s %.1f\n' "$k" "$(head -1 ".wtd/src_start.$k")"; done
  # and its warm-up's second stage on its own line (test/src_tests.jl's WT_SRC_WARM2, run lazily, just before the shard's
  # first claimed file that reaches the pipeline, outside that start and every file's cost), or `none` for a shard with a
  # start that claimed no such file and so ran no stage: a split carrying them tells the lander its shards' files paid
  # no warm-up and each shard's start is charged its own stage (measure.predict, lander.shard_costs)
  for ((k = 1; k <= RUN_SHARDS; k++)); do [ -s ".wtd/src_start.$k" ] || continue
    if [ -s ".wtd/src_warm2.$k" ]; then printf 'warm2.%s %.1f\n' "$k" "$(head -1 ".wtd/src_warm2.$k")"; else printf 'warm2.%s none\n' "$k"; fi; done
  [ -z "$p_ladder" ] || split_line ladder $RATE_P_SRC ladder
  echo "wall $wall"; echo "band $band"; echo "l228 $l228"; } > .wtd/check-split.out
echo "check: ${path} s on the critical path (load ${c_load}, ratchet ${p_ratchet}, src shards${shards}${p_ladder:+, ladder sample ${p_ladder}}; performance-core G + efficiency-core seconds + unreported seconds: load $(split_of load); ratchet ${splits}); ${wall}s wall; CPU-s, unjudged: load $(cpu load), ${cpus}"
[ -z "$slow" ] || echo "check: note, a stage's performance cores ran under its rate, so it reads low there:${slow}"
[ -z "$fast" ] || echo "check: note, a stage's performance cores ran well over its rate, so it reads high there; its rate is re-measured from three fresh splits:${fast}"
# today's judged path fell by measure alone, nothing the check runs changed: 156 (CPU-s) -> 131 (f8afd6e5) -> ~95
# (89a5deb2), 2026-11-01/02; D14's intent is about a minute of wall, so a judged path under the red line is not D14 met
[ $path -gt $band ] && { echo "check: RED — ${path} s, past D14's band (a 60-s target, red past ${band} s: ${D14_RED} s, ${D14_RED_HARNESS} s when the ratchet runs the L228 harness; this one's ran ${l228})"; exit 10; }
line_stop
echo "check: green (${wall}s)"
