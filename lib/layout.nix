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
#   purposes       = [ { purpose; required ? false;                  THE OS RULE: the purposes in order; a `required` one must exist for every OS row
#                        kind ? ; runtime ? ; owner ? ; } ]           on each host of that row (or be named in `exceptions`); the other fields are the
#                                                                     defaults of every disk of that purpose
#   os             = [ { os; hosts = [ <name> ... ];                 one row per operating system: its disks by purpose, each a disk row's fields
#                        uuid ? ; smbios ? ; cards ? ; diskSerial ? ;  and, when the OS has one, its VM configuration's fields DIRECTLY in the row (a
#                        tpm ? ; uefi ? ;                             `boards` entry's shape; present when `uuid` is set): every disk of the OS boots with it
#                        disks.<purpose> = { hosts ? ; kind ? ;       (below) without purpose/os; `hosts` defaults to the OS row's. The rule derives
#                          base ? ; volsize ? ; domains ? ;           the disk rows from them: for each purpose in order, for each OS row in order.
#                          runtime ? ; owner ? ; board ? ; }; } ]     With OS rows, `disks` must be empty (no disk outside the rule).
#   exceptions     = [ { os; purpose; reason; domains ? [ ]; } ]     a required purpose an OS does not have, with the reason; `domains`: domains a
#                                                                     row lists that no module defines because of it. A stale one is an error.
#   disks          = [ { purpose; os; hosts = [ <name> ... ];        one row per disk, on every host it lists (the form without OS rows)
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
#   update         = { keep ? null; }                              the daily update of the goldens (nixvm-golden: freeze, then update): how many
#                                                                     dated versions the retention keeps (null: nothing is pruned)
#   backup         = { hosts = [ ]; purposes = [ ]; root = null;    which hosts' purposes are replicated, and the mirror root: <root>/<purpose>/<os>;
#                      properties = { }; }                          the hull's creation-time properties (the source's encoding: a received filesystem keeps it)
#
# VERSIONS: a golden's versions are its snapshots `@v<N>` (hand-cut) and `@YYYY-MM-DD` (the daily FREEZE before that day's update, which then runs on
# the golden itself and is verified in place; a failure rolls back to the freeze); `version` resolves a row's `base`. Clones run one update behind. The tool (packages/nixvm-golden) is the other
# half of that rule.
{ }:
let
  inherit (builtins)
    filter
    sort
    lessThan
    any
    concatMap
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

  # a typed row's unset fields are null: drop them so the defaults below them apply
  setOnly = a: removeAttrs a (filter (n: a.${n} == null) (attrNames a));

  # the VM configuration an OS row carries directly (present when its `uuid` is set), in the shape of a `boards` entry
  identityOf =
    o:
    {
      inherit (o) uuid;
      smbios = if (o.smbios or null) == null then { } else o.smbios;
      cards = if (o.cards or null) == null then [ ] else o.cards;
      diskSerial = o.diskSerial or null;
      tpm = if (o.tpm or null) == null then { model = "tpm-tis"; version = "2.0"; } else o.tpm;
      uefi = o.uefi;
    };
  hasIdentity = o: (o.uuid or null) != null;
  osBoards = facts: listToAttrs (map (o: { name = o.os; value = identityOf o; }) (filter hasIdentity (facts.os or [ ])));

  # THE OS RULE: the disk rows of the OS rows, for each purpose in order, for each OS row in order
  osDisks =
    facts:
    concatMap (
      p:
      concatMap (
        o:
        if (o.disks or { }) ? ${p.purpose} then
          [
            (
              {
                inherit (p) purpose;
                inherit (o) os hosts;
              }
              // (if hasIdentity o then { board = o.os; } else { })
              // setOnly (removeAttrs p [ "purpose" "required" ])
              // setOnly o.disks.${p.purpose}
            )
          ]
        else
          [ ]
      ) (facts.os or [ ])
    ) (facts.purposes or [ ]);

  # the rule's checks for one host, both directions: every OS row has every required purpose (or a named exception), and nothing exists that the rule
  # did not produce (no disk row beside OS rows, no purpose outside `purposes`, no exception without a missing disk)
  osErrors =
    facts: host:
    let
      oses = facts.os or [ ];
      purposes = facts.purposes or [ ];
      exceptions = facts.exceptions or [ ];
      onames = map (o: o.os) oses;
      pnames = map (p: p.purpose) purposes;
      derived = osDisks facts;
      hasOn = os: purpose: any (r: r.os == os && r.purpose == purpose && elem host r.hosts) derived;
      hasAny = os: purpose: any (r: r.os == os && r.purpose == purpose) derived;
      excepted = os: purpose: any (e: e.os == os && e.purpose == purpose) exceptions;
      dupes = filter (n: length (filter (m: m == n) onames) > 1) onames;
    in
    (if oses != [ ] && (facts.disks or [ ]) != [ ] then [ "disk rows beside the OS rows: every disk must come from an OS row" ] else [ ])
    ++ map (n: "more than one OS row '${n}'") dupes
    ++ concatMap (
      o:
      map (n: "OS row ${o.os}: purpose '${n}' is not in `purposes`") (filter (n: !elem n pnames) (attrNames (o.disks or { })))
    ) oses
    ++ concatMap (
      o:
      if elem host o.hosts then
        map (p: "OS row ${o.os} has no ${p.purpose} disk on ${host} and no exception names it") (
          filter (p: (p.required or false) && !hasOn o.os p.purpose && !excepted o.os p.purpose) purposes
        )
      else
        [ ]
    ) oses
    ++ map (e: "exception ${e.os}/${e.purpose} names no OS row or no purpose") (
      filter (e: !elem e.os onames || !elem e.purpose pnames) exceptions
    )
    ++ map (e: "exception ${e.os}/${e.purpose} is stale: the disk exists") (filter (e: hasAny e.os e.purpose) exceptions);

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
      boards = (facts.boards or { }) // osBoards facts;
      update = {
        keep = null;
      }
      // (facts.update or { });
      disks = map (r: removeAttrs (rowDefaults // r) [ "hosts" ]) (
        filter (r: elem host (r.hosts or [ ])) ((facts.disks or [ ]) ++ osDisks facts)
      );
      errors = osErrors facts host;
      exceptions = facts.exceptions or [ ];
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
      inherit (v) host pool label boards update errors exceptions;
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

      # the device-node ownership of every volume row that names an owner (one exact udev line per zvol, partitions untouched), sorted: the text depends
      # on the rows, never on their order
      udevRules = concatStringsSep "\n" (
        sort lessThan (
          map (
            r:
            ''KERNEL=="zd*", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", SYMLINK=="zvol/${dataset r.purpose r.os}", OWNER="${r.owner.user}", GROUP="${r.owner.group}", MODE="${r.owner.mode}"''
          ) (filter (r: isVolume r && r.owner != null) v.disks)
        )
      );
    };
in
{
  inherit forHost resolve osDisks;
  # the one call most consumers want: the resolved view of `host` in `facts`
  layout = facts: host: resolve (forHost facts host);
}
