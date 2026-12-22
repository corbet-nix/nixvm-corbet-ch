# nixvm

`nixvm` is a Nix flake that declares a libvirt/QEMU-KVM hypervisor host and the
persistent guest VMs it runs. It is one of the `nix*` repositories that each own
one concern of a NixOS fleet: `nixvm` owns the hypervisor host stance, the guest
definitions as data, the VM-tree layout facts, and the deployment of the `cwld`
workload runtime.

The host stance is written once in a platform-neutral policy file and delivered twice:
to NixOS as `virtualisation.libvirtd`, and to a distro host managed by
[system-manager](https://github.com/numtide/system-manager) as published pacman/AUR
package lists that the host's own reconciler consumes. Guest definitions are NixOS-only
and render libvirt domain XML kept applied with `virsh define` and `virsh autostart`.
`modules/vm-host` and `modules/guests` never start, stop, reboot, or migrate a guest;
`modules/cwld` deploys `cwld follow`, which executes the conductor's plans for the
instances it manages, including their start and stop.

## Where it sits in the family

The flake takes these inputs:

| Input | Kind | Used for |
|---|---|---|
| `nixpkgs` | flake input (`nixos-unstable`) | the package set for both planes |
| `nixhost` | family flake input | only `lib.probeFact`, the shared defensive-read helper used by `modules/guests` |

No sibling `nix*` repository lists `nixvm` as a flake input, and `nixvm` imports no
sibling module. Composition with the family happens through option namespaces at
evaluation time:

- `nixvm.guests.<name>` reads its RAM and vCPU envelope from
  `nixhost.environments.<name>.resources`; the `nixhost` module must be imported into
  the same configuration for that read to resolve.
- `nixvm.host.archPackages` and `nixvm.host.aurPackages` are published for a distro
  host's own package reconciler (the source comment shows wiring them to
  `nixarch.packages.pacman` and `nixarch.packages.aur`).
- `nixvm.cwld` expects the conductor daemon `cdct` (from `nixgpu`) on the same host,
  and `nixvm.cwld.follow` expects the GPU inventory that `nixgpu` renders.

## Flake outputs

| Output | What it is |
|---|---|
| `nixosModules.vm-host` | the NixOS delivery of the hypervisor stance (`modules/vm-host/nixos.nix`) |
| `nixosModules.guests` | guest definitions as data (`modules/guests`), NixOS only |
| `nixosModules.cwld` | the `cwld` workload runtime deployment (`modules/cwld`), with `nixvm.cwld.package` defaulted to `packages.<system>.cwld` |
| `nixosModules.layout` | the VM-tree layout facts (`modules/layout`) |
| `nixosModules.default` | `vm-host` and `guests` together |
| `systemManagerModules.vm-host` | the system-manager delivery of the hypervisor stance (`modules/vm-host/arch.nix`) |
| `systemManagerModules.default` | the same module as `vm-host` |
| `packages.x86_64-linux.cwld` | the `cwld` runtime with the Linux host drivers: the released build of the cwld repository, fetched by version and checksum |
| `packages.<system>.nixvm-golden` | the golden-image version tool (the daily update, freeze then update: `open`, `close`, `rollback`, `closed`; `base`, `prune`; acceptance: `accept`, `accepted`, `current`, `wait`) |
| `packages.<system>.nixvm-seat` | a disk that follows its golden's current version (`follow`, `back`, `release`, `tmp`, `status`); the replaced disk is parked in `<root>/tmp` (the last three stay, the oldest goes in the swap) |
| `packages.<system>.nixvm-replica` | a golden received from its update host: the accepted versions, pulled incrementally, never forced (`pull`, `follow`) |
| `packages.<system>.nixvm-uefi-tpm` | a VM's UEFI store and TPM state as configuration (`render`, `install`, `drift`, `capture`; `.vars` builds a declared store) |
| `lib.mkDomainXML` | the pure domain-XML renderer used by `guests` |
| `lib.toolchain` | the package and architecture catalogue (`lib/toolchain.nix`) |
| `lib.resolve` | the pure channel resolution (`lib/resolve.nix`) |
| `lib.layout` | the pure VM-tree derivation (`lib/layout.nix`) |
| `lib.units` | the follow, replica and send units of a resolved layout as plain `systemd.services` sets, for NixOS or system-manager (`lib/units.nix`) |
| `checks.<system>.*` | the evaluation checks and the `golden-tool`, `seat-tool` and `replica-tool` runs; see below |
| `formatter.<system>` | `nixfmt-rfc-style` |

