# modules/layout — the VM tree of a host

Every VM disk of a host is `<pool>/<root>/<purpose>/<os>` (`root` defaults to `vm`) and is named `<purpose>.<os>.vm.<host label>`. A purpose says
what the disk is for (`golden`, `headless`, `gpu`, `dev-<N>`, `test-a`, `cache`, `inputs`, ...), the os what boots from it. A fleet declares its VMs
once, as facts (`nixvm.layout.facts`: hosts, disk rows, backup), and reads everything else from `nixvm.layout.resolved` (`lib/layout.nix`):

| `resolved.` | what |
|---|---|
| `dataset p o`, `zvol p o`, `dir p`, `golden o`, `root` | the paths of a row, a purpose's filesystem, the tree |
| `follows` | the clone rows that follow their golden here (not runtime): disk, golden, the `tmp` hull and the number of old disks it holds (`keep`), the unit `nixvm-follow-<purpose>-<os>` |
| `updateHost`, `isUpdateHost`, `replicas`, `sources`, `sendAs` | the one host goldens are updated on; the goldens this host receives from it (`nixvm-replica-<os>`); on the update host, the goldens others receive and the account they pull as |
| `hostName p o`, `serviceName p o` | `p.o.vm.<label>`, `p-o-vm-<label>` |
| `row p o`, `disks` | the facts of a row, all rows of the host |
| `catalog` | the tree's dataset declarations (nixfs catalog shape): the root, one filesystem per purpose, every non-runtime row, the `tmp` hull when a clone follows; goldens readonly |
| `backupSources`, `backupCatalog` | source -> mirror (`<backup.root>/<purpose>`) per backed-up purpose, and the mirrors' declarations (receive-created) |
| `udevRules` | one line per zvol row with an `owner` (the module installs them) |

The same functions are `lib.layout` of the flake (`(nixvm.lib.layout facts "host")`), for a plane that has no NixOS module system (a distro host via
system-manager, a Home Manager module, a pure dataset catalog).

## The OS rule: one row per operating system

A fleet that runs the same kinds of VM for every operating system declares them as a rule instead of a disk list:

| Fact | What it says |
|---|---|
| `purposes` | the purposes in order; `required = true` means every OS row must have it on each of its hosts; the other fields (`kind`, `runtime`, `owner`, `clone`) are the defaults of every disk of that purpose |
| `os` | one row per operating system: `os`, `hosts`, and `disks.<purpose>` with a disk row's fields (`hosts` defaults to the OS row's). An OS with a VM configuration carries its fields (`uuid`, `smbios`, `cards`, `diskSerial`, `tpm`, `uefi`) directly in the row; every disk of that OS then boots with it (`resolved.board`, `resolved.uefiVars <os>`) |
| `exceptions` | a required purpose an OS row does not have, with its `reason`; `domains` lists domains a row names that no module defines because of it |

The library derives the disk rows from them, for each purpose in order and for each OS row in order. `osErrors` checks both directions, and the module asserts the result:

- every OS row has every required purpose on each of its hosts, or an exception names it;
- no disk row sits beside the OS rows;
- no OS row uses a purpose outside `purposes`;
- no exception names an unknown OS or purpose;
- no exception is stale (the disk it excuses exists).

With `nixvm.layout.domains` set (each consumer module adds the domains it defines), every defined domain must be listed by a row, and every listed domain must be defined or named by an exception. Tested by `checks/layout-checks.nix` (`os-rule/*`).

## Versions of a golden: freeze, then update

A golden's versions are its snapshots: `@v<N>` (cut by hand earlier; the tool never prunes them) and `@YYYY-MM-DD` (the daily FREEZE: the golden as
it was before that day's update). Between runs a golden is `readonly=on`. The daily update is a pipeline on the golden ITSELF, driven by the
consumer; its root steps are `nixvm-golden`:

