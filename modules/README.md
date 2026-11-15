# Modules

- `vm-host/` — the hypervisor host: the daemon, an x86-only QEMU, optional tooling, the
  declared bridge guests attach to, remote-libvirtd aliases, optional file-backed storage
  pools. What makes a machine able to host guests at all. Three files, because it serves
  two evaluation planes:
  - `vm-host.nix` — the policy. Options and their resolution, platform-neutral. **Read
    this one's SCOPE block first.**
  - `nixos.nix` — the NixOS delivery (`nixosModules.vm-host`): `virtualisation.libvirtd`,
    the QEMU package, `environment.systemPackages`.
  - `arch.nix` — the system-manager delivery (`systemManagerModules.vm-host`): publishes
    pacman names for the host's own reconciler and installs nothing. Its header lists
    every NixOS-only option it deliberately does not touch, and `checks/default.nix`'s
    `arch-plane/*` group proves the list is accurate.
- `guests/` — guest VM definitions, as data: per-guest disks/network/firmware/tpm/
  graphics/autostart, rendered to libvirt domain XML and kept declared. What runs on
  the host. **NixOS only** — see `vm-host/arch.nix`'s header for why that is a boundary
  rather than an omission. Always composed alongside `vm-host` — see that module's own
  "ALWAYS COMPOSED WITH" note. The RAM/CPU envelope is read from
  `nixhost.environments.<name>` by name, never declared here — see `guests/README.md`'s
  "The resource envelope".

## `cwld/` — the workload runtime's deployment

`nixosModules.cwld` (not part of `default`; off until `nixvm.cwld.enable`, enabled on no host yet) deploys the
`cwld` runtime on a host that already has the `vm-host` stance: the `cwld` package
(`packages.<system>.cwld`, built from the crate's locked forge source), the class data
`/etc/cwld/classes.json` generated from `nixvm.cwld.classes` (house rules by default, validated at eval time
against the rules the crate enforces at load), and the per-instance virtio-serial channel convention the
conductor daemon (`nixgpu.conductor`) listens on: `nixvm.cwld.channel.xml "<instance>"` returns the libvirt
`<channel>` element for a guest's `extraDomainXML`. libvirtd starts after the conductor. `clnx` is wired through
`nixvm.cwld.clnxPackage` once it is published.

`nixvm.cwld.follow` (off by default) adds the executor: `cwld-follow.service` runs `cwld follow`, which
subscribes to the conductor and runs every plan it grants through the Linux drivers (`clnx`; the package
is built with that feature). Its deployment data is rendered to `/etc/cwld/host.json`: the card's host
driver, the GPU inventory path, the desktop session's unit (and, for a session in a container, the
container's init scope, through whose root the executor reaches the container's own system bus), the
KUBECONFIG of the GPU workloads, and the instances with their specs and, for a guest that ignores ACPI
(macOS), the command that makes it halt itself. The unit never cuts a plan: `KillMode=mixed` and a long
stop timeout, because the process exits after the plan in flight.