## Options

### `nixvm.host` — the hypervisor stance (`modules/vm-host`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixvm.host.enable` | `bool` | `false` | Make this machine a libvirt/QEMU-KVM hypervisor host. |
| `nixvm.host.foreignArchitectures` | list of enum: `aarch64`, `alpha`, `arm`, `avr`, `hppa`, `loongarch64`, `m68k`, `microblaze`, `mips`, `or1k`, `ppc`, `riscv`, `rx`, `s390x`, `sh4`, `sparc`, `tricore`, `xtensa` | `[ ]` | Guest architectures other than the host's own that QEMU should emulate. |
| `nixvm.host.tools` | list of enum: `manager`, `installer`, `viewer`, `images`, `cloudInit`, `osinfo` | `[ ]` | Optional virtualisation tooling to install. |
| `nixvm.host.bridge` | `nullOr str` | `null` | Existing host bridge that guest network devices attach to by default; this module never creates it. |
| `nixvm.host.remotes` | `attrsOf submodule` | `{ }` | Remote libvirtd instances addressable by a short alias, rendered as libvirt `uri_aliases`. |
| `nixvm.host.remotes.<name>.uri` | `str` | required | The libvirt connection URI the alias resolves to. |
| `nixvm.host.storagePools` | `attrsOf submodule` | `{ }` | Optional file-backed libvirt storage pools. |
| `nixvm.host.storagePools.<name>.path` | `str` | required | Absolute directory the pool serves disk images from; it must already exist. |
| `nixvm.host.storagePools.<name>.autostart` | `bool` | `true` | Whether libvirt starts the pool at libvirtd startup. |
| `nixvm.host.storagePools.<name>.zvolBacked` | `bool` | `false` | Whether `path` sits on a filesystem backed by a ZFS zvol; on NixOS this enables the `nossd` mount-option assertion. |
| `nixvm.host.socketActivated` | `bool` | `false` | Start libvirtd on first client connection instead of at boot (read-only and admin sockets wanted by `sockets.target`); do not enable on a host with autostarting guests. |
| `nixvm.host.want` | `listOf attrs` | read-only, internal | Resolved catalogue entries consumed by a platform backend. |
| `nixvm.host.archPackages` | `listOf str` | read-only | The stance as official-repo pacman names, empty when `enable` is false. |
| `nixvm.host.aurPackages` | `listOf str` | read-only | Selections that live in the AUR rather than an official repo. |
| `nixvm.host.nixpkgsPackages` | `listOf str` | read-only | nixpkgs attribute names a NixOS host installs into `environment.systemPackages`. |
| `nixvm.host.unavailableOnArch` | `listOf str` | read-only | Selections with no Arch package at all, the only entries an Arch host may install from nixpkgs. |
| `nixvm.host.qemuTargets` | `listOf str` | read-only, internal | QEMU `--target-list` entries implied by the selected foreign architectures, excluding the host's own. |

### `nixvm.guests` — guest definitions (`modules/guests`, NixOS only)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixvm.guests` | `attrsOf submodule` | `{ }` | Persistent guest VM definitions, keyed by guest name. |
| `nixvm.guests.<name>.cpu.model` | enum: `host-passthrough`, `host-model` | `"host-passthrough"` | CPU model exposed to the guest. |
| `nixvm.guests.<name>.firmware` | enum: `bios`, `uefi` | `"uefi"` | Firmware the guest boots through. |
| `nixvm.guests.<name>.clockOffset` | enum: `utc`, `localtime` | `"localtime"` | Emulated RTC epoch offset; the default differs from libvirt's own for Windows guests. |
| `nixvm.guests.<name>.autostart` | `bool` | `false` | Whether libvirt powers the guest on when the host boots. |
| `nixvm.guests.<name>.tpm.enable` | `bool` | `false` | Attach an emulated TPM 2.0 device (swtpm). |
| `nixvm.guests.<name>.graphics.enable` | `bool` | `true` | Attach a libvirt graphical console. |
| `nixvm.guests.<name>.graphics.type` | enum: `vnc`, `spice` | `"vnc"` | Graphics protocol used when graphics are enabled. |
| `nixvm.guests.<name>.graphics.listenAddress` | `str` | `"127.0.0.1"` | Address the graphics protocol listens on. |
| `nixvm.guests.<name>.network.bridge` | `nullOr str` | `null` | Guest-specific bridge; `null` uses `nixvm.host.bridge`. |
| `nixvm.guests.<name>.network.model` | enum: `virtio`, `e1000e`, `rtl8139` | `"virtio"` | Guest-visible NIC model. |
| `nixvm.guests.<name>.network.macAddress` | `nullOr str` (MAC-address pattern) | `null` | Pin a MAC address for a stable DHCP lease. |
| `nixvm.guests.<name>.disks` | `attrsOf submodule` | `{ }` | Disks keyed by the target device name (`vda`, `vdb`, ...). |
| `nixvm.guests.<name>.disks.<dev>.sourceType` | enum: `zvol`, `file` | `"zvol"` | Raw zvol block device (primary mode) or qcow2 file (secondary mode). |
| `nixvm.guests.<name>.disks.<dev>.source` | `nullOr str` | `null` | Device path or qcow2 file backing the disk; required in practice. |
| `nixvm.guests.<name>.disks.<dev>.bus` | enum: `virtio`, `sata` | `"virtio"` | Guest-visible disk controller. |
| `nixvm.guests.<name>.extraDomainXML` | `lines` | `""` | Raw XML appended inside the guest's `<devices>` element. |