1. `open --date <today>`: the freeze `@<today>` (the way back), then `readonly=off`. A second run of the same day reuses the freeze when the golden
   still holds exactly it (an earlier run of the day was rolled back) and is refused when it does not (the day's update already ran);
2. the consumer boots the golden itself, installs the updates, shuts it down, and VERIFIES IT IN PLACE (the golden boots again to the consumer's
   facts check);
3. `close`: `readonly=on`; the updated head IS the new golden (refused when a snapshot newer than the freeze differs from it);
4. on any failure instead: `rollback` returns the golden to the freeze's content (`zfs rollback` without `-r`, so nothing can be lost) and sets
   `readonly=on`; the freeze stays, a version like any other.

A snapshot newer than the freeze that holds exactly the freeze (nothing written since it, nothing freed: the same referenced bytes) is harmless: in
practice the backup snapshot taken between two runs of the same day while the golden was closed. The runs reuse the freeze across it, close over it
and roll back to it (it is then the newest snapshot with the freeze's content); a newer snapshot that differs from the freeze is refused.

**A clone is made from a version, never from the head.** Which version: the golden's CURRENT one, the newest version the consumer's update flow
ACCEPTED (`nixvm-golden accept G@V` after its checks; a hand-cut `v<N>` is accepted the same way). `accept` sets the user property
`nixvm:accepted=on` on the snapshot and publishes the event (a file in `/run/nixvm-golden`); `current` prints the newest accepted version, `wait G HAVE`
blocks until it is not HAVE (inotify on that directory, no timer). No row pins a version.

## Clones that follow, replicas that receive

A purpose with `clone = true` makes each of its disks a clone of its OS's golden that FOLLOWS the current version. For a disk the host keeps (not a
runtime row; a dev clone's tool makes its own from `current`), the module renders a root oneshot `nixvm-follow-<purpose>-<os>` and a polkit rule that
lets `follow.user` start it. The domain's start command starts it at a COLD start, before it opens the disk: `nixvm-seat follow` prepares a clone of
the current version, renames the disk to `<root>/tmp/<purpose>.<os>.<stamp>` (with its snapshots) and puts the new clone in its place. It never runs
under an open device or a saved session (`follow.saves`) and puts the old name back when a step fails. `<root>/tmp` is TEMPORARY: not a node of the
storage tree, never backed up, wipeable at any time. The last `tmp.keep` old disks per seat and system stay (default 3); when a further one arrives the
oldest is destroyed in the swap itself, no timer. `nixvm-golden prune --tmp <root>/tmp` retires a golden version together with the old disks cloned
only from it. `nixvm-seat back` returns the newest old disk and HOLDS it (follow leaves it alone) until `release`; `nixvm-seat status --tmp` reports
the real cost (the old disks plus the golden versions only they keep alive).

`update.host` is the ONE host goldens are updated on. Every other host a golden row lists receives it: `nixvm-replica-<os>` pulls the accepted versions
from `replicaFrom` over ssh, each as an incremental stream from the previous one, received without `-F` (a replica that diverged is refused), and accepts
them locally. The unit pulls, then blocks on the update host's next acceptance (`nixvm-golden wait` over the same connection) and ends with the
connection; a NetworkManager dispatcher starts it again when a connection comes up. On the update host the module delegates `zfs send` of those
goldens to `update.sendAs` and makes the publish directory. `lib.units` renders the same units for a system-manager host.

`closed` is for the backup plan: as its pre-snapshot command (with the plan skipping a snapshot when that command fails) a backup snapshot never
lands while a run has a golden open, so it can never stand between the freeze and a rollback with content of its own. `prune --keep N` keeps the newest N dated versions and
every one a clone uses; `update.keep = null` means nothing is pruned. The tool refuses, never forces; see `packages/nixvm-golden/nixvm-golden.sh`.
Tested by the flake check `golden-tool` against a simulated pool with OpenZFS's rollback rule (`checks/golden/golden-test.py`).

## A VM's configuration beyond its disk: board, TPM, UEFI

`facts.boards.<name>` holds what a VM is besides its disk: the board identity (UUID, SMBIOS, card MACs, disk serial), the TPM model, the UEFI build
(`code`, `varsTemplate` in `firmwareDir`) and the DECLARED variables (boot entries, boot order). A row's `board` names it; `resolved.board` returns it.
`resolved.uefiVars <name>` builds the declared variable store: the build's empty store with the declared entries (a store path, no secret).

The rest is the VM's SECRET, kept by the consumer beside its other VM secrets and never in this repository or a disk image: the whole swtpm state
file (seeds and NV area; swtpm cannot load seeds alone) and the UEFI variables under the vendor GUIDs the guest writes (`uefi.carriedVendors`).
`nixvm-uefi-tpm install` makes a COLD START's state from the declared store and that secret (never for a restore from a saved state); it refuses when
the previous run's store drifted in a declared or carried variable, so a change the guest depends on is captured again (`capture`, into the secret)
before it is thrown away. Everything else (counters, the clock, the firmware's own variables) is runtime and is not kept. Tested by the flake check
`uefi-tpm-tool` against nixpkgs' real edk2 store (`checks/uefi/uefi-test.py`).
