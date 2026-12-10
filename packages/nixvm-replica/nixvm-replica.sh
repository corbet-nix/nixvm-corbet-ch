# SPDX-License-Identifier: MIT OR Apache-2.0
# shellcheck shell=bash
# nixvm-replica — a golden received from the one host its updates run on (nixvm lib/layout.nix `update.host`). The replica host PULLS: it knows when the
# source is in reach, the source does not know where a roaming host is. Only ACCEPTED versions travel (nixvm-golden accepted), each as an incremental
# stream from the previous one (`zfs send -i`, so the source's other snapshots, its backup snapshots, never arrive), received without -F: a replica
# that diverged from its source is refused, never overwritten. A received version is accepted here too (nixvm-golden accept: the event the local
# seats' next cold start and any local waiter see). The replica is never written otherwise: no update runs here.
#
#   nixvm-replica pull --from SSH --golden G [--remote-golden RG] [--publish DIR]
#       receive every accepted version of RG (default: G) the replica does not have yet. A missing G is received in full from the source's current
#       version. REFUSED: the replica's newest snapshot is not the source's (other guid or unknown there), or its head was written since.
#   nixvm-replica follow --from SSH --golden G [--remote-golden RG] [--publish DIR]
#       pull, then block on the source's next acceptance (`nixvm-golden wait` over the same ssh), pull again; ends with exit 0 when the connection
#       ends (the next network event starts it again). No timer, no retry loop.
# SSH is an ssh destination the host's ssh configuration resolves (user, key, proxy). `zfs` is the host's (PATH).
set -euo pipefail

die() { echo "REFUSED: $*" >&2; exit 1; }
exists() { zfs list -H -o name "$1" >/dev/null 2>&1; }
ds_re='^[A-Za-z0-9_./:-]+$'
ssh_cmd=${NIXVM_REPLICA_SSH:-ssh}

verb=${1:-}; shift || true
from=""; golden=""; remote=""; publish=/run/nixvm-golden
while [ $# -gt 0 ]; do
  case "$1" in
    --from) from=$2; shift 2 ;;
    --golden) golden=$2; shift 2 ;;
    --remote-golden) remote=$2; shift 2 ;;
    --publish) publish=$2; shift 2 ;;
    *) die "unknown argument '$1'" ;;
  esac
done
[ -n "$remote" ] || remote=$golden
[[ "$golden" =~ $ds_re ]] || die "--golden '$golden' is not a dataset name"
[[ "$remote" =~ $ds_re ]] || die "--remote-golden '$remote' is not a dataset name"
[[ "$from" =~ ^[A-Za-z0-9_.@:-]+$ ]] || die "--from '$from' is not an ssh destination"

on_source() { "$ssh_cmd" -o BatchMode=yes "$from" "$@"; }

pull() {
  local acc all base prev v lguid rguid n
  acc=$(on_source nixvm-golden accepted "$remote") || die "cannot ask $from for the accepted versions of $remote"
  [ -n "$acc" ] || die "$from has no accepted version of $remote"
  if ! exists "$golden"; then
    v=$(tail -n1 <<< "$acc")
    echo "receiving $v in full into $golden"
    on_source zfs send "$v" | zfs receive -u "$golden"
    zfs set readonly=on "$golden"
    nixvm-golden accept "$golden@${v#*@}" --publish "$publish"
    return 0
  fi
  [ "$(zfs get -H -o value readonly "$golden")" = on ] || die "$golden is not readonly: a replica is never opened"
  base=$(zfs list -H -t snapshot -o name -s createtxg -d 1 "$golden" | tail -n1)
  [ -n "$base" ] || die "$golden has no snapshot to continue from"
  base=${base#*@}
  [ "$(zfs get -H -p -o value "written@$base" "$golden")" = 0 ] || die "$golden was written since its newest snapshot @$base: it diverged from $from"
  lguid=$(zfs get -H -o value guid "$golden@$base")
  rguid=$(on_source zfs get -H -o value guid "$remote@$base" 2>/dev/null) || die "$from has no $remote@$base: no common version to continue from"
  [ "$lguid" = "$rguid" ] || die "$golden@$base and $from's $remote@$base differ (guid $lguid / $rguid): not the same version"
  # the base itself is accepted here once the source accepted it (before the newer ones: the last event names the current version)
  if grep -qxF "$remote@$base" <<< "$acc" && [ "$(zfs get -H -o value nixvm:accepted "$golden@$base")" != on ]; then
    nixvm-golden accept "$golden@$base" --publish "$publish"
  fi
  # the source's accepted versions after the base, in the source's order
  all=$(on_source zfs list -H -t snapshot -o name -s createtxg -d 1 "$remote") || die "cannot list $from's $remote"
  prev=$base
  n=0
  while IFS= read -r v; do
    v=${v#*@}
    grep -qxF "$remote@$v" <<< "$acc" || continue
    echo "receiving $remote@$v (incremental from @$prev)"
    on_source zfs send -i "$remote@$prev" "$remote@$v" | zfs receive -u "$golden"
    nixvm-golden accept "$golden@$v" --publish "$publish"
    prev=$v
    n=$((n + 1))
  done < <(awk -v b="$remote@$base" 'f { print } $0 == b { f = 1 }' <<< "$all")
  echo "$golden: $n version(s) received; current: $(nixvm-golden current "$golden" 2>/dev/null || echo none)"
}

case "$verb" in
  pull) pull ;;
  follow)
    while :; do
      pull
      rc=$(on_source nixvm-golden current "$remote") || { echo "the connection to $from ended: the next network event resumes"; exit 0; }
      if ! on_source nixvm-golden wait "$remote" "$rc" >/dev/null; then
        echo "the connection to $from ended: the next network event resumes"
        exit 0
      fi
    done
    ;;
  *) die "usage: nixvm-replica pull|follow --from SSH --golden G [--remote-golden RG] [--publish DIR]" ;;
esac
