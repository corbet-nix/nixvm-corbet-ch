# SPDX-License-Identifier: MIT OR Apache-2.0
# The VM tree (modules/layout, lib/layout.nix): real NixOS evaluations of a two-host fleet, reading the RESULTING values.
{
  lib,
  check,
  evalNixos,
  buildFails,
  layoutModule,
  ...
}:
let
  facts = {
    hosts = {
      big = {
        pool = "tank";
      };
      lap = {
        pool = "tank";
        label = "laptop";
      };
    };
    disks = [
      {
        purpose = "golden";
        os = "win";
        hosts = [
          "big"
          "lap"
        ];
        volsize = 4096 * 1024;
      }
      {
        purpose = "golden";
        os = "mac";
        hosts = [ "big" ];
        volsize = 8192 * 1024;
      }
      {
        purpose = "headless";
        os = "win";
        hosts = [
          "big"
          "lap"
        ];
        base = "v5";
        owner = {
          user = "alice";
          group = "disk";
        };
      }
      {
        purpose = "dev-0";
        os = "mac";
        hosts = [ "big" ];
        base = "v6";
        runtime = true;
        owner = {
          user = "root";
          group = "kvm";
        };
      }
      {
        purpose = "cache";
        os = "mac";
        hosts = [ "big" ];
        volsize = 64 * 1024;
        owner = {
          user = "root";
          group = "kvm";
        };
      }
      {
        purpose = "inputs";
        os = "mac";
        hosts = [ "big" ];
        kind = "filesystem";
      }
    ];
    backup = {
      hosts = [ "big" ];
      purposes = [
        "golden"
        "headless"
        "inputs"
      ];
      root = "cold/backups/big/vm";
      properties.casesensitivity = "sensitive";
    };
  };
  on =
    host:
    evalNixos [
      layoutModule
      {
        nixvm.layout = {
          enable = true;
          inherit host facts;
        };
      }
    ];
  big = (on "big").nixvm.layout.resolved;
  lap = (on "lap").nixvm.layout.resolved;
  rules = (on "big").services.udev.extraRules;
  pure = import ../lib/layout.nix { };
  pureLap = pure.layout (
    facts
    // {
      hosts = facts.hosts // {
        big = facts.hosts.big // {
          label = "big";
        };
      };
    }
  ) "lap";
  # a VM configuration (facts.boards) and the daily update's facts
  boardFacts = facts // {
    disks = map (r: if r.purpose == "headless" && r.os == "win" then r // { board = "win"; base = "2026-12-10"; } else r) facts.disks;
    boards.win = {
      uuid = "00000000-0000-4000-8000-000000000001";
      smbios.system.product = "Example";
      cards = [ "02:00:00:00:00:01" ];
      uefi = {
        code = "edk2-x86_64-code.fd";
        varsTemplate = "edk2-i386-vars.fd";
        boot = [
          {
            number = 3;
            title = "Example";
            partition = {
              number = 1;
              start = 2048;
              size = 131072;
              guid = "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d";
            };
            path = "\\EFI\\Example\\boot.efi";
          }
        ];
        bootOrder = [ 3 ];
        carriedVendors = [ "11111111-2222-4333-8444-555555555555" ];
      };
    };
    update.keep = 3;
  };
  withFacts = f: extra: [
    layoutModule
    {
      nixvm.layout = {
        enable = true;
        host = "big";
        facts = f;
      } // extra;
    }
  ];
  boarded = evalNixos (withFacts boardFacts { firmwareDir = "/firmware"; });
  bb = boarded.nixvm.layout.resolved;
  # THE OS RULE: the same fleet as one row per OS; mac has no headless and win no dev-0, both named as exceptions
  kvm = {
    user = "root";
    group = "kvm";
  };
  osFacts = removeAttrs facts [ "disks" ] // {
    purposes = [
      { purpose = "golden"; required = true; }
      { purpose = "headless"; required = true; }
      { purpose = "dev-0"; required = true; runtime = true; owner = kvm; }
      { purpose = "cache"; owner = kvm; }
      { purpose = "inputs"; kind = "filesystem"; }
    ];
    os = [
      {
        os = "win";
        hosts = [ "big" ];
        disks = {
          golden = { hosts = [ "big" "lap" ]; volsize = 4096 * 1024; };
          headless = { hosts = [ "big" "lap" ]; base = "v5"; owner = { user = "alice"; group = "disk"; }; };
        };
      }
      {
        os = "mac";
        hosts = [ "big" ];
        disks = {
          golden.volsize = 8192 * 1024;
          dev-0.base = "v6";
          cache.volsize = 64 * 1024;
          inputs = { };
        };
      }
    ];
    exceptions = [
      { os = "win"; purpose = "dev-0"; reason = "example: no clone"; }
      { os = "mac"; purpose = "headless"; reason = "example: no seat"; domains = [ "mac-seat" ]; }
    ];
  };
  onOs =
    f: host: extra:
    evalNixos [
      layoutModule
      {
        nixvm.layout = {
          enable = true;
          inherit host;
          facts = f;
        } // extra;
      }
    ];
  osBig = (onOs osFacts "big" { }).nixvm.layout.resolved;
  osLap = (onOs osFacts "lap" { }).nixvm.layout.resolved;
  osFails = f: extra: buildFails [
    layoutModule
    {
      nixvm.layout = {
        enable = true;
        host = "big";
        facts = f;
      } // extra;
    }
  ];
  # an OS row that carries its VM configuration directly: every disk of that OS boots with it
  osIdFacts = osFacts // {
    os = map (o: if o.os == "win" then o // { inherit (boardFacts.boards.win) uuid smbios cards uefi; } else o) osFacts.os;
  };
  osId = (onOs osIdFacts "big" { firmwareDir = "/firmware"; }).nixvm.layout.resolved;
  withDomains = f: f // { os = map (o: if o.os == "win" then o // { disks = o.disks // { headless = o.disks.headless // { domains = [ "seat" ]; }; }; } else o) f.os; };
  withDisks = disks: [
    layoutModule
    {
      nixvm.layout = {
        enable = true;
        host = "big";
        facts = facts // {
          inherit disks;
        };
      };
    }
  ];
