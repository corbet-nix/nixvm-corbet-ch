# SPDX-License-Identifier: MIT OR Apache-2.0
# layout — the VM tree of a host: `<pool>/<root>/<purpose>/<os>`, declared once as facts, everything else derived (lib/layout.nix).
#
# SCOPE. What a host gets when it sets `nixvm.layout.enable`:
#   - `nixvm.layout.resolved` (read-only): every path and name of the host's VM disks (dataset, zvol device, purpose directory, golden, a row's base
#     version, `<purpose>.<os>.vm.<label>` names), the ZFS dataset declarations of the tree (`catalog`, the nixfs catalog shape), the backup pairing
#     (`backupSources`: source -> mirror per backed-up purpose; `backupCatalog`: the mirrors' declarations) and the rows themselves. Consumers (the
#     hypervisor domains, a clone tool, a dataset plane, a backup plan) read it instead of writing a path again;
#   - the device-node ownership of every zvol row that names an `owner` (one exact udev line each);
#   - the golden tool `nixvm-golden` (packages/nixvm-golden: a golden's versions are its snapshots `@v<N>`; `base`, `accept` = a clone promoted into
#     the golden's place without a copy, `prune` = keep the newest N and every version in use) in the system profile, and as `nixvm.layout.package`
#     for a consumer's own units.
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
      base = mkOption {
        type = types.nullOr (types.strMatching "v[0-9]+");
        default = null;
        description = "The version of golden/<os> a clone is made from.";
      };
      volsize = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "Bytes; a clone without one has its golden's.";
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
        description = "One row per disk.";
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
  resolved = layoutLib.resolve view;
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
      description = "The golden tool (base / accept / prune).";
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
        assertion = lib.all (r: r.base == null || lib.elem "golden/${r.os}" keys) view.disks;
        message = "nixvm.layout: a row with a base version needs the golden/<os> row on the same host";
      }
      {
        assertion = !(lib.elem cfg.host facts.backup.hosts) || facts.backup.root != null;
        message = "nixvm.layout: backup.hosts lists ${cfg.host} but backup.root is not set";
      }
    ];
    services.udev.extraRules = lib.mkIf (resolved.udevRules != "") ''
      # the VM disks' device nodes (nixvm.layout: the rows that name an owner)
      ${resolved.udevRules}
    '';
    environment.systemPackages = [ cfg.package ];
  };
}
