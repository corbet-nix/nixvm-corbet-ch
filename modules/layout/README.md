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

## Versions of a golden

A golden is never booted and never written: its versions are its snapshots `@v<N>`. A new version is made in a clone of the golden's NEWEST snapshot
(`nixvm-golden base`), sealed as a snapshot of that clone, verified, and then `nixvm-golden accept` makes it the next version WITHOUT copying a block:
the candidate snapshot is renamed to `v<N>`, the clone is promoted (it takes the golden's snapshots up to its base, with their holds and clones), the
old golden, an empty clone of the base by then, is destroyed, and the clone takes the golden's name, local properties and `readonly=on`. Snapshot
names and guids do not change, so backup mirrors and incremental sends between versions go on. A send/receive of the delta is not possible: a send
whose from-snapshot is the clone's origin is a clone stream, which `zfs receive` refuses into an existing dataset. `nixvm-golden prune` keeps the
newest N versions and every version a clone uses. The tool refuses, never forces; see `packages/nixvm-golden/nixvm-golden.sh`. Tested by the flake
check `golden-tool` against a simulated pool with OpenZFS promote semantics (`checks/golden/golden-test.py`).
