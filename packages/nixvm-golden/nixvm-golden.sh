# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-golden — the versions of a golden VM image (nixvm lib/layout.nix). A golden's VERSIONS are its snapshots: `@v<N>` (hand-cut, kept as they
# are) and `@YYYY-MM-DD` (the daily update's FREEZE: the golden as it was before that day's update). Between runs a golden is readonly=on.
#
# THE DAILY UPDATE: freeze, then update (the caller boots the golden itself between `open` and `close`, updates it and verifies it in place):
#   nixvm-golden open --golden G --date YYYY-MM-DD
#       the freeze G@<date> (the way back), then readonly=off; the result of the update IS the new golden (its head). A second run of the same day
#       reuses G@<date> when the golden still holds exactly the freeze (an earlier run of the day was rolled back) and is REFUSED when it does not
#       (the day's update already ran). REFUSED when G is not readonly (a run is open), or when a snapshot newer than G@<date> differs from it.
#   nixvm-golden close --golden G --date YYYY-MM-DD
#       readonly=on: the updated head is the new golden. REFUSED when a snapshot newer than G@<date> differs from it (something slipped in during
#       the run).
#   nixvm-golden rollback --golden G --date YYYY-MM-DD
#       back to the freeze, never with -r (`zfs rollback` reaches only the newest snapshot): to G@<date> itself, or to a newer snapshot that holds
#       exactly the freeze; readonly=on. The freeze stays (it is the golden as it was, a version like any other). REFUSED, nothing changed, when a
#       snapshot newer than G@<date> differs from it.
#   THE FREEZE'S CONTENT: a snapshot newer than G@<date> is harmless when it holds exactly the freeze: nothing written since G@<date> (written@<date>
#       = 0) and nothing freed (the same referenced bytes). That is the backup snapshot the nightly run takes between two runs of the same day,
#       while the golden is closed: the runs reuse the freeze across it, close over it and roll back to it, and destroy nothing.
#   nixvm-golden closed G...
#       exit 0 when every G is readonly, else 1 and the reason: the backup plan's pre-snapshot command, so a backup snapshot never lands while a
#       run has a golden open (it would stand between the freeze and a rollback).
#
# A clone is always made from a version, never from the head: clones run one update behind (the next run's freeze makes today's result a version).
#   nixvm-golden base GOLDEN
#       print the golden's newest VERSION.
#   nixvm-golden prune --golden G --keep N [--tmp R]
#       RETENTION of the dated versions: keep the newest N and every one a clone uses; a held one stays (zfs refuses). `@v<N>` are never pruned.
#       With --tmp R (the temporary area of replaced seat disks, packages/nixvm-seat) a version whose ONLY clones are old disks under R is retired too:
#       those disks are destroyed with it (a version a live clone uses, or one an old disk outside R uses, stays).
#
# ACCEPTANCE: a version becomes the golden's CURRENT one only when the update flow accepts it (or a hand-cut `v<N>` is accepted by hand). Clones that
# follow the golden (seats, dev clones, the replicas on other hosts) use the current version, never the head and never an unaccepted version.
#   nixvm-golden accept G@V [--publish DIR]
#       mark the version accepted (the user property nixvm:accepted=on on the snapshot) and publish the event: the file DIR/<G with / as _> holds G@V
#       (written atomically; the waiters below block on DIR). DIR defaults to /run/nixvm-golden.
#   nixvm-golden accepted G
#       the accepted versions of G, oldest first (a replica's transfer chain).
#   nixvm-golden current G
#       the newest accepted version of G; REFUSED when there is none.
#   nixvm-golden wait G HAVE [--publish DIR]
#       block until G's current version is not HAVE, then print it. Event-driven (inotify on DIR), never a timer: the watch is set up before the first
#       check, so an acceptance between the two is not missed.
# `zfs` is the one on PATH (the host's). Exit 1 and a line starting with REFUSED on any refusal.
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
nodeps() { local d; d=$(zfs get -H -o value clones "$1" 2>/dev/null || echo -); [ "$d" = - ] || [ -z "$d" ]; }
# every clone of snapshot $1 is an old seat disk under the temporary area $tmp (and there is at least one)
only_tmp() {
  local c
  [ -n "$tmp" ] || return 1
  for c in $(zfs get -H -o value clones "$1" | tr ',' ' '); do [[ "$c" == "$tmp/"* ]] || return 1; done
}
exists() { zfs list -H -o name "$1" >/dev/null 2>&1; }
ds_re='^[A-Za-z0-9_./:-]+$'
dated_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
version_re='^(v[0-9]+|[0-9]{4}-[0-9]{2}-[0-9]{2})$'
# the snapshots of $1, oldest first, as "name<TAB>createtxg"
snaps() { zfs list -H -p -t snapshot -o name,createtxg -s createtxg -d 1 "$1"; }
newest() { snaps "$1" | tail -n1 | cut -f1; }
ro() { [ "$(zfs get -H -o value readonly "$1")" = on ]; }

