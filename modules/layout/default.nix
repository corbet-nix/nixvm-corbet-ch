# SPDX-License-Identifier: MIT OR Apache-2.0
# layout — the VM tree of a host: `<pool>/<root>/<purpose>/<os>`, declared once as facts, everything else derived (lib/layout.nix).
#
# SCOPE. What a host gets when it sets `nixvm.layout.enable`:
#   - `nixvm.layout.resolved` (read-only): every path and name of the host's VM disks (dataset, zvol device, purpose directory, golden,
#     `<purpose>.<os>.vm.<label>` names), the ZFS dataset declarations of the tree (`catalog`, the nixfs catalog shape), the backup pairing
#     (`backupSources`: source -> mirror per backed-up purpose; `backupCatalog`: the mirrors' declarations) and the rows themselves. Consumers (the
#     hypervisor domains, a clone tool, a dataset plane, a backup plan) read it instead of writing a path again;
#   - the device-node ownership of every zvol row that names an `owner` (one exact udev line each);
#   - the golden tool `nixvm-golden` (packages/nixvm-golden: a golden's versions are its snapshots `@v<N>` and `@YYYY-MM-DD`; the daily in-place
#     update's root steps open (the freeze) / close / rollback, `closed` for the backup plan's pre-snapshot command, `base`, `prune`) in the system
#     profile, and as `nixvm.layout.package` for a consumer's own units;
#   - THE CLONES THAT FOLLOW (a purpose with `clone`): one root oneshot `nixvm-follow-<purpose>-<os>` each (packages/nixvm-seat; lib/units.nix) that the
#     domains' session account (`follow.user`) may start; the domains' start command starts it at a cold start: the disk is made again from the
#     golden's CURRENT version (the newest accepted one) when it moved on, the replaced disk parked under <root>/tmp (the last `tmp.keep`, default 3);
#   - THE ONE UPDATE HOST (`facts.update.host`): there, `zfs send` of the goldens other hosts receive is delegated to `facts.update.sendAs` and the
#     acceptance events are published in /run/nixvm-golden; on any other NixOS host that lists a golden, `nixvm-replica-<os>` pulls it from
#     `replicaFrom` (packages/nixvm-replica);
#   - a VM's CONFIGURATION beyond its disk (`facts.boards`, a row's `board`): board identity, TPM model, UEFI build and declared variables; with
#     `firmwareDir` set, `resolved.uefiVars <board>` is the declared variable store (a store path, built by nixvm-uefi-tpm), and the tool
#     `nixvm-uefi-tpm` (install at a cold start from the declared store and the VM's carried secret, drift, capture) is in the system profile.
# It creates NO dataset and touches no pool: the tree is made by hand or by a dataset plane fed with `resolved.catalog`; a clone tool makes the
# runtime rows. The backup plan itself (which software replicates) is the consumer's; this module only names the pairs.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption mkEnableOption types;
  cfg = config.nixvm.layout;
  layoutLib = import ../../lib/layout.nix { };
  units = import ../../lib/units.nix { inherit lib; };

  hexType = types.strMatching "([0-9a-f]{2})*";
  bootEntryType = types.submodule {
    options = {
      number = mkOption {
        type = types.ints.between 0 65535;
        description = "The entry's number: the variable Boot<NNNN> (hex).";
      };
      title = mkOption {
        type = types.str;
        description = "The entry's description.";
      };
      partition = {
        number = mkOption { type = types.ints.positive; description = "GPT partition number."; };
        start = mkOption { type = types.ints.unsigned; description = "First sector (the disk's logical sectors)."; };
        size = mkOption { type = types.ints.positive; description = "Sectors."; };
        guid = mkOption {
          type = types.strMatching "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
          description = "The GPT partition's unique GUID.";
        };
      };
      path = mkOption {
        type = types.str;
        description = "The loader's path on that partition (backslashes).";
      };
      optionalData = mkOption {
        type = hexType;
        default = "";
        description = "The entry's optional data, hex (what the guest's boot manager wrote there).";
      };
      active = mkOption {
        type = types.bool;
        default = true;
        description = "LOAD_OPTION_ACTIVE.";
      };
    };
  };
  tpmType = types.submodule {
    options = {
      model = mkOption { type = types.str; default = "tpm-tis"; description = "The TPM device model."; };
      version = mkOption { type = types.str; default = "2.0"; description = "The TPM version."; };
    };
  };
  uefiType = types.submodule {
    options = {
      code = mkOption {
        type = types.str;
        description = "The firmware code file in `firmwareDir` (the build the domain boots).";
      };
      varsTemplate = mkOption {
        type = types.str;
        description = "That build's empty variable store in `firmwareDir`: the declared store starts from it.";
      };
      secureBoot = mkOption { type = types.bool; default = false; description = "Secure Boot."; };
      enrolledKeys = mkOption { type = types.bool; default = false; description = "Secure Boot keys enrolled in the declared store."; };
      boot = mkOption {
        type = types.listOf bootEntryType;
        default = [ ];
        description = "The declared boot entries (the firmware adds its own after them).";
      };
      bootOrder = mkOption {
        type = types.listOf (types.ints.between 0 65535);
        default = [ ];
        description = "The declared boot order (entry numbers).";
      };
      carriedVendors = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "The vendor GUIDs whose variables the guest writes and depends on: kept as the VM's secret (nixvm-uefi-tpm capture), set at each cold start, watched for drift.";
      };
    };
  };
  boardType = types.submodule {
    options = {
      uuid = mkOption {
        type = types.str;
        description = "The domain's UUID (the SMBIOS system UUID the guest sees).";
      };
      smbios = mkOption {
        type = types.attrsOf (types.attrsOf types.str);
        default = { };
        description = "SMBIOS tables the guest sees (bios, system), field -> value.";
      };
      cards = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "The network cards' MAC addresses, in slot order.";
      };
      diskSerial = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The boot disk's serial number.";
      };
      tpm = mkOption { type = tpmType; default = { }; description = "The TPM model and version."; };
      uefi = mkOption { type = uefiType; description = "The UEFI build and its declared variables."; };
    };
  };

  ownerType = types.submodule {
    options = {
      user = mkOption {
        type = types.str;
        description = "Owner of the zvol's device node.";
      };
      group = mkOption {
        type = types.str;
        description = "Group of the zvol's device node.";
      };
      mode = mkOption {
        type = types.strMatching "0[0-7]{3}";
        default = "0660";
        description = "Mode of the zvol's device node.";
      };
    };
  };
  diskType = types.submodule {
    options = {
      purpose = mkOption {
        type = types.strMatching "[a-z][a-z0-9-]*";
        description = "What the disk is for (golden, headless, gpu, dev-<N>, cache, inputs, ...).";
      };
      os = mkOption {
        type = types.strMatching "[a-z][a-z0-9-]*";
        description = "What boots from it (a short name: win, mac, bsd, lnx, ...).";
      };
      hosts = mkOption {
        type = types.listOf types.str;
        description = "The hosts that have this disk.";
      };
      kind = mkOption {
        type = types.enum [
          "volume"
          "filesystem"
        ];
        default = "volume";
        description = "A zvol, or a filesystem (installer media).";
      };
      clone = mkOption {
        type = types.bool;
        default = false;
        description = "A clone of golden/<os> that follows its current version (the newest accepted one); it has no volsize of its own.";
      };
      volsize = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "Bytes; a clone has its golden's.";
      };
      domains = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "The hypervisor domains that open the disk (data for consumers).";
      };
      runtime = mkOption {
        type = types.bool;
        default = false;
        description = "Made and destroyed by a tool at run time: not declared as a dataset, never backed up.";
      };
      owner = mkOption {
        type = types.nullOr ownerType;
        default = null;
        description = "Device-node ownership of the zvol (a udev line), or none.";
      };
      board = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The VM configuration (facts.boards) the disk's domains boot with.";
      };
    };
  };
  # THE OS RULE (lib/layout.nix): one row per operating system, its disks by purpose; unset fields stay null and take the purpose's defaults
  nameType = types.strMatching "[a-z][a-z0-9-]*";
  osDiskType = types.submodule {
    options = {
      hosts = mkOption { type = types.nullOr (types.listOf types.str); default = null; description = "The hosts that have this disk (default: the OS row's)."; };
      kind = mkOption { type = types.nullOr (types.enum [ "volume" "filesystem" ]); default = null; description = "A zvol, or a filesystem."; };
      volsize = mkOption { type = types.nullOr types.ints.positive; default = null; description = "Bytes; a clone without one has its golden's."; };
      domains = mkOption { type = types.nullOr (types.listOf types.str); default = null; description = "The hypervisor domains that open the disk."; };
      runtime = mkOption { type = types.nullOr types.bool; default = null; description = "Made and destroyed by a tool at run time."; };
      owner = mkOption { type = types.nullOr ownerType; default = null; description = "Device-node ownership of the zvol."; };
      board = mkOption { type = types.nullOr types.str; default = null; description = "The VM configuration (facts.boards) the disk's domains boot with."; };
    };
  };
  osType = types.submodule {
    options = {
      os = mkOption { type = nameType; description = "The operating system's short name (win, mac, bsd, lnx, ...)."; };
      # its VM configuration, directly in the row (the fields of a `boards` entry; present when `uuid` is set): every disk of the OS boots with it
      uuid = mkOption { type = types.nullOr types.str; default = null; description = "The domains' UUID (the SMBIOS system UUID the guest sees); sets the OS row's VM configuration."; };
      smbios = mkOption { type = types.nullOr (types.attrsOf (types.attrsOf types.str)); default = null; description = "SMBIOS tables the guest sees."; };
      cards = mkOption { type = types.nullOr (types.listOf types.str); default = null; description = "The network cards' MAC addresses, in slot order."; };
      diskSerial = mkOption { type = types.nullOr types.str; default = null; description = "The boot disk's serial number."; };
      tpm = mkOption { type = types.nullOr tpmType; default = null; description = "The TPM model and version."; };
      uefi = mkOption { type = types.nullOr uefiType; default = null; description = "The UEFI build and declared variables (a `boards` entry's `uefi`)."; };
      hosts = mkOption { type = types.listOf types.str; description = "The hosts its VMs run on: there every required purpose must exist (or be an exception)."; };
      disks = mkOption { type = types.attrsOf osDiskType; default = { }; description = "Its disks, by purpose."; };
    };
  };
  purposeType = types.submodule {
    options = {
      purpose = mkOption { type = nameType; description = "The purpose (golden, headless, gpu, dev-<N>, cache, inputs, ...)."; };
      required = mkOption { type = types.bool; default = false; description = "Every OS row must have it on each of its hosts (or name it in `exceptions`)."; };
      kind = mkOption { type = types.nullOr (types.enum [ "volume" "filesystem" ]); default = null; description = "Default kind of its disks."; };
      runtime = mkOption { type = types.nullOr types.bool; default = null; description = "Default for its disks."; };
      owner = mkOption { type = types.nullOr ownerType; default = null; description = "Default device-node ownership of its disks."; };
      clone = mkOption { type = types.nullOr types.bool; default = null; description = "Its disks are clones of their OS's golden that follow its current version."; };
    };
  };
  exceptionType = types.submodule {
    options = {
      os = mkOption { type = types.str; description = "The OS row."; };
      purpose = mkOption { type = types.str; description = "The required purpose it does not have."; };
      reason = mkOption { type = types.str; description = "Why (a named exception, or a decision still pending)."; };
      domains = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Domains a row lists that no module defines because of this exception.";
      };
    };
  };
  hostType = types.submodule {
    options = {
      pool = mkOption {
        type = types.str;
        description = "The pool the host's VM tree is in.";
      };
      root = mkOption {
        type = types.str;
        default = "vm";
        description = "The tree's dataset below the pool.";
      };
      label = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The host label of the VM names (default: the host's name).";
      };
    };
  };
  factsType = types.submodule {
    options = {
      hosts = mkOption {
        type = types.attrsOf hostType;
        description = "Every host with a VM tree.";
      };
      disks = mkOption {
        type = types.listOf diskType;
        default = [ ];
        description = "One row per disk (the form without OS rows; empty when `os` is used).";
      };
      purposes = mkOption {
        type = types.listOf purposeType;
        default = [ ];
        description = "The OS rule's purposes, in order (lib/layout.nix).";
      };
      os = mkOption {
        type = types.listOf osType;
        default = [ ];
        description = "One row per operating system; the disk rows are derived from them (lib/layout.nix).";
      };
      exceptions = mkOption {
        type = types.listOf exceptionType;
        default = [ ];
        description = "The required purposes an OS row does not have, each with its reason.";
      };
      boards = mkOption {
        type = types.attrsOf boardType;
        default = { };
        description = "VM configurations beyond the disk: board identity, TPM, UEFI build and declared variables (their secret half is the consumer's).";
      };
      update = {
        keep = mkOption {
          type = types.nullOr types.ints.positive;
          default = null;
          description = "How many dated versions the retention keeps (nixvm-golden prune); null: nothing is pruned.";
        };
        host = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The ONE host the goldens are updated on; every other host a golden row lists receives it as a replica. null: each host its own.";
        };
        sendAs = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The account on the update host the replicas pull as (it is delegated `zfs send` of the goldens they receive, nothing else).";
        };
      };
      tmp = {
        keep = mkOption {
          type = types.ints.positive;
          default = 3;
          description = "How many old disks of a seat stay in the temporary area per seat and system; when another arrives the oldest is destroyed, in the swap itself.";
        };
      };
      backup = {
        hosts = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "The hosts whose purposes below are replicated.";
        };
        purposes = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "The purposes that are replicated (dev-N, updaters and caches normally are not).";
        };
        root = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The mirror root: <root>/<purpose>/<os>.";
        };
        properties = mkOption {
          type = types.attrsOf types.str;
          default = { };
          description = "Creation-time properties of the mirror hull (the source tree's encoding: casesensitivity, normalization, utf8only, acltype), inherited by the mirrors.";
        };
      };
    };
  };
  # the typed facts, with the label default applied the way the pure library expects it
  facts = cfg.facts // {
    hosts = lib.mapAttrs (
      n: h: h // { label = if h.label == null then n else h.label; }
    ) cfg.facts.hosts;
  };
  view = layoutLib.forHost facts cfg.host;
  # the declared UEFI variable store of a board (a store path, no secret in it): its build's empty store with the declared entries
  uefiVars =
    name:
    let
      b = view.boards.${name} or (throw "nixvm.layout: no board '${name}'");
    in
    if cfg.firmwareDir == null then
      throw "nixvm.layout: uefiVars needs nixvm.layout.firmwareDir"
    else
      cfg.uefiPackage.vars {
        inherit name;
        template = "${cfg.firmwareDir}/${b.uefi.varsTemplate}";
        inherit (b) uefi;
      };
  resolved = layoutLib.resolve view // {
    inherit uefiVars;
  };
  boardRows = lib.filter (r: r.board != null) view.disks;
  # the follow and replica units (lib/units.nix): the host's zfs, fuser, udevadm and ssh
  toolPath = lib.makeBinPath [
    config.boot.zfs.package
    pkgs.psmisc
    config.systemd.package
    pkgs.openssh
    pkgs.coreutils
  ];
  tools = {
    seat = cfg.seatPackage;
    replica = cfg.replicaPackage;
  };
  followUnits = units.follow {
    inherit pkgs tools;
    layout = resolved;
    user = cfg.follow.user;
    inherit (cfg.follow) saves;
    path = toolPath;
  };
  replicaUnits = units.replica {
    inherit pkgs tools;
    layout = resolved;
    from = cfg.replicaFrom;
    path = toolPath;
  };
  rowDomains = lib.unique (lib.concatMap (r: r.domains) view.disks);
  excusedDomains = lib.concatMap (e: e.domains) facts.exceptions;
  undefinedDomains = lib.filter (d: !(lib.elem d cfg.domains) && !(lib.elem d excusedDomains)) rowDomains;
  unlistedDomains = lib.filter (d: !(lib.elem d rowDomains)) cfg.domains;
  keys = map (r: "${r.purpose}/${r.os}") view.disks;
  dupes = lib.unique (lib.filter (k: lib.count (x: x == k) keys > 1) keys);