### `nixvm.layout` — the VM tree as facts (`modules/layout`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixvm.layout.enable` | `bool` | `false` | Derive this host's VM tree, udev ownership rules, and install the golden tool. |
| `nixvm.layout.host` | `str` | required | This host's name in `nixvm.layout.facts.hosts`. |
| `nixvm.layout.facts` | `submodule` | required | The fleet's VM facts. |
| `nixvm.layout.facts.hosts` | `attrsOf submodule` | required | Every host with a VM tree. |
| `nixvm.layout.facts.hosts.<name>.pool` | `str` | required | The ZFS pool the host's VM tree lives in. |
| `nixvm.layout.facts.hosts.<name>.root` | `str` | `"vm"` | The tree's dataset below the pool. |
| `nixvm.layout.facts.hosts.<name>.label` | `nullOr str` | `null` | Host label in VM names; `null` uses the host name. |
| `nixvm.layout.facts.disks` | `listOf submodule` | `[ ]` | One row per disk. |
| `nixvm.layout.facts.disks.*.purpose` | `strMatching [a-z][a-z0-9-]*` | required | What the disk is for (`golden`, `headless`, `gpu`, `dev-<N>`, ...). |
| `nixvm.layout.facts.disks.*.os` | `strMatching [a-z][a-z0-9-]*` | required | What boots from the disk (`win`, `mac`, `bsd`, `lnx`, ...). |
| `nixvm.layout.facts.disks.*.hosts` | `listOf str` | required | The hosts that have this disk. |
| `nixvm.layout.facts.disks.*.kind` | enum: `volume`, `filesystem` | `"volume"` | A zvol, or a filesystem such as installer media. |
| `nixvm.layout.facts.disks.*.clone` | `bool` | `false` | A clone of `golden/<os>` that follows its current version (the newest accepted one); no row pins a version. |
| `nixvm.layout.facts.disks.*.volsize` | `nullOr positive int` | `null` | Size in bytes; a clone has its golden's size (a volsize on a clone is refused). |
| `nixvm.layout.facts.disks.*.domains` | `listOf str` | `[ ]` | Hypervisor domains that open the disk, as data for consumers. |
| `nixvm.layout.facts.disks.*.runtime` | `bool` | `false` | Made and destroyed at run time: not declared as a dataset and never backed up. |
| `nixvm.layout.facts.disks.*.owner` | `nullOr submodule` | `null` | Device-node ownership of the zvol, rendered as a udev line. |
| `nixvm.layout.facts.disks.*.owner.user` | `str` | required | Owner of the zvol's device node. |
| `nixvm.layout.facts.disks.*.owner.group` | `str` | required | Group of the zvol's device node. |
| `nixvm.layout.facts.disks.*.owner.mode` | `strMatching 0[0-7]{3}` | `"0660"` | Mode of the zvol's device node. |
| `nixvm.layout.facts.disks.*.board` | `nullOr str` | `null` | The VM configuration (`facts.boards`) the disk's domains boot with. |
| `nixvm.layout.facts.boards` | `attrsOf submodule` | `{ }` | VM configurations: `uuid`, `smbios`, `cards`, `diskSerial`, `tpm.{model,version}`, `uefi.{code,varsTemplate,secureBoot,enrolledKeys,boot,bootOrder,carriedVendors}`. |
| `nixvm.layout.facts.update.keep` | `nullOr positive int` | `null` | Dated versions the retention keeps; `null`: nothing is pruned. |
| `nixvm.layout.facts.update.host` | `nullOr str` | `null` | The one host the goldens are updated on; every other host a golden row lists receives it as a replica. `null`: each host its own. |
| `nixvm.layout.facts.update.sendAs` | `nullOr str` | `null` | The account on the update host the replicas pull as (delegated `zfs send` of those goldens only). |
| `nixvm.layout.followHook` | `bool` | `false` | The libvirt qemu `prepare` hook that starts each follow unit for the system domains named by the follow rows, before the domain opens its disk; a refusal is logged and never stops the start. Session domains are unaffected. |
| `nixvm.layout.follow.user` | `nullOr str` | `null` | The account whose session runs the following clones' domains; it may start their follow units. Required when a clone follows on the host. |
| `nixvm.layout.follow.saves` | `attrsOf (listOf str)` | `{ }` | Per `<purpose>/<os>`: files whose existence means a saved session of the disk's domain; the follow is refused while one exists. |
| `nixvm.layout.replicaFrom` | `nullOr str` | `null` | The ssh destination of the update host; required on a host that receives a golden. |
| `nixvm.layout.facts.backup` | `submodule` | see child options | The fleet's backup pairing. |
| `nixvm.layout.facts.backup.hosts` | `listOf str` | `[ ]` | Hosts whose purposes below are replicated. |
| `nixvm.layout.facts.backup.purposes` | `listOf str` | `[ ]` | Purposes that are replicated. |
| `nixvm.layout.facts.backup.root` | `nullOr str` | `null` | Mirror root, `<root>/<purpose>/<os>`. |
| `nixvm.layout.facts.backup.properties` | `attrsOf str` | `{ }` | Creation-time properties of the mirror hull, inherited by the mirrors. |
| `nixvm.layout.resolved` | `raw` | read-only | The derived per-host view: paths, names, catalog, backup pairs, udev rules. |
| `nixvm.layout.package` | `package` | the flake's `nixvm-golden` | The golden tool installed in the system profile and exposed for consumer units. |
| `nixvm.layout.uefiPackage` | `package` | the flake's `nixvm-uefi-tpm` | The UEFI/TPM tool (installed when a board is declared); its `vars` builds the declared stores. |
| `nixvm.layout.firmwareDir` | `nullOr str` | `null` | The directory of the firmware builds (`resolved.uefiVars` needs it). |

