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

## Versions of a golden: the daily update in place

A golden's versions are its snapshots: `@v<N>` (cut by hand earlier; the tool never prunes them) and `@YYYY-MM-DD` (one per day the update passes).
Between runs a golden is `readonly=on` and is never booted. The daily update is a pipeline on the golden ITSELF, driven by the consumer; its root
steps are `nixvm-golden`:

1. `open`: the rollback point `@<update.rollbackPoint>` (the snapshot the run holds), then `readonly=off`;
2. the consumer boots the golden itself, installs the updates, shuts it down;
3. `close`: `readonly=on`, then the day's version `@YYYY-MM-DD` (refused unless the rollback point is still the newest snapshot);
4. the consumer tests a clone of the version (it boots and passes the consumer's verification);
5. `finish`: the version stays, the rollback point goes; or, on any failure, the consumer destroys its test clone and `rollback` destroys the run's
   version, rolls the golden back to the rollback point (then the newest snapshot: `zfs rollback` without `-r`, so nothing else can be lost) and
   destroys it. A snapshot newer than the rollback point that is not the run's own version is never destroyed: `rollback` refuses.

`closed` is for the backup plan: as its pre-snapshot command (and with the plan skipping a snapshot when that command fails) a backup snapshot never
lands between a rollback point and its rollback, also when a run died half way. `prune --keep N` keeps the newest N dated versions and every one a
clone uses; `update.keep = null` means nothing is pruned. The tool refuses, never forces; see `packages/nixvm-golden/nixvm-golden.sh`. Tested by the
flake check `golden-tool` against a simulated pool with OpenZFS's rollback rule (`checks/golden/golden-test.py`).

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
