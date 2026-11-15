# SPDX-License-Identifier: MIT OR Apache-2.0
# cwld — the DEPLOYMENT of the VM/GPU workload runtime on a libvirt/QEMU host.
#
# SCOPE: this module deploys; the software is the `cwld` crate (and, once published, `clnx`, the
# Linux driver behind the standard interface). What a host gets when it enables this:
#   - the `cwld` binary in the system profile (and `clnx` when its package is set);
#   - the class data file `/etc/cwld/classes.json`, generated from options, validated at eval time
#     against the rules cwld itself enforces at load (so a bad class fails the build, not the host);
#   - the per-instance virtio-serial channel convention the conductor daemon (`cdct serve`, see
#     nixgpu's `nixgpu.conductor`) listens on: one Unix socket per instance under `channelDir`,
#     with `channelXml` producing the libvirt <channel> element a guest's `extraDomainXML` takes;
#   - ordering: libvirtd starts after the conductor, so a channel's socket exists when QEMU
#     connects (events, not retry timers).
#
# The libvirt/QEMU host stance itself is `nixvm.host` (modules/vm-host); this module REQUIRES it
# rather than restating it. IOMMU/VFIO and the GPU's PCI functions are hardware facts and live in
# the hardware layer (nixgpu); nothing here touches the GPU. OFF until a host sets
# `nixvm.cwld.enable`; no host does yet.
{
  lib,
  config,
  ...
}:
let
  inherit (lib) mkOption mkEnableOption types;
  cfg = config.nixvm.cwld;
  render = import ./render.nix { inherit lib; };

  memoryType = types.submodule {
    options = {
      kind = mkOption {
        type = types.enum [
          "fixed"
          "balloon"
        ];
        description = "A fixed claim (VFIO-pinned) or a balloon between a floor and a ceiling.";
      };
      fixedMiB = mkOption {
        type = types.ints.positive;
        default = 24 * 1024;
        description = "The fixed claim in MiB (kind = fixed).";
      };
      minMiB = mkOption {
        type = types.ints.positive;
        default = 1024;
        description = "The balloon floor in MiB (kind = balloon).";
      };
      maxMiB = mkOption {
        type = types.ints.positive;
        default = 24 * 1024;
        description = "The balloon ceiling in MiB (kind = balloon).";
      };
      sizeClassesMiB = mkOption {
        type = types.listOf types.ints.positive;
        default = [ ];
        description = "The sizes an instance may take as its ceiling (kind = balloon).";
      };
    };
  };

  classType = types.submodule {
    options = {
      memory = mkOption { type = memoryType; };
      persistence = mkOption {
        type = types.enum [
          "persistent"
          "ephemeral"
        ];
      };
      reset = mkOption {
        type = types.enum [
          "never"
          "after_each_job"
        ];
      };
      gpu = mkOption {
        type = types.enum [
          "none"
          "gpu"
        ];
        default = "none";
      };
      hibernation = mkOption {
        type = types.enum [
          "never"
          "when_idle"
        ];
        default = "never";
      };
      exec = mkOption {
        type = types.bool;
        default = false;
        description = "Whether the guest exposes command execution (the ci class only).";
      };
      freePageReporting = mkOption {
        type = types.bool;
        default = false;
      };
      readinessTimeoutSecs = mkOption {
        type = types.ints.positive;
        default = 300;
      };
      stopTimeoutSecs = mkOption {
        type = types.ints.positive;
        default = 120;
      };
    };
  };

  # The house classes, exactly as STATUS.md of the VM/GPU system decides them.
  house = {
    dev = {
      memory = {
        kind = "balloon";
        minMiB = 1024;
        maxMiB = 24 * 1024;
        sizeClassesMiB = [
          (8 * 1024)
          (12 * 1024)
          (16 * 1024)
          (24 * 1024)
        ];
      };
      persistence = "persistent";
      reset = "never";
    };
    desktop = {
      memory = {
        kind = "fixed";
        fixedMiB = 24 * 1024;
      };
      persistence = "persistent";
      reset = "never";
      gpu = "gpu";
      stopTimeoutSecs = 180;
    };
    ci = {
      memory = {
        kind = "balloon";
        minMiB = 2048;
        maxMiB = 16 * 1024;
      };
      persistence = "ephemeral";
      reset = "after_each_job";
      exec = true;
      freePageReporting = true;
      readinessTimeoutSecs = 600;
    };
    office = {
      memory = {
        kind = "balloon";
        minMiB = 4096;
        maxMiB = 24 * 1024;
      };
      persistence = "persistent";
      reset = "never";
      hibernation = "when_idle";
      freePageReporting = true;
      stopTimeoutSecs = 180;
    };
  };