### `nixvm.cwld` — the `cwld` workload runtime deployment (`modules/cwld`)

The module requires `nixvm.host.enable`. It is off by default. In the table below,
`Default` is the option declaration's own default; the house table after it gives the
effective per-class value, applied with `mkDefault`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixvm.cwld.enable` | `bool` | `false` | Deploy `cwld`, its class data, and the conductor channel convention. |
| `nixvm.cwld.package` | `package` | set by `nixosModules.cwld` to `packages.<system>.cwld` | The `cwld` package. |
| `nixvm.cwld.clnxPackage` | `nullOr package` | `null` | The Linux driver (`clnx`); `null` until it is published and wired. |
| `nixvm.cwld.classes` | `submodule` with `dev`, `desktop`, `ci`, `office` | house rules below | The four classes as data. |
| `nixvm.cwld.classes.<class>.memory` | `submodule` | house rules below | Memory rule for the class. |
| `nixvm.cwld.classes.<class>.memory.kind` | enum: `fixed`, `balloon` | house rules below | A fixed claim or a balloon between a floor and a ceiling. |
| `nixvm.cwld.classes.<class>.memory.fixedMiB` | positive int | `24576` | Fixed claim in MiB (used when `kind = "fixed"`). |
| `nixvm.cwld.classes.<class>.memory.minMiB` | positive int | `1024` | Balloon floor in MiB (used when `kind = "balloon"`). |
| `nixvm.cwld.classes.<class>.memory.maxMiB` | positive int | `24576` | Balloon ceiling in MiB (used when `kind = "balloon"`). |
| `nixvm.cwld.classes.<class>.memory.sizeClassesMiB` | `listOf positive int` | `[ ]` | Sizes an instance may take as its balloon ceiling. |
| `nixvm.cwld.classes.<class>.persistence` | enum: `persistent`, `ephemeral` | house rules below | Whether the guest survives a job. |
| `nixvm.cwld.classes.<class>.reset` | enum: `never`, `after_each_job` | house rules below | When the guest is reset. |
| `nixvm.cwld.classes.<class>.gpu` | enum: `none`, `gpu` | `"none"` | Whether the class takes the GPU. |
| `nixvm.cwld.classes.<class>.hibernation` | enum: `never`, `when_idle` | `"never"` | Whether the class may hibernate when idle. |
| `nixvm.cwld.classes.<class>.exec` | `bool` | `false` | Whether the guest exposes command execution (only valid for `ci`). |
| `nixvm.cwld.classes.<class>.freePageReporting` | `bool` | `false` | Whether free-page reporting is enabled for the class. |
| `nixvm.cwld.classes.<class>.readinessTimeoutSecs` | positive int | `300` | How long the class waits for the guest to become ready. |
| `nixvm.cwld.classes.<class>.stopTimeoutSecs` | positive int | `120` | How long a stop may take. |
| `nixvm.cwld.follow.enable` | `bool` | `false` | Run `cwld follow`, the executor for the plans the conductor grants. |
| `nixvm.cwld.follow.hostDriver` | `str` | required | Kernel driver the card returns to after a guest. |
| `nixvm.cwld.follow.inventory` | `path` | `"/etc/nixgpu/gpu-inventory.json"` | GPU inventory rendered by `nixgpu`. |
| `nixvm.cwld.follow.conductorSocket` | `path` | `"/run/cdct/control.sock"` | The conductor's local control socket. |
| `nixvm.cwld.follow.libvirtUri` | `str` | `"qemu:///system"` | libvirt connection the GPU guests run on. |
| `nixvm.cwld.follow.holderWaitSecs` | positive int | `60` | How long the hand-over waits for the card's holders to leave. |
| `nixvm.cwld.follow.jobTimeoutSecs` | positive int | `120` | How long a systemd start or stop of the desktop session may take. |
| `nixvm.cwld.follow.render` | `attrsOf anything` | `{ }` | Deployment data rendered as the host file's `render` section. |
| `nixvm.cwld.follow.events.file` | `nullOr str` | `null` | Where `cwld follow` records the events of each plan; needs `events.rotate` and a cwld that knows `events_file`. |
| `nixvm.cwld.follow.events.rotate` | `nullOr submodule` | `null` | Rotation of that file, run when it is written, by logrotate under `<file>.lock`; no timer. |
| `nixvm.cwld.follow.events.rotate.size` | size (`k`, `M`, `G`) | required | The file is rotated once it has grown past this. |
| `nixvm.cwld.follow.events.rotate.keep` | positive int | required | How many rotated files stay. |
| `nixvm.cwld.follow.reconcile.enable` | `bool` | `false` | Run `cwld reconcile` on host-file changes and at boot. |
| `nixvm.cwld.follow.argocdNamespace` | `str` | `"argocd"` | Argo CD namespace whose Applications own the GPU workloads. |
| `nixvm.cwld.follow.kubeconfig` | `nullOr path` | `null` | `KUBECONFIG` for the GPU workloads' cluster; `null` means no pod tenants. |
| `nixvm.cwld.follow.desktop` | `submodule` | see child options; `unit` is required when `follow` is enabled | Desktop-session hand-over data. |
| `nixvm.cwld.follow.desktop.unit` | `str` | required | System unit that owns the desktop session holding the card. |
| `nixvm.cwld.follow.desktop.containerInitProcs` | `nullOr path` | `null` | Init scope's `cgroup.procs` when the session runs in a container. |
| `nixvm.cwld.follow.desktop.systemBus` | `path` | `"/run/dbus/system_bus_socket"` | System bus socket inside that root. |
| `nixvm.cwld.follow.desktop.sunshineUnit` | `nullOr str` | `null` | Sunshine's unit when it is separate from the session. |
| `nixvm.cwld.follow.desktop.sunshineInUserManager` | `bool` | `false` | Whether that Sunshine unit is a user unit. |
| `nixvm.cwld.follow.instances` | `attrsOf submodule` | `{ }` | Instances the executor starts and stops on this host. |
| `nixvm.cwld.follow.instances.<name>.spec` | `attrsOf anything` | required | The instance's `cdrv` `InstanceSpec` as data; `id` is the attribute name. |
| `nixvm.cwld.follow.instances.<name>.cleanStop` | `nullOr (listOf str)` | `null` | Command, program first, that makes a guest ignoring ACPI halt itself. |
| `nixvm.cwld.follow.instances.<name>.barLimits` | `listOf submodule` | `[ ]` | BARs shrunk before a passthrough bind for a guest that cannot use the full ReBAR window. |
| `nixvm.cwld.follow.instances.<name>.barLimits.*.bar` | int between 0 and 5 | required | BAR index of the card's GPU function (0 is the VRAM aperture). |
| `nixvm.cwld.follow.instances.<name>.barLimits.*.mib` | positive int | required | Largest size this guest gets, in MiB. |
| `nixvm.cwld.follow.ladder` | `submodule` | see child options (`enable = false`) | The live GPU ladder observer. |
| `nixvm.cwld.follow.ladder.enable` | `bool` | `false` | Enable the live GPU ladder observer. |
| `nixvm.cwld.follow.ladder.node` | `str` | `config.networking.hostName` | This host's Kubernetes node name. |
| `nixvm.cwld.follow.ladder.broker` | `nullOr submodule` | `null` | Shared model broker whose events wake the observer. |
| `nixvm.cwld.follow.ladder.broker.service` | `str` | required | The broker's Kubernetes Service, `namespace/name`. |
| `nixvm.cwld.follow.ladder.broker.port` | `port` | required | The Service port of the broker's HTTP API. |
| `nixvm.cwld.follow.ladder.guard` | `nullOr submodule` | `null` | Registration guard for the GPU device plugin. |
| `nixvm.cwld.follow.ladder.guard.resources` | `listOf str` | required | Extended resources the device plugin must advertise. |
| `nixvm.cwld.follow.ladder.guard.namespace` | `str` | required | The device plugin pods' namespace. |
| `nixvm.cwld.follow.ladder.guard.labels` | `str` | required | The device plugin pods' label selector. |
| `nixvm.cwld.follow.ladder.sampler` | `submodule` | see child options (`enable = true`) | The card sampler. |
| `nixvm.cwld.follow.ladder.sampler.enable` | `bool` | `true` | Read the card's counters on a timer and report spills to the conductor. |
| `nixvm.cwld.follow.ladder.sampler.intervalSecs` | positive int | `6` | Seconds between two readings of the card's counters. |
| `nixvm.cwld.follow.ladder.sampler.gttDeltaBytes` | unsigned int | `67108864` | GTT growth below which a spill is noise, in bytes. |
| `nixvm.cwld.follow.ladder.sampler.vramFullFraction` | float, greater than 0 and at most 1 | `0.85` | VRAM-used fraction above which the card counts as full. |
| `nixvm.cwld.hostFile` | `path` | read-only, `"/etc/cwld/host.json"` | Where the rendered host file is installed. |
| `nixvm.cwld.classFile` | `path` | read-only, `"/etc/cwld/classes.json"` | Where the rendered class data is installed. |
| `nixvm.cwld.channel` | `submodule` | see child options | The conductor channel convention. |
| `nixvm.cwld.channel.dir` | `path` | `"/run/cdct/channels"` | Directory of the per-instance channel sockets. |
| `nixvm.cwld.channel.target` | `str` | `"org.corbet.cdct.0"` | Virtio-serial port name the guest side opens. |
| `nixvm.cwld.channel.xml` | `functionTo str` | read-only | Instance name to the libvirt `<channel>` element for that instance. |
| `nixvm.cwld.channel.group` | `str` | `"cdct"` | The conductor's access group. |

House class defaults (applied with `mkDefault`, so overriding one field keeps the rest):

| Class | Memory | Persistence | Reset | GPU | Hibernation | Exec | Free-page reporting | Readiness (s) | Stop (s) |
|---|---|---|---|---|---|---|---|---|---|
| `dev` | balloon, 1024–24576 MiB, size classes 8192/12288/16384/24576 | persistent | never | none | never | false | false | 300 | 120 |
| `desktop` | fixed, 24576 MiB | persistent | never | gpu | never | false | false | 300 | 180 |
| `ci` | balloon, 2048–16384 MiB | ephemeral | after_each_job | none | never | true | true | 600 | 120 |
| `office` | balloon, 4096–24576 MiB | persistent | never | none | when_idle | false | true | 300 | 180 |

## Usage

### NixOS, host only

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixvm.url = "git+https://git.corbet.ch/corbet-nix/nixvm-corbet-ch.git?allRefs=1";
  };

  outputs = { self, nixpkgs, nixvm, ... }: {
    nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        nixvm.nixosModules.vm-host
        {
          nixvm.host = {
            enable = true;
            bridge = "br0";
            tools = [ "manager" "viewer" ];
            remotes.vmhost.uri = "qemu+ssh://example.org/system";
            storagePools.images.path = "/var/lib/libvirt/images";
          };
        }
      ];
    };
  };
}
```

