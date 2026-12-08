# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-golden — the versions of a golden VM image (nixvm lib/layout.nix: a golden's versions are its snapshots @v<N>).
#
#   nixvm-golden base GOLDEN
#       print the golden's NEWEST snapshot (a version, or a later snapshot of a backup plan: the same data, a golden is never written). A clone that is
#       to become the next version is made from this snapshot.
#   nixvm-golden accept --golden GOLDEN --clone CLONE --candidate SNAP --version vN [--sidecars DIR]
#       CLONE (a clone of a snapshot of GOLDEN, its BASE, with the new version on it as CLONE@SNAP) becomes GOLDEN's next version vN, WITHOUT copying a
#       block: SNAP is renamed to vN, CLONE is promoted (it takes GOLDEN's snapshots up to the base, with their holds and their clones), the old GOLDEN,
#       then an empty clone of the base, is destroyed, and CLONE takes GOLDEN's name, local properties and readonly=on. Every snapshot keeps its name
#       and guid, so backup mirrors and incremental sends between versions go on. With --sidecars, DIR/SNAP (per-version files, e.g. firmware state)
#       becomes DIR/vN.
#       Why not send/receive: a send whose from-snapshot is the clone's ORIGIN is a clone stream, and zfs receive refuses it into an existing dataset
#       ("destination exists"); only a full stream, a copy of the whole image, would do.
#       REFUSED, never forced, before any change: vN not above every version; a version after the base; the golden written since the base; a snapshot
#       after the base that is not a backup plan's (name YYYY-MM-DD-HHMMSS) or has a clone; a snapshot of CLONE other than SNAP with a clone. After the
#       promote, an old golden that is not an empty clone of the base is promoted back and nothing is destroyed.
#   nixvm-golden prune --golden GOLDEN [--keep N] [--updater CLONE] [--sidecars DIR]
#       RETENTION: keep the newest N (default 3) versions and every version a clone uses; a held version stays (zfs refuses). With --updater, CLONE is
#       destroyed when no clone stands on any of its snapshots. With --sidecars, the files of every destroyed version go, and stale DIR/cand-* entries
#       whose snapshot is gone.
# `zfs` is the one on PATH (the host's). Exit 1 and a line starting with REFUSED on any refusal.
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
nodeps() { local d; d=$(zfs get -H -o value clones "$1" 2>/dev/null || echo -); [ "$d" = - ] || [ -z "$d" ]; }
ds_re='^[A-Za-z0-9_./:-]+$'
snap_re='^[A-Za-z0-9_.:-]+$'
daily_re='@[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}$'

verb=${1:-}; shift || true
golden=""; clone=""; cand=""; ver=""; sidecars=""; keep=3; updater=""
while [ $# -gt 0 ]; do
  case "$1" in
    --golden) golden=$2; shift 2 ;;
    --clone) clone=$2; shift 2 ;;
    --candidate) cand=$2; shift 2 ;;
    --version) ver=$2; shift 2 ;;
    --sidecars) sidecars=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    --updater) updater=$2; shift 2 ;;
    *) if [ "$verb" = base ] && [ -z "$golden" ]; then golden=$1; shift; else die "unknown argument '$1'"; fi ;;
  esac
done
[[ "$golden" =~ $ds_re ]] || die "the golden '$golden' is not a dataset name"

