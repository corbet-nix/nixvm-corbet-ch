# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-seat — a disk that FOLLOWS its golden (nixvm lib/layout.nix: a purpose with `clone = true`, e.g. a seat): it is a clone of the golden's CURRENT
# version (nixvm-golden current: the newest accepted version) and carries nothing of its own that must outlive a new version. When the golden moved on,
# the disk is made again from the current version; the disk it replaces is parked under the TEMPORARY area R (`vm/tmp`: not a node of the storage tree, not backed up, wipeable at any time). The last
# KEEP (default 3) old disks of D stay; when a further one arrives the oldest is destroyed, in the swap itself (no timer, no periodic job).
#
#   nixvm-seat follow --disk D --golden G --tmp R [--keep N] [--save FILE]...
#       at a COLD START of the disk's domains (the caller starts it before the hypervisor opens D): nothing when D already is a clone of the current
#       version or is HELD (nixvm-seat back); else a clone of the current version is prepared as D.next, D is renamed to R/<purpose>.<os>.<stamp>
#       (its snapshots go with it) and D.next becomes D. A step that fails puts the previous name back. A missing D is simply made.
#       REFUSED, nothing changed: D's device is open (fuser), a FILE exists (a hypervisor's saved session of the domain: its memory refers to D as it
#       is), D is not a clone of G, or G has no accepted version.
#   nixvm-seat back --disk D --tmp R [--keep N] [--save FILE]...
#       the newest old disk of D becomes D again and the disk it replaces is parked; D is then HELD (follow leaves it alone) until `release`.
#   nixvm-seat release --disk D
#       D follows its golden again (at the next cold start).
#   nixvm-seat tmp --disk D --tmp R
#       the old disks of D, oldest first: name, origin, used.
#   nixvm-seat status --disk D --golden G [--tmp R]
#       D's origin, the golden's current version, whether D is held; with --tmp the real cost of the old disks of D: how many, their own bytes, and the
#       bytes of the golden versions that ONLY those old disks keep alive.
# A parked disk is destroyed with `zfs destroy -r` (its snapshots go with it); a destroy that zfs refuses is reported and never fails the swap.
# `zfs`, `fuser` and `udevadm` are the host's (PATH). Exit 1 and a line starting with REFUSED on any refusal.
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
exists() { zfs list -H -o name "$1" >/dev/null 2>&1; }
ds_re='^[A-Za-z0-9_./:-]+$'
devroot=${NIXVM_SEAT_DEVROOT:-/dev/zvol}

verb=${1:-}; shift || true
disk=""; golden=""; tmp=""; keep=3; saves=()
while [ $# -gt 0 ]; do
  case "$1" in
    --disk) disk=$2; shift 2 ;;
    --golden) golden=$2; shift 2 ;;
    --tmp) tmp=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    --save) saves+=("$2"); shift 2 ;;
    *) die "unknown argument '$1'" ;;
  esac
done
[[ "$keep" =~ ^[1-9][0-9]*$ ]] || die "--keep '$keep' is not a positive number"
[[ "$disk" =~ $ds_re ]] || die "--disk '$disk' is not a dataset name"
case "$verb" in
  status) [ -z "$tmp" ] || [[ "$tmp" =~ $ds_re ]] || die "--tmp '$tmp' is not a dataset name" ;;
esac
case "$verb" in
  follow | status) [[ "$golden" =~ $ds_re ]] || die "--golden '$golden' is not a dataset name" ;;
esac
case "$verb" in
  follow | back | tmp) [[ "$tmp" =~ $ds_re ]] || die "--tmp '$tmp' is not a dataset name" ;;