### NixOS, host and one guest

```nix
modules = [
  nixvm.nixosModules.default
  # The nixhost module must also be imported into this configuration: the
  # guest's RAM and vCPU envelope is read from nixhost.environments.<name>.
  {
    nixvm.host = {
      enable = true;
      bridge = "br0";
    };

    nixhost.environments.example-guest = {
      kind = "vm";
      resources.ram.limitMiB = 4096;
      resources.cpu.quotaCores = 2;
    };

    nixvm.guests.example-guest = {
      autostart = true;
      disks.vda.source = "/dev/zvol/pool/example-guest";
      extraDomainXML = ''
        <serial type='pty'><target port='0'/></serial>
      '';
    };
  }
];
```

### system-manager, distro host

```nix
{ config, ... }:
{
  imports = [ nixvm.systemManagerModules.default ];

  nixvm.host = {
    enable = true;
    bridge = "br0";
  };

  # The module publishes package names; the host's own reconciler installs them.
  nixarch.packages.pacman = config.nixvm.host.archPackages;
  nixarch.packages.aur = config.nixvm.host.aurPackages;
}
```

### Layout facts

```nix
nixvm.layout = {
  enable = true;
  host = "host-a";
  facts = {
    hosts.host-a.pool = "tank";
    disks = [
      {
        purpose = "golden";
        os = "win";
        hosts = [ "host-a" ];
        volsize = 4294967296;
      }
    ];
  };
};
```

