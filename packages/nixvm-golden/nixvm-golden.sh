# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-golden — the versions of a golden VM image (nixvm lib/layout.nix). A golden's VERSIONS are its snapshots: `@v<N>` (hand-cut, kept as they
# are) and `@YYYY-MM-DD` (the daily update: one version per day the update passes). Between runs a golden is readonly=on.
#
# THE DAILY UPDATE, in place (the caller boots the golden itself between `open` and `close` and tests a clone of the new version before `finish`):
#   nixvm-golden open --golden G --pre NAME
#       the rollback point G@NAME, then readonly=off. REFUSED when G@NAME exists (an earlier run did not end: `rollback` first) or G is not readonly.
#   nixvm-golden close --golden G --pre NAME --version YYYY-MM-DD
#       readonly=on, then the version G@<date>. REFUSED unless G@NAME is G's newest snapshot and G@<date> does not exist.
#   nixvm-golden finish --golden G --pre NAME --version YYYY-MM-DD
#       the version stays, the rollback point goes. REFUSED unless G@<date> exists, is newer than G@NAME, and G is readonly.
#   nixvm-golden rollback --golden G --pre NAME [--version YYYY-MM-DD]
#       back to G@NAME: the run's version (when given and newer than G@NAME) is destroyed, `zfs rollback G@NAME` (the rollback point is then the
#       newest snapshot), G@NAME destroyed, readonly=on. REFUSED, nothing changed, when a snapshot newer than G@NAME is not the run's version, or
#       a clone stands on one (the caller destroys its test clone first). Never `zfs rollback -r`. Without G@NAME: readonly=on, nothing else.
#   nixvm-golden closed --pre NAME G...
#       exit 0 when every G is readonly and has no G@NAME, else 1 and the reason: the backup plan's pre-snapshot command, so a daily backup
#       snapshot never lands between a rollback point and its rollback (a run that is open, or one that died).
#
#   nixvm-golden base GOLDEN
#       print the golden's newest VERSION (a clone is made from a version).
#   nixvm-golden prune --golden G --keep N
#       RETENTION of the dated versions: keep the newest N and every one a clone uses; a held one stays (zfs refuses). `@v<N>` are never pruned.
# `zfs` is the one on PATH (the host's). Exit 1 and a line starting with REFUSED on any refusal.
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
nodeps() { local d; d=$(zfs get -H -o value clones "$1" 2>/dev/null || echo -); [ "$d" = - ] || [ -z "$d" ]; }
exists() { zfs list -H -o name "$1" >/dev/null 2>&1; }
ds_re='^[A-Za-z0-9_./:-]+$'
snap_re='^[A-Za-z0-9_.:-]+$'
dated_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
version_re='^(v[0-9]+|[0-9]{4}-[0-9]{2}-[0-9]{2})$'
# the snapshots of $1, oldest first, as "name<TAB>createtxg"
snaps() { zfs list -H -p -t snapshot -o name,createtxg -s createtxg -d 1 "$1"; }
newest() { snaps "$1" | tail -n1 | cut -f1; }
ro() { [ "$(zfs get -H -o value readonly "$1")" = on ]; }

verb=${1:-}; shift || true
golden=""; pre=""; ver=""; keep=""; goldens=()
while [ $# -gt 0 ]; do
  case "$1" in
    --golden) golden=$2; shift 2 ;;
    --pre) pre=$2; shift 2 ;;
    --version) ver=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    -*) die "unknown argument '$1'" ;;
    *) if [ "$verb" = base ] && [ -z "$golden" ]; then golden=$1; elif [ "$verb" = closed ]; then goldens+=("$1"); else die "unknown argument '$1'"; fi; shift ;;
  esac
done
case "$verb" in
  closed) [ "${#goldens[@]}" -gt 0 ] || die "closed needs at least one golden" ;;
  *) [[ "$golden" =~ $ds_re ]] || die "the golden '$golden' is not a dataset name" ;;
