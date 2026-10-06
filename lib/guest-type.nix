# SPDX-License-Identifier: MIT OR Apache-2.0
{ lib }:
let
  diskType = lib.types.submodule {
    options = {
      sourceType = lib.mkOption {
        type = lib.types.enum [
          "zvol"
          "file"
        ];
        default = "zvol";
        description = ''
          The PRIMARY storage mode is `"zvol"`: `source` names an existing zvol
          block device (e.g. `/dev/zvol/<pool>/<dataset>`), handed to the guest
          directly as a raw block device -- nixvm never creates the zvol itself;
          that is a ZFS-management step this module deliberately has no opinion
          on. `"file"` is the SECONDARY mode: `source` names a qcow2 file, and is
          the mode `nixvm.host.storagePools` exists to serve.
        '';
      };

      source = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          The zvol device path or qcow2 file path backing this disk (see
          `sourceType`). NO DEFAULT: which device or file backs a specific
          guest's specific disk is never a value worth guessing, and a wrong
          guess here is silent data loss waiting to happen.
        '';
      };

      bus = lib.mkOption {
        type = lib.types.enum [
          "virtio"
          "sata"
        ];
        default = "virtio";
        description = "Guest-visible disk controller. virtio needs in-guest drivers (bundled by every mainstream Linux; Windows needs the virtio-win driver ISO attached once) but is materially faster; sata needs none.";
      };
    };
  };

  guestType = lib.types.submodule {
    options = {
      cpu.model = lib.mkOption {
        type = lib.types.enum [
          "host-passthrough"
          "host-model"
        ];
        default = "host-passthrough";
        description = ''
          `"host-passthrough"` (the default) exposes the full host CPU feature
          set to the guest -- the right choice for a guest that never needs to
          migrate to different hardware, which describes every guest this
          module can define (there is no live-migration target here: this
          repo hosts VMs on ONE persistent, hosted machine). `"host-model"`
          trades some of those features for a CPU description more likely to
          also exist on a different physical host, which only matters once
          migration is a real, planned capability.
        '';
      };

      firmware = lib.mkOption {
        type = lib.types.enum [
          "bios"
          "uefi"
        ];
        default = "uefi";
        description = ''
          Which firmware the guest boots through. `"uefi"` uses QEMU's own
          bundled OVMF and is required by any guest OS that gates its install
          on it (Windows 11 being the concrete case this repo was built
          against). `"bios"` is legacy SeaBIOS, only for a guest OS old
          enough to need it. This is the GUEST's own firmware, running inside
          the VM -- entirely separate from how the HOST itself boots
          (nixboot's concern, a different machine's firmware entirely).
        '';
      };

      clockOffset = lib.mkOption {
        type = lib.types.enum [
          "utc"
          "localtime"
        ];
        default = "localtime";
        description = ''
          What the emulated RTC presents as its epoch offset. Defaults here to
          `"localtime"` -- the OPPOSITE of libvirt's own upstream default of
          `"utc"` -- because Windows reads the hardware clock as local time by
          default and shows the wrong time for the rest of its uptime if the
          two disagree. A Linux guest expects `"utc"` and will show a clock
          offset by the host's own timezone if left at this module's default.
        '';
      };

      autostart = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether libvirt powers this guest on automatically when the HOST boots. Off by default: a newly-declared guest should not silently start running before an operator has actually looked at it.";
      };

      tpm.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Attach an emulated TPM 2.0 device (swtpm, via nixvm.host's own swtpm.enable). Needed by any guest OS that gates its install or disk encryption on a TPM being present; harmless to leave off for a guest that doesn't care.";
      };

      graphics.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Attach a libvirt graphical console (VNC/SPICE). This is NOT the
          guest's ongoing remote-access story -- a guest reached over RDP (or
          any in-guest remote-access service) needs none of this once that
          service is configured. It exists for the window before that: seeing
          the guest's screen to install its OS and set up that in-guest
          service in the first place. Safe to leave on permanently as a
          fallback console; `listenAddress` keeps it off the network by
          default (see below).
        '';
      };

      graphics.type = lib.mkOption {
        type = lib.types.enum [
          "vnc"
          "spice"
        ];
        default = "vnc";
        description = "Which libvirt graphics protocol to attach when graphics.enable is true.";
      };

      graphics.listenAddress = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = ''
          Address the graphics protocol listens on. Loopback-only by default
          -- reaching it remotely is a host-access problem (an SSH tunnel, or
          whatever mechanism already reaches this host at all), not something
          this module should open a network listener for on its own say-so.
        '';
      };

      network.bridge = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Which host bridge this guest's network interface attaches to. `null`
          (the default) uses `nixvm.host.bridge` -- the whole point of a
          shared bridged-networking stance is that most guests don't need to
          say this at all. Override only for a guest that genuinely needs a
          DIFFERENT bridge than the host default (e.g. an isolated VLAN).
        '';
      };

      network.model = lib.mkOption {
        type = lib.types.enum [
          "virtio"
          "e1000e"
          "rtl8139"
        ];
        default = "virtio";
        description = "Guest-visible NIC model. virtio needs in-guest drivers (bundled by every mainstream Linux; Windows needs the virtio-win driver ISO attached once) but is materially faster; e1000e/rtl8139 need none.";
      };

      network.macAddress = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$");
        default = null;
        description = ''
          Pin a MAC address for a stable DHCP lease across guest redefines.
          `null` lets libvirt assign one when the guest is first defined --
          fine for a guest whose IP doesn't need to be predictable, but note
          that re-defining an existing guest with this still unset is a
          libvirt-behavior detail this module does not control (whether it
          keeps the previously-assigned address or not); pin one explicitly
          if a stable lease actually matters.
        '';
      };

      disks = lib.mkOption {
        type = lib.types.attrsOf diskType;
        default = { };
        example = {
          vda = {
            source = "/dev/zvol/pool/example-guest";
          };
        };
        description = ''
          This guest's disks, keyed by the target device name libvirt exposes
          to the guest (`vda`, `vdb`, ...). Empty by default, but a guest with
          zero disks is asserted against below -- add at least one.
        '';
      };

      extraDomainXML = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = ''
          Escape hatch: raw XML appended inside this guest's `<devices>`
          element, for anything this module doesn't model as its own option
          (a second NIC, a passthrough USB device, a serial console, and so
          on all belong here until/unless they earn a dedicated option).
        '';
      };
    };
  };

  # EVAL SAFETY, same discipline as nixlxc's own modules/containers: `network.bridge` and a
  # disk's `source` have NO safe default at all (see their option docs); the guest's memory
  # ceiling (sourced from nixhost, see below) can likewise legitimately resolve to nothing. All
  # of these can be `null` while NixOS is still forcing `config` on the way to
  # `system.build.toplevel` -- well before, and independent of, whichever order `assertions`
  # happens to be checked in. Indexing any of them directly would raise a raw, unhelpful Nix
  # type error instead of this module's own friendly, guest-named assertion below. So every
  # render path goes through a safe fallback here; the fallback values are never seen by a real
  # user, because `assertions` is what actually stops the build.
in
guestType