### `cwld` deployment

```nix
nixvm.cwld = {
  enable = true;              # requires nixvm.host.enable
  follow = {
    enable = true;
    hostDriver = "amdgpu";
    desktop.unit = "desktop-session.service";
  };
};
```

## Checks and tests

`checks.<build-system>` is produced for both `x86_64-linux` and `aarch64-linux`. For
each build system it contains:

| Check | What it verifies |
|---|---|
| `eval-tests` | the evaluation suite for that same target platform |
| `eval-tests-<other-system>` | the same suite evaluated for the other target platform, so one runner proves both |
| `golden-tool` | a real run of `nixvm-golden` against a simulated ZFS pool |
| `seat-tool` | a real run of `nixvm-seat` against a simulated ZFS pool |
| `replica-tool` | a real run of `nixvm-replica` against two simulated ZFS pools |
| `uefi-tpm-tool` | a real run of `nixvm-uefi-tpm` against nixpkgs' edk2 variable store |

The `eval-tests` marker derivation fails if any check in the suite fails. The suite
groups are:

- **Host and guests** — the host-only and one-guest configurations evaluate to
  `system.build.toplevel`; libvirtd and swtpm are enabled; opt-in socket-activated libvirtd
  removes the service from `multi-user.target` and wants the read-only and admin sockets
  by `sockets.target` (default off leaves both untouched); guest apply units exist and
  are wanted by `multi-user.target`; the rendered XML contains the expected memory,
  vCPU, disk source, bridge, firmware, and clock offset; a guest with no disks, an
  unset disk source, or no host fails evaluation by name.