verb=${1:-}; shift || true
golden=""; day=""; keep=""; goldens=(); have=""; have_set=""; version=""; publish=/run/nixvm-golden; tmp=""
while [ $# -gt 0 ]; do
  case "$1" in
    --golden) golden=$2; shift 2 ;;
    --date) day=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    --tmp) tmp=$2; shift 2 ;;
    --publish) publish=$2; shift 2 ;;
    -*) die "unknown argument '$1'" ;;
    *)
      case "$verb" in
        base | accepted | current) [ -z "$golden" ] || die "unknown argument '$1'"; golden=$1 ;;
        accept) [ -z "$golden" ] || die "unknown argument '$1'"; [[ "$1" == *@* ]] || die "accept needs GOLDEN@VERSION, not '$1'"; golden=${1%%@*}; version=${1#*@} ;;
        wait) if [ -z "$golden" ]; then golden=$1; elif [ -z "$have_set" ]; then have=$1; have_set=1; else die "unknown argument '$1'"; fi ;;
        closed) goldens+=("$1") ;;
        *) die "unknown argument '$1'" ;;
      esac
      shift ;;
  esac
done
case "$verb" in
  closed) [ "${#goldens[@]}" -gt 0 ] || die "closed needs at least one golden" ;;
  *) [[ "$golden" =~ $ds_re ]] || die "the golden '$golden' is not a dataset name" ;;
esac
[ -z "$tmp" ] || [[ "$tmp" =~ $ds_re ]] || die "--tmp '$tmp' is not a dataset name"
case "$verb" in open | close | rollback) [[ "$day" =~ $dated_re ]] || die "--date '$day' is not YYYY-MM-DD" ;; esac
[ "$verb" != wait ] || [ -n "$have_set" ] || die "wait needs GOLDEN and the version the caller HAS (empty: '')"
# the accepted versions of $1, oldest first (a version: v<N> or YYYY-MM-DD; accepted: nixvm:accepted=on)
accepted_versions() {
  zfs list -H -t snapshot -o name,nixvm:accepted -s createtxg -d 1 "$1" | awk -F'\t' -v re="$version_re" '{ split($1, a, "@") } a[2] ~ re && $2 == "on" { print $1 }'
}
current_of() { accepted_versions "$1" | tail -n1; }
publish_file() { echo "$publish/${golden//\//_}"; }
# $1 (the head or a snapshot newer than the freeze) holds exactly the freeze G@<date>: no block written since it, none freed (the same referenced bytes)
same_as_freeze() {
  [ "$(zfs get -H -p -o value "written@$day" "$1")" = 0 ] \
    && [ "$(zfs get -H -p -o value referenced "$1")" = "$(zfs get -H -p -o value referenced "$golden@$day")" ]
}
# the run's way back: G@<date> while it is the newest snapshot, else the newest snapshot when it holds exactly the freeze; fails when it does not
way_back() {
  local n
  n=$(newest "$golden")
  if [ "$n" = "$golden@$day" ] || same_as_freeze "$n"; then echo "$n"; else return 1; fi
}