esac
case "$verb" in open | close | finish | rollback | closed) [[ "$pre" =~ $snap_re ]] || die "--pre '$pre' is not a snapshot name" ;; esac
case "$verb" in
  close | finish) [[ "$ver" =~ $dated_re ]] || die "--version '$ver' is not YYYY-MM-DD" ;;
  rollback) [ -z "$ver" ] || [[ "$ver" =~ $dated_re ]] || die "--version '$ver' is not YYYY-MM-DD" ;;
esac
[[ "$pre" =~ $version_re ]] && die "--pre '$pre' has the form of a version"

case "$verb" in
  base)
    v=$(snaps "$golden" | cut -f1 | awk -F@ -v re="$version_re" '$2 ~ re' | tail -n1)
    [ -n "$v" ] || die "$golden has no version"
    echo "$v"
    ;;

  open)
    exists "$golden@$pre" && die "$golden@$pre exists: an earlier run did not end (nixvm-golden rollback first)"
    ro "$golden" || die "$golden is not readonly: it is open already"
    zfs snapshot "$golden@$pre"
    zfs set readonly=off "$golden"
    echo "opened $golden (rollback point $golden@$pre)"
    ;;

  close)
    exists "$golden@$pre" || die "$golden@$pre does not exist: $golden was not opened"
    [ "$(newest "$golden")" = "$golden@$pre" ] || die "$golden@$pre is not $golden's newest snapshot ($(newest "$golden")): not closing"
    exists "$golden@$ver" && die "$golden@$ver exists"
    zfs set readonly=on "$golden"
    zfs snapshot "$golden@$ver"
    echo "closed $golden as $golden@$ver"
    ;;

  finish)
    exists "$golden@$ver" || die "$golden@$ver does not exist"
    exists "$golden@$pre" || die "$golden@$pre does not exist"
    ro "$golden" || die "$golden is not readonly: close it first"
    [ "$(zfs get -H -p -o value createtxg "$golden@$ver")" -gt "$(zfs get -H -p -o value createtxg "$golden@$pre")" ] || die "$golden@$ver is not newer than $golden@$pre"
    zfs destroy "$golden@$pre"
    echo "kept $golden@$ver"
    ;;

  rollback)
    if ! exists "$golden@$pre"; then
      ro "$golden" || { zfs set readonly=on "$golden"; echo "$golden had no rollback point: set readonly"; }
      echo "nothing to roll back on $golden"
      exit 0
    fi
    ptxg=$(zfs get -H -p -o value createtxg "$golden@$pre")
    later=()
    while IFS=$'\t' read -r sn txg; do
      [ "$txg" -gt "$ptxg" ] || continue
      [ -n "$ver" ] && [ "$sn" = "$golden@$ver" ] || die "$sn is newer than the rollback point and not this run's version: decide by hand"
      nodeps "$sn" || die "a clone stands on $sn: destroy the test clone first"
      later+=("$sn")
    done < <(snaps "$golden")
    for sn in "${later[@]}"; do zfs destroy "$sn"; echo "destroyed $sn"; done
    zfs rollback "$golden@$pre"
    zfs destroy "$golden@$pre"
    zfs set readonly=on "$golden"
    echo "rolled $golden back to the state before the run"
    ;;

  closed)
    open=0
    for g in "${goldens[@]}"; do
      [[ "$g" =~ $ds_re ]] || die "the golden '$g' is not a dataset name"
      if exists "$g@$pre"; then echo "$g@$pre exists: a run is open or did not end" >&2; open=1; fi
      if ! ro "$g"; then echo "$g is not readonly" >&2; open=1; fi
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

  *) die "usage: nixvm-golden open|close|finish|rollback --golden G --pre NAME [--version YYYY-MM-DD] | closed --pre NAME G... | base G | prune --golden G --keep N" ;;
esac