- **Storage pools** — apply units are rendered with the declared path, and
  `autostart = false` reaches the disable flag.
- **The zvol/`nossd` gotcha** — the assertion passes when `nossd` is present, fails when
  it is missing, and is not checked when `zvolBacked = false`.
- **The resource envelope** — missing RAM fails with a named assertion; a fractional
  `quotaCores` rounds up to a whole vCPU; an absent `quotaCores` omits `<vcpu>`; a
  `kind` disagreement between `nixvm.guests.<name>` and
  `nixhost.environments.<name>` fails; a renamed `nixhost.environments` warns exactly
  once.
- **Architecture, tools, and remotes** — the default resolves to the host-CPU-only
  QEMU, opting in adds exactly the named targets, tool selection reaches
  `systemPackages`, and remote aliases render under `/var/lib/libvirt/libvirt.conf`
  on NixOS; bad alias names and quotes in URIs fail by name.
- **The Arch plane** — the system-manager stand-in rejects `virtualisation.*`,
  `boot.kernelModules`, `fileSystems`, and the NixOS backend; the backend evaluates
  cleanly, installs nothing from nixpkgs for catalogue rows that have a pacman name,
  publishes the expected pacman lists, and warns rather than asserting for a
  `zvolBacked` pool.
- **Catalogue and resolution** — every entry names itself on both channels, a null
  nixpkgs attribute is explained, architecture rows carry a pacman name and at least
  one QEMU target, the host architecture is not selectable, and the pure resolution
  splits AUR and nixpkgs-only entries correctly.
