# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/layout.nix — the VM tree of a host as data, and everything derived from it.
#
# THE RULE: every VM disk of a host is `<pool>/<root>/<purpose>/<os>` (root defaults to `vm`), and its name is `<purpose>.<os>.vm.<label>`. A purpose
# is what the disk is FOR (golden, headless, gpu, dev-<N>, test-a, cache, inputs, ...), the os what boots from it. A fleet declares its VMs ONCE, as the
# `facts` below; this file turns them into the per-host view and into every path, name, dataset declaration, backup pairing and udev line a host needs,
# so no consumer writes a path a second time.
#
# Facts (the consumer's private data; nixosModules.layout takes the same shape as `nixvm.layout.facts`):
#   hosts.<name>   = { pool; root ? "vm"; label ? <name>; }          the pool the host's tree is in, and the host label of its VM names
#   disks          = [ { purpose; os; hosts = [ <name> ... ];        one row per disk, on every host it lists
#                        kind ? "volume";                           "volume" (a zvol) | "filesystem" (files: installer media, ...)
#                        base ? null;                               "v<N>": the version of golden/<os> a clone is made from
#                        volsize ? null;                            bytes; a clone without one has its golden's
#                        domains ? [ ];                             the hypervisor domains that open the disk (data for the consumer)
#                        runtime ? false;                           made and destroyed by a tool at run time: not a declared dataset, never backed up
#                        owner ? null;                              { user; group; mode; } of the zvol's device node (a udev line), or null
#                        board ? null; } ]                          the name of the VM configuration in `boards` the disk's domains boot with
#   boards.<name>  = { uuid; smbios; cards; diskSerial; tpm; uefi; }  a VM's CONFIGURATION beyond its disk (modules/layout: boardType): the board
#                                                                     identity, the TPM model, the UEFI build and the declared variables. Its
#                                                                     secret half (the TPM state, the guest's own variables) is NOT here: a VM
#                                                                     secret of the consumer, installed at each cold start (nixvm-uefi-tpm)
#   update         = { rollbackPoint ? null; keep ? null; }        the daily update of the goldens (nixvm-golden): the name of the rollback
#                                                                     snapshot a run holds, and how many dated versions the retention keeps
#                                                                     (null: nothing is pruned)
#   backup         = { hosts = [ ]; purposes = [ ]; root = null;    which hosts' purposes are replicated, and the mirror root: <root>/<purpose>/<os>;
#                      properties = { }; }                          the hull's creation-time properties (the source's encoding: a received filesystem keeps it)
#
# VERSIONS: a golden's versions are its snapshots `@v<N>` (hand-cut) and `@YYYY-MM-DD` (the daily update: snapshot, boot the golden itself, update,
# shut down, test a clone, keep the day's version or roll back); `version` resolves a row's `base`. The tool (packages/nixvm-golden) is the other
# half of that rule.
{ }:
let
  inherit (builtins)
    filter
    elem
    head
    length
    listToAttrs
    attrNames
    match
    concatStringsSep
    toString
    ;
  versionRe = "v[0-9]+|[0-9]{4}-[0-9]{2}-[0-9]{2}";
  rowDefaults = {
    kind = "volume";
    base = null;
    volsize = null;
    domains = [ ];
    runtime = false;
    owner = null;
    board = null;
  };

  # the per-host view of the fleet's facts
  forHost =
    facts: host:
    let
      h =
        facts.hosts.${host} or (throw "nixvm layout: no host '${host}' in the facts (hosts: ${
          concatStringsSep ", " (attrNames (facts.hosts or { }))
        })");
      b = facts.backup or { };
    in
    {
      inherit host;
      pool = h.pool;
      root = h.root or "vm";
      label = h.label or host;
      boards = facts.boards or { };
      update = {
        rollbackPoint = null;
        keep = null;
      }
      // (facts.update or { });
      disks = map (r: removeAttrs (rowDefaults // r) [ "hosts" ]) (
        filter (r: elem host (r.hosts or [ ])) (facts.disks or [ ])
      );
      backup =
        if elem host (b.hosts or [ ]) then
          {
            purposes = b.purposes or [ ];
            root = b.root or (throw "nixvm layout: backup.hosts lists '${host}' but backup.root is not set");
            properties = b.properties or { };
          }
        else
          {
            purposes = [ ];
            root = null;
            properties = { };
          };
    };

  # everything derived from one host's view
  resolve =
    v:
    let
      treeRoot = "${v.pool}/${v.root}";
      find =
        purpose: os:
        let
          m = filter (r: r.purpose == purpose && r.os == os) v.disks;
        in
        if length m == 1 then
          head m
        else
          throw "nixvm layout: ${
            if m == [ ] then "no" else "more than one"
          } disk ${purpose}/${os} on ${v.host}";
      dataset =
        purpose: os:
        let
          r = find purpose os;
        in
        "${treeRoot}/${r.purpose}/${r.os}";
      golden = os: dataset "golden" os;
      isVolume = r: r.kind == "volume";
      volsizeOf = r: if r.volsize != null then r.volsize else (find "golden" r.os).volsize;
      purposes = attrNames (
        listToAttrs (
          map (r: {
            name = r.purpose;
            value = true;
          }) v.disks
        )
      );
      declared = filter (r: !r.runtime) v.disks;
      backedUp = filter (p: elem p v.backup.purposes) purposes;
      volumeEntry = r: {
        type = "volume";
        properties = {
          volblocksize = "16K";
          volsize = toString (volsizeOf r);
        }
        // (if r.purpose == "golden" then { readonly = "on"; } else { });
      };
      recvNote =
        what:
        "replication target of ${what}: created by zfs receive (the backup plan's first send), not by the convergence service";
    in
    rec {
      inherit (v) host pool label boards update;
      disks = v.disks;
      root = "/${treeRoot}";
      row = find;
      inherit dataset golden;
      zvol = purpose: os: "/dev/zvol/${dataset purpose os}";
      dir = purpose: "/${treeRoot}/${purpose}";
      version =
        purpose: os:
        let
          r = find purpose os;
        in
        if r.base == null then
          throw "nixvm layout: ${purpose}/${os} on ${v.host} has no base version"
        else if match versionRe r.base == null then
          throw "nixvm layout: ${purpose}/${os} base '${r.base}' is not a version (v<N> or YYYY-MM-DD)"
        else
          "${golden os}@${r.base}";
      hostName =
        purpose: os:
        let
          r = find purpose os;
        in
        "${r.purpose}.${r.os}.vm.${v.label}";
      serviceName =
        purpose: os:
        let
          r = find purpose os;
        in
        "${r.purpose}-${r.os}-vm-${v.label}";
      isVersion = s: match versionRe s != null;
      # the VM configuration a row's domains boot with (facts.boards), or null
      board =
        purpose: os:
        let
          r = find purpose os;
        in
        if r.board == null then
          null
        else
          v.boards.${r.board} or (throw "nixvm layout: ${purpose}/${os} names the board '${r.board}', which facts.boards does not have");

      # ZFS dataset declarations (the nixfs catalog shape): the tree root (posix ACLs, case-sensitive names), one filesystem per purpose, every row that
      # is not made at run time. Volumes are sparse 16K; a golden is readonly (only the daily update opens it, through the golden tool).
      catalog = {
        ${treeRoot} = {
          properties = {
            acltype = "posixacl";
            casesensitivity = "sensitive";
          };
        };
      }
      // listToAttrs (
        map (p: {
          name = "${treeRoot}/${p}";
          value = { };
        }) purposes
      )
      // listToAttrs (
        map (r: {
          name = dataset r.purpose r.os;
          value =
            if isVolume r then
              volumeEntry r
            else
              { properties = if r.purpose == "inputs" then { recordsize = "1M"; } else { }; };
        }) declared
      );

      # BACKUP: one replication source per backed-up purpose (recursive), its mirror <backup.root>/<purpose>; the mirrors are made by the first receive,
      # never by hand or by a convergence (a pre-created empty destination breaks a first full receive), so they are declared create = "manual". The
      # hull <backup.root> itself is an ordinary dataset: readonly, not mounted.
      backupSources = listToAttrs (
        map (p: {
          name = "${treeRoot}/${p}";
          value = "${v.backup.root}/${p}";
        }) backedUp
      );
      backupCatalog =
        if backedUp == [ ] then
          { }
        else
          {
            ${v.backup.root} = {
              note = "the hull of the VM mirrors (nixvm layout: backup.root)";
              # the hull's own creation-time properties (backup.properties: the source tree's encoding, which a received filesystem keeps), inherited by the mirrors
              properties = {
                canmount = "off";
                readonly = "on";
              }
              // v.backup.properties;
            };
          }
          // listToAttrs (
            map (p: {
              name = "${v.backup.root}/${p}";
              value = {
                create = "manual";
                note = recvNote "${treeRoot}/${p}";
                properties.canmount = "noauto";
              };
            }) backedUp
          )
          // listToAttrs (
            map (r: {
              name = "${v.backup.root}/${r.purpose}/${r.os}";
              value =
                if isVolume r then
                  (
                    volumeEntry r
                    // {
                      create = "manual";
                      note = recvNote (dataset r.purpose r.os);
                    }
                  )
                  // {
                    properties = removeAttrs (volumeEntry r).properties [ "readonly" ];
                  }
                else
                  {
                    create = "manual";
                    note = recvNote (dataset r.purpose r.os);
                    properties.canmount = "noauto";
                  };
            }) (filter (r: elem r.purpose backedUp) declared)
          );

      # the device-node ownership of every volume row that names an owner (one exact udev line per zvol, partitions untouched)
      udevRules = concatStringsSep "\n" (
        map (
          r:
          ''KERNEL=="zd*", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", SYMLINK=="zvol/${dataset r.purpose r.os}", OWNER="${r.owner.user}", GROUP="${r.owner.group}", MODE="${r.owner.mode}"''
        ) (filter (r: isVolume r && r.owner != null) v.disks)
      );
    };
in
{
  inherit forHost resolve;
  # the one call most consumers want: the resolved view of `host` in `facts`
  layout = facts: host: resolve (forHost facts host);
}
