# modules/layout — the VM tree of a host

Every VM disk of a host is `<pool>/<root>/<purpose>/<os>` (`root` defaults to `vm`) and is named `<purpose>.<os>.vm.<host label>`. A purpose says
what the disk is for (`golden`, `headless`, `gpu`, `dev-<N>`, `test-a`, `cache`, `inputs`, ...), the os what boots from it. A fleet declares its VMs
once, as facts (`nixvm.layout.facts`: hosts, disk rows, backup), and reads everything else from `nixvm.layout.resolved` (`lib/layout.nix`):

| `resolved.` | what |
|---|---|
| `dataset p o`, `zvol p o`, `dir p`, `golden o`, `root` | the paths of a row, a purpose's filesystem, the tree |
| `version p o` | `<golden>@<base>`: the version of golden/<os> a clone row is made from |
| `hostName p o`, `serviceName p o` | `p.o.vm.<label>`, `p-o-vm-<label>` |
| `row p o`, `disks` | the facts of a row, all rows of the host |
| `catalog` | the tree's dataset declarations (nixfs catalog shape): the root, one filesystem per purpose, every non-runtime row; goldens readonly |
| `backupSources`, `backupCatalog` | source -> mirror (`<backup.root>/<purpose>`) per backed-up purpose, and the mirrors' declarations (receive-created) |
| `udevRules` | one line per zvol row with an `owner` (the module installs them) |

The same functions are `lib.layout` of the flake (`(nixvm.lib.layout facts "host")`), for a plane that has no NixOS module system (a distro host via
system-manager, a Home Manager module, a pure dataset catalog).

## Versions of a golden: freeze, then update

A golden's versions are its snapshots: `@v<N>` (cut by hand earlier; the tool never prunes them) and `@YYYY-MM-DD` (the daily FREEZE: the golden as
it was before that day's update). Between runs a golden is `readonly=on`. The daily update is a pipeline on the golden ITSELF, driven by the
consumer; its root steps are `nixvm-golden`:

1. `open --date <today>`: the freeze `@<today>` (the way back), then `readonly=off`. A second run of the same day reuses the freeze when nothing was
   written since it (an earlier run of the day was rolled back) and is refused when something was (the day's update already ran);
2. the consumer boots the golden itself, installs the updates, shuts it down, and VERIFIES IT IN PLACE (the golden boots again to the consumer's
   facts check);
3. `close`: `readonly=on`; the updated head IS the new golden (refused unless the freeze is still the newest snapshot);
4. on any failure instead: `rollback` rolls the golden back to the freeze (`zfs rollback` without `-r`: only while the freeze is the newest snapshot,
   so nothing else can be lost) and sets `readonly=on`; the freeze stays, a version like any other.

**A clone is made from a version, never from the head, so clones run one update behind**: the day's result becomes a clone origin when the next
run freezes it. A consumer that moves its clones onto `base` (the newest version) at every run keeps them exactly one behind.

`closed` is for the backup plan: as its pre-snapshot command (with the plan skipping a snapshot when that command fails) a backup snapshot never
lands while a run has a golden open, so it can never stand between the freeze and a rollback. `prune --keep N` keeps the newest N dated versions and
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
