# SPDX-License-Identifier: MIT OR Apache-2.0
{
  buildPkgs,
  pkgs,
  lib,
  system,
  vmHostModule,
  guestsModule,
  archModule,
  cwldModule,
  layoutModule,
}:
let
  domainXml = import ../lib/domain-xml.nix { inherit lib; };
  stubs = import ./stub-modules.nix { inherit lib; };
  cat = import ../lib/toolchain.nix { };
  resolve = import ../lib/resolve.nix { inherit lib; };

  check = name: ok: detail: { inherit name ok detail; };

  # ── Stubs every fixture below needs to reach system.build.toplevel ──────────────────
  bootStub = {
    fileSystems."/" = {
      device = "nodev";
      fsType = "tmpfs";
    };
    boot.loader.grub = {
      enable = true;
      devices = [ "nodev" ];
    };
    networking.hostName = "example-vm-host";
    system.stateVersion = "25.05";
  };

  evalNixos =
    extraModules:
    (lib.nixosSystem {
      inherit system;
      modules = [
        vmHostModule
        guestsModule
        bootStub
      ]
      ++ extraModules;
    }).config;

  # Mirrors nixlxc's own `buildFails`: forcing `system.build.toplevel` is what actually
  # runs `assertions` (a bare read of `.config.assertions` is a passive list nobody
  # enforced yet). `seq` reaches the wrapping throw without deep-forcing, or building,
  # the whole system closure; the string context is discarded so this stays an EVAL
  # check, never a build.
  buildFails =
    extraModules:
    !(builtins.tryEval (
      builtins.seq (builtins.unsafeDiscardStringContext (evalNixos extraModules).system.build.toplevel.drvPath) true
    )).success;

  # ── Fixtures ─────────────────────────────────────────────────────────────────────
  cfg-host-only = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
    }
  ];

  # nixhost declares the full envelope for this guest by name -- ram AND cpu -- so this
  # fixture doubles as both "the passing guest" and the source for every
  # render-content check below.
  cfg-one-guest = evalNixos [
    stubs.hostEnvStub
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixhost.environments.example-guest = {
        resources.ram.limitMiB = 8192;
        resources.cpu.quotaCores = 4;
      };
      nixvm.guests.example-guest = {
        disks.vda.source = "/dev/zvol/pool/example-guest";
      };
    }
  ];

  cfg-guest-own-bridge = evalNixos [
    stubs.hostEnvStub
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
      nixvm.guests.example-guest = {
        network.bridge = "otherbr0";
        disks.vda.source = "/dev/zvol/pool/example-guest";
      };
    }
  ];

  cfg-guest-autostart = evalNixos [
    stubs.hostEnvStub
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
      nixvm.guests.example-guest = {
        autostart = true;
        disks.vda.source = "/dev/zvol/pool/example-guest";
      };
    }
  ];

  cfg-storage-pool = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        storagePools.file-backed = {
          path = "/var/lib/libvirt/pools/file-backed";
          autostart = false;
        };
      };
    }
  ];

  # zvolBacked pool whose declared `fileSystems` entry already carries "nossd" -- the
  # passing direction for the known gotcha.
  cfg-zvol-pool-ok = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        storagePools.on-zvol = {
          path = "/mnt/zvol-pool";
          zvolBacked = true;
        };
      };
      fileSystems."/mnt/zvol-pool" = {
        device = "/dev/zvol/pool/dataset";
        fsType = "btrfs";
        options = [ "nossd" ];
      };
    }
  ];

  xmlTextOf = cfg: name: cfg.environment.etc."nixvm/guests/${name}.xml".text;

  # ── Second-plane evaluation: modules/vm-host/arch.nix against the system-manager stand-in ────
  #
  # A plain `lib.evalModules`, NOT `lib.nixosSystem`: composing the NixOS module set would
  # declare every NixOS option and defeat the entire purpose, which is that the option surface
  # here is exactly system-manager's and nothing beyond it. `pkgs` is threaded through
  # `specialArgs` because system-manager provides it too -- so the `stub-rejects-the-nixos-
  # backend` check below fails for the reason it is meant to (an undeclared NixOS option) rather
  # than incidentally, on a missing module argument.
  evalArch =
    extraModules:
    (lib.evalModules {
      modules = [
        stubs.systemManagerPlaneStub
        archModule
      ]
      ++ extraModules;
      specialArgs = { inherit pkgs; };
    }).config;

  # Force everything this backend actually SETS, and nothing else.
  #
  # ⚠ NOT `builtins.deepSeq` on the whole `.config`, which is what this started as and which does
  # not terminate the moment `environment.systemPackages` is non-empty: a package derivation is
  # self-referential (`.all`, `.overrideAttrs`, `passthru`), so deep-forcing one recurses until
  # Nix reports "stack overflow; max-call-depth exceeded" -- an explosion rather than a named
  # failure, and one that would fire on a perfectly CORRECT config the day the catalogue gains
  # its first `arch = null` row. So the package list is forced by LENGTH, which proves it was
  # computed without walking into a derivation, and every other output is forced for real.
  forceArch =
    c:
    builtins.deepSeq [
      c.nixvm.host.archPackages
      c.nixvm.host.aurPackages
      c.nixvm.host.unavailableOnArch
      (builtins.length c.environment.systemPackages)
      (map (e: e.text) (lib.attrValues c.environment.etc))
      (map (s: s.script) (lib.attrValues c.systemd.services))
      (map (a: a.message) (lib.filter (a: !a.assertion) c.assertions))
      c.warnings
    ] true;

  # `deepSeq` on `.config`, not `seq`: the undeclared-option error is raised while the module
  # system assembles `config`, and stopping at weak-head-normal-form would leave it unforced.
  # Safe here in a way `forceArch` above is not: every probe below sets a handful of scalars and
  # no module that could put a derivation in the result.
  planeEvalFails =
    modules:
    !(builtins.tryEval (
      builtins.deepSeq
        (lib.evalModules {
          modules = [ stubs.systemManagerPlaneStub ] ++ modules;
          specialArgs = { inherit pkgs; };
        }).config
        true
    )).success;

  # The Arch plane has no `system.build.toplevel` to force, so a failing assertion is read
  # straight off `config.assertions` -- the same list system-manager's own activation checks.
  archAssertionFires =
    cfgArch: needle: lib.any (a: !a.assertion && lib.hasInfix needle a.message) cfgArch.assertions;

  arch-host = evalArch [ { nixvm.host.enable = true; } ];
  arch-disabled = evalArch [ { } ];
  arch-tools = evalArch [
    {
      nixvm.host = {
        enable = true;
        tools = [
          "manager"
          "viewer"
          "images"
          "cloudInit"
          "installer"
          "osinfo"
        ];
      };
    }
  ];
  arch-foreign = evalArch [
    {
      nixvm.host = {
        enable = true;
        foreignArchitectures = [
          "aarch64"
          "riscv"
        ];
      };
    }
  ];
  arch-remote-only = evalArch [
    {
      nixvm.host.remotes.vmhost.uri = "qemu+ssh://root@vmhost.example/system";
    }
  ];
  arch-pool-zvol = evalArch [
    {
      nixvm.host = {
        enable = true;
        storagePools.on-zvol = {
          path = "/mnt/zvol-pool";
          zvolBacked = true;
        };
      };
    }
  ];

  # ── NixOS-plane fixtures for the architecture and tooling selection ─────────────────────────
  qemuOf = cfg: cfg.virtualisation.libvirtd.qemu.package;
  targetListOf =
    cfg: lib.filter (f: lib.hasPrefix "--target-list=" f) ((qemuOf cfg).configureFlags or [ ]);
  # Joined rather than indexed, because the FAILING state of these checks is precisely "there is
  # no --target-list flag at all" (that is what the build-everything qemu looks like). A check
  # that reaches for `builtins.head` of that list stops being a failing check and becomes a raw
  # eval error, which reports nothing about which property broke.
  targetListStr = cfg: lib.concatStringsSep " " (targetListOf cfg);

  # Computed from the evaluation's own platform, never spelled "i386-softmmu,x86_64-softmmu":
  # this flake declares aarch64-linux as well, CI runs `nix flake check --all-systems`, and a
  # check that hard-codes one host architecture's targets fails on the other for a reason that
  # has nothing to do with the property it is testing.
  expectedNativeTargets = lib.optional pkgs.stdenv.hostPlatform.isx86_64 "i386-softmmu" ++ [
    "${pkgs.stdenv.hostPlatform.qemuArch}-softmmu"
  ];

  # s390x is native on no system this flake declares, so it is a safe stand-in for "a foreign
  # architecture" on every one of them. riscv and mips serve as the negatives for the same reason.
  cfg-nixos-default-arch = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
    }
  ];
  cfg-nixos-foreign-arch = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        foreignArchitectures = [ "s390x" ];
      };
    }
  ];
  cfg-nixos-tools = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        tools = [
          "manager"
          "installer"
          "viewer"
        ];
      };
    }
  ];
  cfg-nixos-remote = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        remotes.vmhost.uri = "qemu+ssh://root@vmhost.example/system";
      };
    }
  ];

  pkgNames = cfg: map (p: p.pname or p.name or "?") cfg.environment.systemPackages;

  # ── Fixture entry tables for lib/resolve.nix, in the shapes lib/toolchain.nix lacks ──────────
  #
  # The real catalogue has no `aur = true` row and no `arch = null` row, so the AUR split and the
  # nixpkgs-only-on-Arch split return identical results against it whether they work or are
  # no-ops -- see lib/resolve.nix's own header for why that makes a catalogue-only test worthless
  # for those two branches. These are the missing inputs.
  repoEntry = {
    name = "repo";
    arch = "repo";
    nixpkgs = "repo";
  };
  aurEntry = {
    name = "aurthing";
    arch = "aurthing";
    aur = true;
    nixpkgs = "aurthing";
  };
  # The shape the real catalogue has no instance of: no Arch source at all, official repo or AUR.
  # The one case where an Arch host may reach for nixpkgs, because no distro copy exists to race.
  nixpkgsOnlyEntry = {
    name = "nowhereonarch";
    arch = null;
    nixpkgs = "nowhereonarch";
  };
  # Exists in nixpkgs, but virtualisation.libvirtd delivers it there -- must be published for
  # pacman and withheld from the NixOS install list.
  viaLibvirtdEntry = {
    name = "daemonish";
    arch = "daemonish";
    nixpkgs = "daemonish";
    viaLibvirtd = true;
  };
  allEntries = [
    repoEntry
    aurEntry
    nixpkgsOnlyEntry
    viaLibvirtdEntry
  ];

  # ── fact-wiring fixtures: `lib.probeFact` proven THROUGH the real `modules/guests` ──────
  #
  # One guest declared in every fixture below (`cfg != { }`), so `config.warnings` is actually
  # computed -- but `.warnings` is a plain attribute read, never `system.build.toplevel`, so it
  # evaluates the same whether or not the fixture's OWN, unrelated `memoryRequiredAssertions`
  # would also fail the build (see that assertion's own header: a libvirt guest cannot omit
  # `<memory>`, so unlike nixlxc's identical-looking ceiling, nixvm's own ram requirement is
  # loud on BOTH "nixhost absent" and "nixhost renamed" already, before `lib.probeFact` was ever
  # adopted). What `lib.probeFact` adds is a signal that tells the two apart, which the ambiguous
  # pre-existing assertion message ("... is not set (or nixhost is not imported ...)") could not:
  # state (a) must still warn zero times; state (c) must warn exactly once, naming the option.
  quietGuest = name: {
    nixvm.host = {
      enable = true;
      bridge = "examplebr0";
    };
    nixvm.guests.${name}.disks.vda.source = "/dev/zvol/pool/${name}";
  };

  cfg-facts-no-nixhost-at-all = evalNixos [ (quietGuest "example-guest") ];

  cfg-facts-nixhost-renamed = evalNixos [
    stubs.hostEnvironmentsRenamedStub
    (quietGuest "example-guest")
  ];

  # ── Pure xml-render checks: no nixosSystem at all --------------------------------
  baseGuest = {
    memoryMiB = 4096;
    cpu = {
      cores = 2;
      model = "host-passthrough";
    };
    firmware = "uefi";
    clockOffset = "localtime";
    autostart = false;
    tpm.enable = false;
    graphics = {
      enable = true;
      type = "vnc";
      listenAddress = "127.0.0.1";
    };
    network = {
      bridge = null;
      model = "virtio";
      macAddress = null;
    };
    disks.vda = {
      sourceType = "zvol";
      source = "/dev/zvol/pool/unit-test";
      bus = "virtio";
    };
    extraDomainXML = "";
  };

  render =
    guest:
    domainXml.mkDomainXML {
      name = "unit-test-guest";
      inherit guest;
      bridge = "examplebr0";
    };

in
{
  inherit
    buildPkgs
    pkgs
    lib
    system
    vmHostModule
    guestsModule
    archModule
    domainXml
    stubs
    cat
    resolve
    check
    bootStub
    evalNixos
    buildFails
    cwldModule
    layoutModule
    cfg-host-only
    cfg-one-guest
    cfg-guest-own-bridge
    cfg-guest-autostart
    cfg-storage-pool
    cfg-zvol-pool-ok
    xmlTextOf
    evalArch
    forceArch
    planeEvalFails
    archAssertionFires
    arch-host
    arch-disabled
    arch-tools
    arch-foreign
    arch-remote-only
    arch-pool-zvol
    qemuOf
    targetListOf
    targetListStr
    expectedNativeTargets
    cfg-nixos-default-arch
    cfg-nixos-foreign-arch
    cfg-nixos-tools
    cfg-nixos-remote
    pkgNames
    repoEntry
    aurEntry
    nixpkgsOnlyEntry
    viaLibvirtdEntry
    allEntries
    quietGuest
    cfg-facts-no-nixhost-at-all
    cfg-facts-nixhost-renamed
    baseGuest
    render
    ;
}