case "$verb" in
  base)
    newest=$(zfs list -H -t snapshot -o name -s createtxg -d 1 "$golden" | tail -n1)
    [ -n "$newest" ] || die "$golden has no snapshot"
    echo "$newest"
    ;;

  accept)
    [[ "$clone" =~ $ds_re ]] || die "the clone '$clone' is not a dataset name"
    [[ "$cand" =~ $snap_re ]] || die "the candidate '$cand' is not a snapshot name"
    [[ "$ver" =~ ^v([0-9]+)$ ]] || die "the version '$ver' is not v<N>"
    n="${BASH_REMATCH[1]}"
    zfs list -H -t snapshot -o name "$clone@$cand" >/dev/null 2>&1 || die "$clone@$cand does not exist"
    base=$(zfs get -H -o value origin "$clone")
    case "$base" in "$golden@"*) ;; *) die "$clone is not a clone of a snapshot of $golden (origin $base)" ;; esac
    basesnap="${base#*@}"
    [ "$(zfs get -H -p -o value "written@$basesnap" "$golden")" = 0 ] || die "$golden was written since $base"
    basetxg=$(zfs get -H -p -o value createtxg "$base")
    while read -r sn txg; do
      if [[ "$sn" =~ @v([0-9]+)$ ]]; then
        [ "$n" -gt "${BASH_REMATCH[1]}" ] || die "$ver is not above the existing version $sn"
        [ "$txg" -le "$basetxg" ] || die "$golden moved on since $clone was made from $base (the version $sn came after it)"
      elif [ "$txg" -gt "$basetxg" ]; then
        [[ "$sn" =~ $daily_re ]] || die "$sn after $base is neither a version nor a backup plan's snapshot"
        nodeps "$sn" || die "a clone stands on $sn"
      fi
    done < <(zfs list -H -p -t snapshot -o name,createtxg -d 1 "$golden")
    others=()
    while read -r sn; do
      [ "$sn" = "$clone@$cand" ] && continue
      nodeps "$sn" || die "a clone stands on $sn"
      others+=("$sn")
    done < <(zfs list -H -t snapshot -o name -d 1 "$clone")
    if [ -n "$sidecars" ]; then
      [ -d "$sidecars/$cand" ] || die "$sidecars/$cand does not exist"
      [ ! -e "$sidecars/$ver" ] || die "$sidecars/$ver exists"
    fi
    mapfile -t props < <(zfs get -H -s local -o property,value all "$golden" | awk -F'\t' '$1 != "volsize" { print $1 "=" $2 }')
    # ---- the changes
    for sn in "${others[@]}"; do zfs destroy "$sn"; echo "destroyed $sn (the clone's own, not a version)"; done
    zfs rename "$clone@$cand" "$clone@$ver"
    if ! zfs promote "$clone"; then
      zfs rename "$clone@$ver" "$clone@$cand"
      die "zfs promote $clone failed; nothing else changed"
    fi
    ok=1
    [ "$(zfs get -H -o value origin "$golden")" = "$clone@$basesnap" ] || ok=0
    [ "$(zfs get -H -p -o value written "$golden")" = 0 ] || ok=0
    while read -r sn; do
      [[ "$sn" =~ $daily_re ]] || ok=0
      nodeps "$sn" || ok=0
    done < <(zfs list -H -t snapshot -o name -d 1 "$golden")
    if [ "$ok" != 1 ]; then
      zfs promote "$golden" && zfs rename "$clone@$ver" "$clone@$cand"
      die "after the promote $golden was not an empty clone of $clone@$basesnap: promoted back, nothing destroyed"
    fi
    zfs destroy -r "$golden"
    zfs rename "$clone" "$golden"
    for pv in "${props[@]}"; do zfs set "$pv" "$golden"; done
    zfs set readonly=on "$golden"
    echo "accepted $clone@$cand as $golden@$ver (promoted, nothing copied; the golden's line goes on from $base)"
    if [ -n "$sidecars" ]; then mv -T "$sidecars/$cand" "$sidecars/$ver"; echo "its sidecar files are $sidecars/$ver"; fi
    ;;

  prune)
    [[ "$keep" =~ ^[1-9][0-9]*$ ]] || die "--keep '$keep' is not a positive number"
    if [ -n "$updater" ]; then
      [[ "$updater" =~ $ds_re ]] || die "the updater '$updater' is not a dataset name"
      if zfs list -H -o name "$updater" >/dev/null 2>&1; then
        free=1
        while read -r sn; do nodeps "$sn" || free=0; done < <(zfs list -H -t snapshot -o name -d 1 "$updater")
        if [ "$free" = 1 ]; then zfs destroy -r "$updater"; echo "destroyed the updater $updater"; fi
      fi
    fi
    mapfile -t vers < <(zfs list -H -t snapshot -o name -d 1 "$golden" | grep -E '@v[0-9]+$' | awk -F'@v' '{ print $2 "\t" $0 }' | sort -n -r | cut -f2 || true)
    i=0
    for sn in "${vers[@]}"; do
      i=$((i + 1))
      [ "$i" -gt "$keep" ] || { echo "kept $sn (one of the newest $keep)"; continue; }
      nodeps "$sn" || { echo "kept $sn (a clone uses it)"; continue; }
      if zfs destroy "$sn"; then
        echo "pruned $sn"
        if [ -n "$sidecars" ]; then rm -rf "${sidecars:?}/${sn##*@}"; fi
      else
        echo "kept $sn (zfs refused the destroy: a hold)"
      fi
    done
    if [ -n "$sidecars" ] && [ -n "$updater" ]; then
      for b in "$sidecars"/cand-*; do
        [ -d "$b" ] || continue
        zfs list -H -t snapshot -o name "$updater@${b##*/}" >/dev/null 2>&1 || { rm -rf "$b"; echo "removed the stale candidate files $b"; }
      done
    fi
    ;;

  *) die "usage: nixvm-golden base GOLDEN | accept --golden G --clone C --candidate SNAP --version vN [--sidecars DIR] | prune --golden G [--keep N] [--updater C] [--sidecars DIR]" ;;
esac