in
{
  options.nixvm.cwld = {
    enable = mkEnableOption "the cwld workload runtime, its class data and the conductor channel convention on this libvirt host";

    package = mkOption {
      type = types.package;
      defaultText = lib.literalExpression "the flake's packages.<system>.cwld";
      description = "The cwld package. Set by the flake's module wrapper.";
    };

    clnxPackage = mkOption {
      type = types.nullOr types.package;
      default = null;
      description = "The Linux driver (`clnx`). null until the crate is published and wired.";
    };

    classes = mkOption {
      type = types.submodule {
        options = lib.genAttrs [ "dev" "desktop" "ci" "office" ] (_: mkOption { type = classType; });
      };
      description = ''
        The four classes (dev, desktop, ci, office) as data; every leaf defaults to the house
        rules (set below with mkDefault, so overriding one field keeps the rest). cwld
        rejects invalid data at load, and the same rules fail the build here first.
      '';
    };

    classFile = mkOption {
      type = types.path;
      readOnly = true;
      default = "/etc/cwld/classes.json";
      description = "Where the rendered class data is installed.";
    };

    channel = {
      dir = mkOption {
        type = types.path;
        default = "/run/cdct/channels";
        description = ''
          Directory of the per-instance channel sockets. MUST equal `nixgpu.conductor.channelDir`
          on the same host (both default to the same path).
        '';
      };
      target = mkOption {
        type = types.str;
        default = "org.corbet.cdct.0";
        description = "The virtio-serial port name the guest side opens (the guest tools look for this name).";
      };
      xml = mkOption {
        type = types.functionTo types.str;
        readOnly = true;
        description = "name -> the libvirt <channel> element for that instance; put it in the guest's extraDomainXML.";
      };
      group = mkOption {
        type = types.str;
        default = "cdct";
        description = "The conductor's access group; the hypervisor's account joins it when QEMU does not run as root.";
      };
    };
  };

  config = lib.mkMerge [
    {
      nixvm.cwld.classes = lib.mapAttrsRecursive (_: lib.mkDefault) house;
      nixvm.cwld.channel.xml = render.channelXml {
        inherit (cfg.channel) dir target;
      };
    }
    (lib.mkIf cfg.enable {
      assertions =
        [
          {
            assertion = config.nixvm.host.enable;
            message = "nixvm.cwld.enable needs the libvirt host stance: set nixvm.host.enable";
          }
        ]
        ++ map (message: {
          assertion = false;
          inherit message;
        }) (render.problems cfg);

      environment.systemPackages = [ cfg.package ] ++ lib.optional (cfg.clnxPackage != null) cfg.clnxPackage;

      environment.etc."cwld/classes.json".text = builtins.toJSON (render.classFile cfg.classes);

      # QEMU connects to sockets the conductor owns: the socket must exist first, and an
      # unprivileged QEMU needs the group.
      systemd.services.libvirtd = {
        after = [ "cdct.service" ];
        wants = [ "cdct.service" ];
      };
      users.users.qemu-libvirtd.extraGroups = lib.mkIf (
        !(config.virtualisation.libvirtd.qemu.runAsRoot or true)
      ) [ cfg.channel.group ];
    })
  ];
}
