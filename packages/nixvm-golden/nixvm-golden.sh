# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-golden — the versions of a golden VM image (nixvm lib/layout.nix). A golden's VERSIONS are its snapshots: `@v<N>` (hand-cut, kept as they
# are) and `@YYYY-MM-DD` (the daily update's FREEZE: the golden as it was before that day's update). Between runs a golden is readonly=on.
#
# THE DAILY UPDATE: freeze, then update (the caller boots the golden itself between `open` and `close`, updates it and verifies it in place):
#   nixvm-golden open --golden G --date YYYY-MM-DD
#       the freeze G@<date> (the way back), then readonly=off; the result of the update IS the new golden (its head). A second run of the same day
#       reuses G@<date> when nothing was written since it (written@<date> = 0: an earlier run of the day was rolled back) and is REFUSED when
#       something was (the day's update already ran). REFUSED when G is not readonly (a run is open) or G@<date> exists but is not the newest snapshot.
#   nixvm-golden close --golden G --date YYYY-MM-DD
#       readonly=on: the updated head is the new golden. REFUSED unless G@<date> is G's newest snapshot (nothing slipped in during the run).
#   nixvm-golden rollback --golden G --date YYYY-MM-DD
#       back to the freeze: `zfs rollback G@<date>` (never -r: it works only while the freeze is the newest snapshot), readonly=on. The freeze stays
#       (it is the golden as it was, a version like any other). REFUSED, nothing changed, when a snapshot newer than G@<date> exists.
#   nixvm-golden closed G...
#       exit 0 when every G is readonly, else 1 and the reason: the backup plan's pre-snapshot command, so a backup snapshot never lands while a
#       run has a golden open (it would stand between the freeze and a rollback).
#
# A clone is always made from a version, never from the head: clones run one update behind (the next run's freeze makes today's result a version).
#   nixvm-golden base GOLDEN
#       print the golden's newest VERSION.
#   nixvm-golden prune --golden G --keep N
#       RETENTION of the dated versions: keep the newest N and every one a clone uses; a held one stays (zfs refuses). `@v<N>` are never pruned.
# `zfs` is the one on PATH (the host's). Exit 1 and a line starting with REFUSED on any refusal.
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
nodeps() { local d; d=$(zfs get -H -o value clones "$1" 2>/dev/null || echo -); [ "$d" = - ] || [ -z "$d" ]; }
exists() { zfs list -H -o name "$1" >/dev/null 2>&1; }
ds_re='^[A-Za-z0-9_./:-]+$'
dated_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
version_re='^(v[0-9]+|[0-9]{4}-[0-9]{2}-[0-9]{2})$'
# the snapshots of $1, oldest first, as "name<TAB>createtxg"
snaps() { zfs list -H -p -t snapshot -o name,createtxg -s createtxg -d 1 "$1"; }
newest() { snaps "$1" | tail -n1 | cut -f1; }
ro() { [ "$(zfs get -H -o value readonly "$1")" = on ]; }

verb=${1:-}; shift || true
golden=""; day=""; keep=""; goldens=()
while [ $# -gt 0 ]; do
  case "$1" in
    --golden) golden=$2; shift 2 ;;
    --date) day=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    -*) die "unknown argument '$1'" ;;
    *) if [ "$verb" = base ] && [ -z "$golden" ]; then golden=$1; elif [ "$verb" = closed ]; then goldens+=("$1"); else die "unknown argument '$1'"; fi; shift ;;
  esac
done
case "$verb" in
  closed) [ "${#goldens[@]}" -gt 0 ] || die "closed needs at least one golden" ;;
  *) [[ "$golden" =~ $ds_re ]] || die "the golden '$golden' is not a dataset name" ;;
esac
case "$verb" in open | close | rollback) [[ "$day" =~ $dated_re ]] || die "--date '$day' is not YYYY-MM-DD" ;; esac
written_since() { zfs get -H -p -o value "written@$day" "$golden"; }

case "$verb" in
  base)
    v=$(snaps "$golden" | cut -f1 | awk -F@ -v re="$version_re" '$2 ~ re' | tail -n1)
    [ -n "$v" ] || die "$golden has no version"
    echo "$v"
    ;;

  open)
    ro "$golden" || die "$golden is not readonly: a run is open (nixvm-golden rollback first)"
    if exists "$golden@$day"; then
      [ "$(newest "$golden")" = "$golden@$day" ] || die "$golden@$day exists but is not the newest snapshot ($(newest "$golden")): decide by hand"
      [ "$(written_since)" = 0 ] || die "$golden@$day exists and $golden changed since: the update of $day already ran"
      zfs set readonly=off "$golden"
      echo "opened $golden (the freeze $golden@$day of an earlier run of the day, nothing written since)"
    else
      zfs snapshot "$golden@$day"
      zfs set readonly=off "$golden"
      echo "opened $golden (froze $golden@$day)"
    fi
    ;;

  close)
    exists "$golden@$day" || die "$golden@$day does not exist: $golden was not opened"
    [ "$(newest "$golden")" = "$golden@$day" ] || die "$golden@$day is not $golden's newest snapshot ($(newest "$golden")): not closing"
    zfs set readonly=on "$golden"
    echo "closed $golden: the updated head is the new golden (the way back stays $golden@$day)"
    ;;

  rollback)
    exists "$golden@$day" || die "$golden@$day does not exist: nothing to roll back to"
    [ "$(newest "$golden")" = "$golden@$day" ] || die "$(newest "$golden") is newer than the freeze $golden@$day: decide by hand"
    zfs rollback "$golden@$day"
    zfs set readonly=on "$golden"
    echo "rolled $golden back to $golden@$day"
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
      nodeps "$sn" || { echo "kept $sn (a clone uses it)"; continue; }
      if zfs destroy "$sn"; then echo "pruned $sn"; else echo "kept $sn (zfs refused the destroy: a hold)"; fi
    done
    ;;

  *) die "usage: nixvm-golden open|close|rollback --golden G --date YYYY-MM-DD | closed G... | base G | prune --golden G --keep N" ;;
esac