in
[
  (check "layout/paths-are-pool-root-purpose-os" (
    big.dataset "dev-0" "mac" == "tank/vm/dev-0/mac"
    && big.zvol "headless" "win" == "/dev/zvol/tank/vm/headless/win"
    && big.dir "inputs" == "/tank/vm/inputs"
  ) "${big.dataset "dev-0" "mac"} ${big.zvol "headless" "win"} ${big.dir "inputs"}")
  (check "layout/version-is-the-rows-base-on-its-golden" (
    big.version "dev-0" "mac" == "tank/vm/golden/mac@v6"
  ) (big.version "dev-0" "mac"))
  (check "layout/names-carry-the-host-label" (
    lap.hostName "headless" "win" == "headless.win.vm.laptop"
    && big.serviceName "dev-0" "mac" == "dev-0-mac-vm-big"
  ) "${lap.hostName "headless" "win"} ${big.serviceName "dev-0" "mac"}")
  (check "layout/a-host-sees-only-its-rows" (
    map (r: "${r.purpose}/${r.os}") lap.disks == [
      "golden/win"
      "headless/win"
    ]
  ) (toString (map (r: "${r.purpose}/${r.os}") lap.disks)))
  (check "layout/catalog-declares-the-tree-but-no-runtime-row" (
    lib.attrNames big.catalog == [
      "tank/vm"
      "tank/vm/cache"
      "tank/vm/cache/mac"
      "tank/vm/dev-0"
      "tank/vm/golden"
      "tank/vm/golden/mac"
      "tank/vm/golden/win"
      "tank/vm/headless"
      "tank/vm/headless/win"
      "tank/vm/inputs"
      "tank/vm/inputs/mac"
    ]
  ) (toString (lib.attrNames big.catalog)))
  (check "layout/a-golden-is-a-readonly-volume-a-clone-takes-its-goldens-size" (
    big.catalog."tank/vm/golden/win".properties.readonly == "on"
    && big.catalog."tank/vm/headless/win".properties.volsize == toString (4096 * 1024)
    && !(big.catalog."tank/vm/headless/win".properties ? readonly)
    && big.catalog."tank/vm/inputs/mac".properties.recordsize == "1M"
  ) (builtins.toJSON big.catalog."tank/vm/headless/win"))
  (check "layout/backup-pairs-one-source-per-backed-up-purpose" (
    big.backupSources == {
      "tank/vm/golden" = "cold/backups/big/vm/golden";
      "tank/vm/headless" = "cold/backups/big/vm/headless";
      "tank/vm/inputs" = "cold/backups/big/vm/inputs";
    }
  ) (builtins.toJSON big.backupSources))
  (check "layout/backup-mirrors-are-receive-created-under-a-readonly-hull" (
    big.backupCatalog."cold/backups/big/vm".properties.readonly == "on"
    && big.backupCatalog."cold/backups/big/vm".properties.casesensitivity == "sensitive"
    && big.backupCatalog."cold/backups/big/vm/golden/win".create == "manual"
    && big.backupCatalog."cold/backups/big/vm/headless/win".type == "volume"
    && !(big.backupCatalog ? "cold/backups/big/vm/cache")
    && !(big.backupCatalog ? "cold/backups/big/vm/dev-0")
  ) (toString (lib.attrNames big.backupCatalog)))
  (check "layout/a-host-outside-backup-hosts-has-no-pairs" (
    lap.backupSources == { } && lap.backupCatalog == { }
  ) (builtins.toJSON lap.backupSources))
  (check "layout/udev-one-exact-line-per-owned-zvol" (
    lib.hasInfix ''SYMLINK=="zvol/tank/vm/headless/win", OWNER="alice", GROUP="disk", MODE="0660"'' rules
    && lib.hasInfix ''SYMLINK=="zvol/tank/vm/dev-0/mac", OWNER="root", GROUP="kvm"'' rules
    && !(lib.hasInfix "inputs" rules)
  ) rules)
  (check "layout/the-golden-tool-is-installed" (lib.any (
    p: (p.name or "") == "nixvm-golden"
  ) (on "big").environment.systemPackages) "")
  (check "layout/the-pure-library-agrees-with-the-module" (
    pureLap.zvol "headless" "win" == lap.zvol "headless" "win" && pureLap.catalog == lap.catalog
  ) (pureLap.zvol "headless" "win"))
  (check "layout/a-duplicate-row-is-refused" (buildFails (
    withDisks (
      facts.disks
      ++ [
        {
          purpose = "cache";
          os = "mac";
          hosts = [ "big" ];
        }
      ]
    )
  )) "")
  (check "layout/an-owner-on-a-filesystem-is-refused" (buildFails (
    withDisks (
      facts.disks
      ++ [
        {
          purpose = "inputs";
          os = "win";
          hosts = [ "big" ];
          kind = "filesystem";
          owner = {
            user = "a";
            group = "b";
          };
        }
      ]
    )
  )) "")
  (check "layout/a-base-without-its-golden-is-refused" (buildFails (
    withDisks (
      facts.disks
      ++ [
        {
          purpose = "dev-0";
          os = "bsd";
          hosts = [ "big" ];
          base = "v1";
        }
      ]
    )
  )) "")
  (check "layout/off-by-default-adds-no-udev-line" (
    !(lib.hasInfix "zvol/tank" (evalNixos [ layoutModule ]).services.udev.extraRules)
  ) "")
  (check "layout/a-row-resolves-its-board-and-a-dated-base" (
    (bb.board "headless" "win").uuid == "00000000-0000-4000-8000-000000000001"
    && bb.board "golden" "win" == null
    && bb.version "headless" "win" == "tank/vm/golden/win@2026-12-10"
    && bb.update.keep == 3
  ) (bb.version "headless" "win"))
  (check "layout/the-declared-store-is-a-build-from-the-firmware-dir" (
    lib.isDerivation (bb.uefiVars "win")
  ) "")
  (check "layout/the-uefi-tool-is-installed-with-a-board" (lib.any (
    p: (p.name or "") == "nixvm-uefi-tpm"
  ) boarded.environment.systemPackages) "")
  (check "layout/an-unknown-board-is-refused" (buildFails (
    withFacts (boardFacts // { boards = { }; }) { }
  )) "")
  (check "os-rule/the-os-rows-derive-the-same-tree-in-the-same-order" (
    osBig.disks == big.disks && osLap.disks == lap.disks && osBig.catalog == big.catalog && osBig.udevRules == big.udevRules && osBig.errors == [ ]
  ) (toString (map (r: "${r.purpose}/${r.os}") osBig.disks)))
  (check "os-rule/the-pure-library-derives-what-the-module-does" (
    map (r: "${r.purpose}/${r.os}") (pure.layout (osFacts // { hosts = facts.hosts // { big = facts.hosts.big // { label = "big"; }; }; }) "lap").disks
    == map (r: "${r.purpose}/${r.os}") osLap.disks
  ) "")
  (check "os-rule/a-missing-required-purpose-is-refused" (osFails (
    osFacts // { exceptions = lib.tail osFacts.exceptions; }
  ) { }) "")
  (check "os-rule/a-stale-exception-is-refused" (osFails (
    osFacts // { exceptions = osFacts.exceptions ++ [ { os = "mac"; purpose = "golden"; reason = "stale"; } ]; }
  ) { }) "")
  (check "os-rule/a-disk-row-beside-the-os-rows-is-refused" (osFails (
    osFacts // { disks = [ { purpose = "test-a"; os = "win"; hosts = [ "big" ]; } ]; }
  ) { }) "")
  (check "os-rule/a-purpose-outside-the-list-is-refused" (osFails (
    osFacts // { os = map (o: if o.os == "mac" then o // { disks = o.disks // { test-a = { }; }; } else o) osFacts.os; }
  ) { }) "")
  (check "os-rule/an-exception-for-an-unknown-os-is-refused" (osFails (
    osFacts // { exceptions = osFacts.exceptions ++ [ { os = "bsd"; purpose = "golden"; reason = "x"; } ]; }
  ) { }) "")
  (check "os-rule/defined-domains-match-the-rows-and-the-exceptions" (
    (onOs (withDomains osFacts) "big" { domains = [ "seat" ]; }).nixvm.layout.resolved.errors == [ ]
    && builtins.length (onOs (withDomains osFacts) "big" { domains = [ "seat" ]; }).assertions > 0
    && !(osFails (withDomains osFacts) { domains = [ "seat" ]; })
  ) "")
  (check "os-rule/a-domain-no-row-lists-is-refused" (osFails (withDomains osFacts) { domains = [ "seat" "stray" ]; }) "")
  (check "os-rule/a-listed-domain-no-module-defines-is-refused" (osFails (withDomains osFacts) { domains = [ ]; }) "")
  (check "os-rule/an-os-rows-own-configuration-applies-to-all-its-disks" (
    (osId.board "headless" "win").uuid == "00000000-0000-4000-8000-000000000001"
    && (osId.board "golden" "win").uuid == "00000000-0000-4000-8000-000000000001"
    && (osId.board "headless" "win").tpm.model == "tpm-tis"
    && osId.board "golden" "mac" == null
    && lib.isDerivation (osId.uefiVars "win")
  ) "")
  (check "os-rule/the-udev-text-does-not-depend-on-the-row-order" (
    (onOs (osFacts // { os = lib.reverseList osFacts.os; }) "big" { }).nixvm.layout.resolved.udevRules == osBig.udevRules
  ) "")
]