esac
os=${disk##*/}
rest=${disk%/*}
purpose=${rest##*/}
prefix="$tmp/$purpose.$os."

origin_of() { zfs get -H -o value origin "$1"; }
held() { [ "$(zfs get -H -o value nixvm:hold "$disk")" = on ]; }
# the old disks of D, oldest first (the stamp sorts)
tmp_disks() {
  exists "$tmp" || return 0
  zfs list -H -o name -d 1 "$tmp" | while IFS= read -r n; do
    case "$n" in "$prefix"*) echo "$n" ;; esac
  done | sort
}
# the old disks of D beyond the newest $keep are destroyed (the oldest first); the caller has just parked one
trim() {
  local n all i
  mapfile -t all < <(tmp_disks)
  for ((i = 0; i + keep < ${#all[@]}; i++)); do
    n=${all[$i]}
    if zfs destroy -r "$n"; then echo "destroyed the old disk $n (beyond the newest $keep)"; else echo "left $n (zfs refused the destroy)" >&2; fi
  done
}
stamp() { date -u +%Y%m%d-%H%M%S; }
# the disk must be closed: no process has its device open, no saved session of its domains refers to it
closed_or_die() {
  local f dev
  for f in "${saves[@]}"; do
    [ ! -e "$f" ] || die "$f exists: a saved session of the domain refers to $disk as it is (restore it, shut the guest down, then start it cold)"
  done
  if [ -e "$devroot/$disk" ]; then
    command -v fuser >/dev/null || die "fuser is not on PATH: cannot tell whether $disk is open"
    dev=$(readlink -f "$devroot/$disk")
    if fuser -s "$dev" 2>/dev/null; then die "$disk is open ($dev): never under a running guest"; fi
  fi
}
# the device node under its new name gets its owner again (the udev rule keyed on the zvol's name)
settle() {
  command -v udevadm >/dev/null || return 0
  udevadm settle || true
  if [ -e "$devroot/$disk" ]; then
    udevadm trigger --action=change "$(readlink -f "$devroot/$disk")" || true
    udevadm settle || true
  fi
}

case "$verb" in
  follow)
    cur=$(nixvm-golden current "$golden") || die "$golden has no accepted version: $disk stays as it is"
    if ! exists "$disk"; then
      zfs clone "$cur" "$disk"
      settle
      echo "made $disk as a clone of $cur"
      exit 0
    fi
    origin=$(origin_of "$disk")
    if held; then
      echo "$disk is held on $origin (nixvm-seat back): it does not follow $cur until nixvm-seat release"
      exit 0
    fi
    if [ "$origin" = "$cur" ]; then
      echo "$disk already follows $cur"
      exit 0
    fi
    [[ "$origin" == "$golden@"* ]] || die "$disk is not a clone of $golden (origin $origin): decide by hand"
    closed_or_die
    next="$disk.next"
    if exists "$next"; then
      # a run that stopped after preparing it: reuse it only when it is exactly the clone this run would make
      [ "$(origin_of "$next")" = "$cur" ] || die "$next exists and is not a clone of $cur: decide by hand"
      [ -z "$(zfs list -H -t snapshot -o name -d 1 "$next")" ] || die "$next has snapshots: decide by hand"
    else
      zfs clone "$cur" "$next"
    fi
    exists "$tmp" || zfs create -o canmount=off "$tmp"
    k="$prefix$(stamp)"
    ! exists "$k" || die "$k exists already: run again in a second"
    zfs rename "$disk" "$k" || die "renaming $disk to $k failed: $disk is unchanged ($next stays prepared)"
    if ! zfs rename "$next" "$disk"; then
      zfs rename "$k" "$disk" || die "renaming $next to $disk failed AND $k could not be renamed back: put $k back as $disk by hand"
      die "renaming $next to $disk failed: $disk is back as it was ($next stays prepared)"
    fi
    zfs set "nixvm:tmp-from=$disk" "$k" || true
    settle
    echo "followed $disk: now a clone of $cur; the disk on $origin is parked as $k"
    trim
    ;;

  back)
    exists "$disk" || die "$disk does not exist"
    k=$(tmp_disks | tail -n1)
    [ -n "$k" ] || die "$disk has no old disk under $tmp"
    closed_or_die
    exists "$tmp" || die "$tmp does not exist"
    nk="$prefix$(stamp)"
    ! exists "$nk" || die "$nk exists already: run again in a second"
    was=$(origin_of "$disk")
    zfs rename "$disk" "$nk" || die "renaming $disk to $nk failed: nothing changed"
    if ! zfs rename "$k" "$disk"; then
      zfs rename "$nk" "$disk" || die "renaming $k to $disk failed AND $nk could not be renamed back: put $nk back as $disk by hand"
      die "renaming $k to $disk failed: $disk is back as it was"
    fi
    zfs set "nixvm:tmp-from=$disk" "$nk" || true
    zfs set nixvm:hold=on "$disk"
    settle
    trim_note=$(trim)
    echo "$disk is back on $(origin_of "$disk") (it was parked as $k); the disk on $was is parked as $nk; $disk is HELD until nixvm-seat release"
    [ -z "$trim_note" ] || echo "$trim_note"
    ;;

  release)
    exists "$disk" || die "$disk does not exist"
    zfs inherit nixvm:hold "$disk"
    echo "$disk follows its golden again (at its next cold start)"
    ;;

  tmp)
    tmp_disks | while IFS= read -r n; do
      printf '%s\t%s\t%s\n' "$n" "$(zfs get -H -o value origin "$n")" "$(zfs get -H -o value used "$n")"
    done
    ;;

  status)
    exists "$disk" || die "$disk does not exist"
    cur=$(nixvm-golden current "$golden" 2>/dev/null || echo none)
    printf 'disk\t%s\norigin\t%s\ncurrent\t%s\nheld\t%s\n' "$disk" "$(origin_of "$disk")" "$cur" "$(held && echo yes || echo no)"
    if [ -n "$tmp" ]; then
      # the real cost: the old disks' own bytes plus the golden versions that nothing but old disks (or their snapshots) uses
      n=0; own=0; alive=0
      declare -A seen=()
      while IFS= read -r t; do
        [ -n "$t" ] || continue
        n=$((n + 1))
        own=$((own + $(zfs get -H -p -o value used "$t")))
        o=$(origin_of "$t")
        [ "$o" != - ] || continue
        [ -z "${seen[$o]:-}" ] || continue
        seen[$o]=1
        only=1
        for c in $(zfs get -H -o value clones "$o" | tr ',' ' '); do
          [ "$c" = - ] || [[ "$c" == "$tmp/"* ]] || only=0
        done
        [ "$only" = 0 ] || alive=$((alive + $(zfs get -H -p -o value used "$o")))
      done < <(tmp_disks)
      printf 'tmp-disks\t%s\ntmp-bytes\t%s\ntmp-golden-bytes\t%s\ntmp-total-bytes\t%s\n' "$n" "$own" "$alive" "$((own + alive))"
    fi
    ;;

  *) die "usage: nixvm-seat follow --disk D --golden G --tmp R [--keep N] [--save FILE]... | back --disk D --tmp R [--keep N] [--save FILE]... | release --disk D | tmp --disk D --tmp R | status --disk D --golden G [--tmp R]" ;;
esac