- **XML rendering** — the pure `lib.mkDomainXML` output is checked directly for zvol
  and file disks, TPM, graphics, MAC addresses, BIOS firmware, extra XML, escaping,
  and the presence or absence of `<vcpu>`.
- **`cwld`** — the four classes render with the expected fields; the channel XML
  names the conductor socket; libvirtd is ordered after `cdct.service`; invalid class
  combinations fail; the follow unit renders the host file and never cuts a plan; the
  reconcile unit is a restart-triggered oneshot with no timer.
- **Layout** — paths are `<pool>/<root>/<purpose>/<os>`, names carry the host label, a
  host sees only its rows, the catalog omits runtime rows and marks goldens read-only,
  backup sources and mirrors are paired, udev lines are emitted per owned zvol, the
  pure library agrees with the module, the clones that follow, the replicas and the
  update host's sources are derived with their units and polkit rule, the opt-in
  qemu follow hook renders for named domains and is absent by default, and duplicate rows,
  an owner on a filesystem, a clone without its golden or with a volsize, a base pin and
  an unknown update host are refused.

`golden-tool` runs `checks/golden/golden-test.py` against the built
`packages.<system>.nixvm-golden` binary with a stub `zfs` that models datasets,
snapshots, clones, holds, `readonly` and OpenZFS's rollback rule. It covers the daily
update's passing and failing day, the rollback of a run that died, the refusals that
change nothing, `closed` (the backup guard), `base` and `prune` retention, and the
acceptance verbs (`accept` publishes the event, `current` ignores unaccepted versions,
`wait` blocks until an acceptance wakes it). `seat-tool` covers a follow that keeps the
replaced disk with its snapshots, the refusals (an open device, a saved session, a disk
of another golden, no accepted version), a failed swap that is put back, `back` with
its hold and `release`; the tool never destroys. `replica-tool` covers a replica that
receives only the accepted versions after its newest one, a full first receive, and the
refusals of a diverged, foreign, open or unaccepted state; it never receives with `-F`.
`uefi-tpm-tool` runs `checks/uefi/uefi-test.py`: a declared store built from nixpkgs'
OVMF, install from a carried secret, drift after a guest change, the refusal, `capture`.

Run the checks with `nix flake check` (the current system) or
`nix flake check --all-systems` (both declared systems). The repository's CI selects
the same Nix checks through `.ci/ccid.toml`: the `verify` job (push and pull request)
runs the native and list selections, and the manual `heavy` job runs `all-systems`.

## Scope

- `modules/vm-host` declares a hypervisor stance and reads facts that already exist (a
  bridge, a directory). It never partitions, formats, or creates a disk, zvol, or
  filesystem, and it has no GPU-passthrough option.
- `modules/guests` renders and defines guests; it never starts, stops, reboots, or
  migrates one, and it has no installer-media option.
- `modules/guests` is NixOS-only: it renders `virsh` units against
  `virtualisation.libvirtd.package` and reads its envelope from `nixhost`. There is no
  `systemManagerModules.guests`.
- `modules/cwld` deploys the workload runtime; IOMMU/VFIO and the card's PCI functions
  are hardware facts owned by `nixgpu`.
- `modules/layout` derives paths, names, dataset declarations, backup pairs, and udev
  rules. It creates no dataset and touches no pool.

## Roadmap

- Support for declaring UEFI variables, TPM state and board identity as part of the VM configuration rather than of the image.
- Support for updating golden images as a daily pipeline: snapshot, update, test.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