in
{
  options.nixvm.layout = {
    enable = mkEnableOption "the VM tree of this host as data (paths, names, dataset declarations, backup pairs, device ownership, the golden tool)";
    host = mkOption {
      type = types.str;
      description = "This host's name in `facts.hosts`.";
    };
    facts = mkOption {
      type = factsType;
      description = "The fleet's VM facts (see lib/layout.nix for the shape).";
    };
    resolved = mkOption {
      type = types.raw;
      readOnly = true;
      description = "The derived view of this host (lib/layout.nix `resolve`): paths, names, catalog, backup pairs, udev rules.";
    };
    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/nixvm-golden { };
      defaultText = lib.literalExpression "nixvm's nixvm-golden";
      description = "The golden tool (open / close / rollback / closed, base, prune).";
    };
    uefiPackage = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/nixvm-uefi-tpm { };
      defaultText = lib.literalExpression "nixvm's nixvm-uefi-tpm";
      description = "The UEFI/TPM state tool (its `vars` builds the declared stores).";
    };
    domains = mkOption {
      type = types.nullOr (types.listOf types.str);
      default = null;
      description = "The hypervisor domains this host's own modules define (each module adds its own). When set, every one must be listed by a row and every row's domain must be defined here or named by an exception: nothing exists that the facts did not declare.";
    };
    seatPackage = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/nixvm-seat { nixvm-golden = cfg.package; };
      defaultText = lib.literalExpression "nixvm's nixvm-seat";
      description = "The follow tool of the clones (follow / back / release / tmp / status).";
    };
    replicaPackage = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/nixvm-replica { nixvm-golden = cfg.package; };
      defaultText = lib.literalExpression "nixvm's nixvm-replica";
      description = "The replica tool (pull / follow).";
    };
    followHook = mkEnableOption ''
      the libvirt qemu prepare hook that starts each follow unit. When enabled and
      `resolved.follows` is non-empty, the system libvirt domains named by each
      follow row start that row's follow unit at the qemu `prepare` hook, before
      the domain opens its disk; a refusal (the disk is open, a saved session
      exists) is logged and never stops the start. Session domains are unaffected:
      their start commands start the follow unit.
    '';
    follow = {
      user = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The account whose session runs the domains of the clones that follow: it may start their follow units (polkit). Required when a clone follows here.";
      };
      saves = mkOption {
        type = types.attrsOf (types.listOf types.str);
        default = { };
        example = { "headless/win" = [ "/home/alice/.config/libvirt/qemu/save/win.save" ]; };
        description = "Per `<purpose>/<os>`: files whose existence means a saved session of the disk's domain (its follow is refused while one exists).";
      };
    };
    replicaFrom = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "The ssh destination of the update host (this host's ssh configuration resolves it); required when a golden here is a replica.";
    };
    firmwareDir = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = lib.literalExpression ''"''${config.virtualisation.libvirtd.qemu.package}/share/qemu"'';
      description = "The directory of the firmware builds the domains boot (code and empty variable stores, as `facts.boards.<b>.uefi` names them).";
    };
  };

  config = lib.mkIf cfg.enable {
    nixvm.layout.resolved = resolved;
    assertions = [
      {
        assertion = facts.hosts ? ${cfg.host};
        message = "nixvm.layout: host '${cfg.host}' is not in facts.hosts";
      }
      {
        assertion = dupes == [ ];
        message = "nixvm.layout: more than one disk row for ${lib.concatStringsSep ", " dupes} on ${cfg.host}";
      }
      {
        assertion = lib.all (r: r.owner == null || r.kind == "volume") view.disks;
        message = "nixvm.layout: an owner is only for a volume (a zvol's device node)";
      }
      {
        assertion = lib.all (r: view.boards ? ${r.board}) boardRows;
        message = "nixvm.layout: a row names a board that facts.boards does not have";
      }
      {
        assertion = lib.all (b: !b.uefi.secureBoot && !b.uefi.enrolledKeys) (lib.attrValues view.boards);
        message = "nixvm.layout: Secure Boot and enrolled keys are not built into a declared store yet (nixvm-uefi-tpm vars)";
      }
      {
        assertion = view.errors == [ ];
        message = "nixvm.layout: the OS rule on ${cfg.host}: ${lib.concatStringsSep "; " view.errors}";
      }
      {
        assertion = cfg.domains == null || (undefinedDomains == [ ] && unlistedDomains == [ ]);
        message = "nixvm.layout: domains on ${cfg.host}: listed by a row but defined by no module and named by no exception: [${lib.concatStringsSep " " undefinedDomains}]; defined but listed by no row: [${lib.concatStringsSep " " (if cfg.domains == null then [ ] else unlistedDomains)}]";
      }
      {
        assertion = !(lib.elem cfg.host facts.backup.hosts) || facts.backup.root != null;
        message = "nixvm.layout: backup.hosts lists ${cfg.host} but backup.root is not set";
      }
      {
        assertion = resolved.follows == [ ] || cfg.follow.user != null;
        message = "nixvm.layout: clones follow on ${cfg.host} (${lib.concatMapStringsSep ", " (f: f.disk) resolved.follows}): set nixvm.layout.follow.user";
      }
      {
        assertion = resolved.replicas == [ ] || cfg.replicaFrom != null;
        message = "nixvm.layout: ${cfg.host} receives goldens from ${resolved.updateHost}: set nixvm.layout.replicaFrom";
      }
    ];
    systemd.services =
      followUnits.services
      // lib.optionalAttrs (resolved.replicas != [ ]) replicaUnits.services
      // units.send { inherit pkgs; layout = resolved; path = toolPath; };
    security.polkit.extraConfig = lib.mkIf (resolved.follows != [ ]) followUnits.polkit;
    virtualisation.libvirtd.hooks.qemu = lib.mkIf (cfg.followHook && resolved.follows != [ ]) {
      nixvm-follow = pkgs.writeShellScript "nixvm-follow-hook" ''
        [ "$2" = prepare ] || exit 0
        case "$1" in
        ${lib.concatMapStrings (f: lib.concatMapStrings (d: ''
          ${lib.escapeShellArg d}) ${config.systemd.package}/bin/systemctl start ${f.service}.service || echo "nixvm-follow: ${f.disk} did not follow its golden (journalctl -u ${f.service}); $1 starts on it as it is" >&2 ;;
        '') f.domains) resolved.follows}
        esac
        exit 0
      '';
    };
    systemd.tmpfiles.rules = lib.optional (resolved.isUpdateHost && resolved.sources != [ ]) "d /run/nixvm-golden 0755 root root -";
    networking.networkmanager.dispatcherScripts = lib.mkIf (resolved.replicas != [ ] && config.networking.networkmanager.enable) [
      { source = pkgs.writeText "nixvm-replica-dispatcher" replicaUnits.dispatcher; }
    ];
    services.udev.extraRules = lib.mkIf (resolved.udevRules != "") ''
      # the VM disks' device nodes (nixvm.layout: the rows that name an owner)
      ${resolved.udevRules}
    '';
    environment.systemPackages =
      [ cfg.package ]
      ++ lib.optional (view.boards != { }) cfg.uefiPackage
      ++ lib.optional (resolved.follows != [ ]) cfg.seatPackage
      ++ lib.optional (resolved.replicas != [ ]) cfg.replicaPackage;
  };
}