case "$verb" in
  base)
    v=$(snaps "$golden" | cut -f1 | awk -F@ -v re="$version_re" '$2 ~ re' | tail -n1)
    [ -n "$v" ] || die "$golden has no version"
    echo "$v"
    ;;

  open)
    ro "$golden" || die "$golden is not readonly: a run is open (nixvm-golden rollback first)"
    if exists "$golden@$day"; then
      same_as_freeze "$golden" || die "$golden@$day exists and $golden changed since: the update of $day already ran"
      wb=$(way_back) || die "$(newest "$golden") is newer than the freeze $golden@$day and differs from it: decide by hand"
      zfs set readonly=off "$golden"
      if [ "$wb" = "$golden@$day" ]; then
        echo "opened $golden (the freeze $golden@$day of an earlier run of the day, nothing written since)"
      else
        echo "opened $golden (the freeze $golden@$day of an earlier run of the day, nothing written since; the newer $wb holds the same)"
      fi
    else
      zfs snapshot "$golden@$day"
      zfs set readonly=off "$golden"
      echo "opened $golden (froze $golden@$day)"
    fi
    ;;

  close)
    exists "$golden@$day" || die "$golden@$day does not exist: $golden was not opened"
    way_back >/dev/null || die "$(newest "$golden") is newer than the freeze $golden@$day and differs from it: not closing"
    zfs set readonly=on "$golden"
    echo "closed $golden: the updated head is the new golden (the way back stays $golden@$day)"
    ;;

  rollback)
    exists "$golden@$day" || die "$golden@$day does not exist: nothing to roll back to"
    wb=$(way_back) || die "$(newest "$golden") is newer than the freeze $golden@$day and differs from it: decide by hand"
    zfs rollback "$wb"
    zfs set readonly=on "$golden"
    if [ "$wb" = "$golden@$day" ]; then
      echo "rolled $golden back to $golden@$day"
    else
      echo "rolled $golden back to $golden@$day (through the newer $wb, which holds the same)"
    fi
    ;;

  closed)
    open=0
    for g in "${goldens[@]}"; do
      [[ "$g" =~ $ds_re ]] || die "the golden '$g' is not a dataset name"
      if ! ro "$g"; then echo "$g is not readonly: a run has it open" >&2; open=1; fi
    done
    exit "$open"
    ;;

  prune)
    [[ "$keep" =~ ^[1-9][0-9]*$ ]] || die "--keep '$keep' is not a positive number (the retention is the owner's number; nothing is pruned without it)"
    mapfile -t vers < <(snaps "$golden" | cut -f1 | awk -F@ -v re="$dated_re" '$2 ~ re' | tac)
    i=0
    for sn in "${vers[@]}"; do
      i=$((i + 1))
      [ "$i" -gt "$keep" ] || { echo "kept $sn (one of the newest $keep)"; continue; }
      if ! nodeps "$sn"; then
        only_tmp "$sn" || { echo "kept $sn (a clone uses it)"; continue; }
        for c in $(zfs get -H -o value clones "$sn" | tr ',' ' '); do
          if zfs destroy -r "$c"; then echo "destroyed the old disk $c (cloned from the retired $sn)"; else echo "kept $sn (zfs refused to destroy $c)"; continue 2; fi
        done
      fi
      if zfs destroy "$sn"; then echo "pruned $sn"; else echo "kept $sn (zfs refused the destroy: a hold)"; fi
    done
    ;;

  accept)
    [[ "$version" =~ $version_re ]] || die "'$version' is not a version (v<N> or YYYY-MM-DD): only versions are accepted"
    exists "$golden@$version" || die "$golden@$version does not exist"
    zfs set nixvm:accepted=on "$golden@$version"
    install -d -m 0755 "$publish"
    f=$(publish_file)
    printf '%s\n' "$golden@$version" > "$f.new"
    mv -f "$f.new" "$f"
    echo "accepted $golden@$version (the current version of $golden is $(current_of "$golden"))"
    ;;

  accepted)
    exists "$golden" || die "$golden does not exist"
    accepted_versions "$golden"
    ;;

  current)
    exists "$golden" || die "$golden does not exist"
    c=$(current_of "$golden")
    [ -n "$c" ] || die "$golden has no accepted version (nixvm-golden accept G@V)"
    echo "$c"
    ;;

  wait)
    exists "$golden" || die "$golden does not exist"
    [ -d "$publish" ] || die "no publish directory $publish (made by the first accept on this host)"
    # the watch first, then the check: an acceptance in between still wakes the loop
    coproc watch { exec inotifywait -m -e close_write,moved_to --format '%f' "$publish" 2>&1; }
    # shellcheck disable=SC2154 # watch_PID is set by bash's coproc
    wpid=$watch_PID
    exec {wfd}<&"${watch[0]}"
    trap 'kill "$wpid" 2>/dev/null || true' EXIT
    up=""
    while IFS= read -r line <&"$wfd"; do
      if [ "$line" = "Watches established." ]; then up=1; break; fi
    done
    [ -n "$up" ] || die "no watch on $publish (inotifywait)"
    while :; do
      c=$(current_of "$golden")
      if [ "$c" != "$have" ]; then echo "$c"; exit 0; fi
      IFS= read -r _ <&"$wfd" || die "the watch on $publish ended"
    done
    ;;

  *) die "usage: nixvm-golden open|close|rollback --golden G --date YYYY-MM-DD | closed G... | base G | prune --golden G --keep N [--tmp R] | accept G@V [--publish DIR] | accepted G | current G | wait G HAVE [--publish DIR]" ;;
esac
