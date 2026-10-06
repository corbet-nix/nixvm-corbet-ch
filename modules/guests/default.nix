# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/guests/default.nix
#
# Guest VM DEFINITIONS, as data: `nixvm.guests.<name>` describes a persistent guest's
# cpu/memory/disks/network/firmware/autostart. This module owns rendering that data into
# a libvirt domain XML document and keeping it DECLARED (`virsh define`, `virsh
# autostart`) -- it never starts, stops, or otherwise touches a guest's running power
# state, the same "declare, don't force" discipline nixk3s's k3s-host applies to node
# labels and nixboot applies to Secure Boot enrollment.
#
# SCOPE -- what this module owns, so no knob has two managers:
#   OWNED : the per-guest resource/disk/network/firmware/tpm/graphics/autostart data
#           model; rendering it to a libvirt domain XML document (lib/domain-xml.nix);
#           keeping that definition applied via `virsh define` on every activation, and
#           keeping libvirt's own autostart flag in sync via `virsh autostart`.
#   NOT   : starting, stopping, rebooting, or migrating a guest. `virsh define` changes
#           what a guest WILL boot into next time it starts; it never touches a guest
#           that is already running. Powering a guest on or off is always an operator
#           action (`virsh start`/`virsh shutdown`/virt-manager) -- the same reasoning
#           this family applies everywhere else to anything that could interrupt a
#           running workload without warning.
#   NOT   : installer media. A first OS install commonly needs a cdrom device holding
#           an ISO; this first cut has no option surface for that. Attach one
#           out-of-band (`virsh attach-disk ... --type cdrom`, or virt-manager) for the
#           initial install, then detach it once the guest has its own boot disk.
#   NOT   : GPU passthrough -- see modules/vm-host's own SCOPE block; the same boundary
#           applies here, since it is guest device data that would otherwise live in
#           this file.
#   NOT   : the guest operating system's own configuration. Whatever runs inside the
#           guest (a Windows install, its own RDP setup, an office suite -- see
#           nixoffice) is invisible to this module. It hands libvirt a virtual
#           machine; what boots inside it is the guest's own concern entirely.
#
# ALWAYS COMPOSED WITH modules/vm-host. This module reads `config.nixvm.host.bridge`
# directly (as the fallback for a guest that doesn't set its own `network.bridge`) and
# asserts `config.nixvm.host.enable` -- a host that imports this module without also
# importing vm-host fails evaluation the moment `nixvm.guests` is non-empty, the same
# "required composition, never a silent dependency" contract nixboot's own CONTRACT.md
# states for the lanzaboote module (its behavior B12).
{ probeFact }:
{ lib, config, ... }:

let
  cfg = config.nixvm.guests;
  domainXml = import ../../lib/domain-xml.nix { inherit lib; };

  guestType = import ../../lib/guest-type.nix { inherit lib; };

  effectiveBridge =
    guest:
    if guest.network.bridge != null then
      guest.network.bridge
    else if config.nixvm.host.bridge != null then
      config.nixvm.host.bridge
    else
      "unset-bridge";

  effectiveDisks =
    guest:
    lib.mapAttrs (
      _: disk: disk // { source = if disk.source != null then disk.source else "/unset-disk-source"; }
    ) guest.disks;

  # ── The resource envelope is NOT declared here. It is read from nixhost. ──────────────────
  #
  # Declaring `memoryMiB`/`cpu.cores` here would be a fact with two owners: `nixhost` already
  # declares `environments.<name>.resources.ram.limitMiB` and `.cpu.quotaCores`, and it owns the
  # only arithmetic nothing else can do -- summing every environment's claim at each level of the
  # tree and refusing to evaluate when a node's children claim more than that node has.
  #
  # A second ceiling here does not merely duplicate; it DISARMS that check. nixhost would go on
  # summing numbers nobody rendered while this module rendered different ones, which is worse
  # than having no assertion at all, because it reads as coverage. nixhost's own substrate
  # contract states the rule: a substrate must not declare a second resource envelope.
  #
  # Matched BY NAME: `nixvm.guests.<name>` reads `nixhost.environments.<name>.resources`. Read
  # through `lib.probeFact` (consumed from nixhost -- see flake.nix's own input comment, and this
  # module's outer `{ probeFact }:` argument) rather than a bare `config.nixhost.environments or
  # { }`. This CONFIG read is still not
  # a flake input -- probing `nixhost.environments` never requires this repo's flake to import
  # nixhost's own module -- so this module's own assertions still get constructed -- cleanly,
  # never a raw Nix crash -- on a host that has never imported nixhost at all. The bare form this
  # replaced could not tell "nixhost not imported here" (silent, correct) from "nixhost IS
  # imported but `environments` itself moved or was renamed" (a defect, previously just as
  # silent) -- both landed on the identical `{ }` fallback. A rename now additionally warns
  # (`config.warnings` below), even on a host with no guest declared at all -- see
  # `checks/default.nix`'s `fact-wiring/*` group for the proof.
  #
  # ⚠ MEMORY IS NOT THE SAME SHAPE AS nixlxc's IDENTICAL-LOOKING CEILING. nixlxc's cgroup2
  # memory ceiling can be silently absent -- "no cgroup limit at all" is a real, valid liblxc
  # state, so nixlxc renders nothing and evaluation proceeds. A libvirt domain has no
  # equivalent, and this was checked empirically against the real libvirt XML parser rather than
  # assumed: `virsh define` (against the `test:///default` driver, no running libvirtd needed) on
  # a domain document with no `<vcpu>` element succeeds fine -- libvirt applies its own upstream
  # default (a single vCPU) -- but the identical domain with no `<memory>` element is REFUSED
  # outright: "error: XML error: Memory size must be specified via <memory> or in the <numa>
  # configuration". So the two ceilings this module reads from nixhost diverge on what "absent"
  # renders as:
  #   - `resources.ram.limitMiB` absent (nixhost not imported, this guest not declared in it, or
  #     declared without a limit) is a BUILD ERROR naming the missing option --
  #     `memoryRequiredAssertions` below -- never a guessed number, and never a domain XML
  #     document libvirt would refuse to define at apply time.
  #   - `resources.cpu.quotaCores` absent means the `<vcpu>` element is omitted entirely, which
  #     genuinely IS "no ceiling" here: libvirt's own upstream default applies, not a number this
  #     module invented.
  #   `quotaCores` may be fractional (nixhost's own type allows it -- a cgroup quota of 1.5 cores
  #   is a real shape for other substrates); a libvirt `<vcpu>` count cannot be fractional, so a
  #   fractional ceiling is rounded UP to the smallest whole vCPU count that can deliver at least
  #   that much capacity. This module does not also throttle the guest to the exact fractional
  #   figure via a `<cputune>` quota/period pair -- flagged here as a known gap, not silently
  #   decided.
  nixhostEnvironmentsProbe = probeFact {
    inherit config;
    namespace = "nixhost";
    path = [ "environments" ];
    fallback = { };
  };
  hostEnvs = nixhostEnvironmentsProbe.value;
  envelopeFor = name: (hostEnvs.${name} or { }).resources or null;

  memoryEnvelopeMissing =
    name:
    let
      e = envelopeFor name;
    in
    e == null || e.ram.limitMiB == null;

  effectiveMemoryMiB =
    name:
    let
      e = envelopeFor name;
    in
    # Eval-safety placeholder only -- see the comment above `effectiveBridge`. Never seen by a
    # real user: `memoryRequiredAssertions` below is what actually stops the build whenever
    # `memoryEnvelopeMissing name` is true.
    if !(memoryEnvelopeMissing name) then e.ram.limitMiB else 1;

  effectiveCpuQuotaCores =
    name:
    let
      e = envelopeFor name;
    in
    if e == null then null else e.cpu.quotaCores;

  effectiveVcpuCount =
    name:
    let
      q = effectiveCpuQuotaCores name;
    in
    if q == null then null else builtins.ceil (q * 1.0);

  mkGuestXml =
    name: guest:
    domainXml.mkDomainXML {
      inherit name;
      guest = guest // {
        memoryMiB = effectiveMemoryMiB name;
        disks = effectiveDisks guest;
        cpu = guest.cpu // {
          cores = effectiveVcpuCount name;
        };
      };
      bridge = effectiveBridge guest;
    };

  guestAssertions = lib.concatMap (
    name:
    let
      guest = cfg.${name};
    in
    lib.optional (guest.disks == { }) {
      assertion = false;
      message = "nixvm.guests.${name} declares no disks -- add at least one entry to nixvm.guests.${name}.disks.";
    }
    ++ lib.concatMap (
      devName:
      lib.optional (guest.disks.${devName}.source == null) {
        assertion = false;
        message = "nixvm.guests.${name}.disks.${devName}.source must be set -- there is no default (see the option doc).";
      }
    ) (lib.attrNames guest.disks)
  ) (lib.attrNames cfg);

  # ── The bridge requirement belongs HERE, not on the host ────────────────────────────────────
  #
  # It used to be an assertion on `nixvm.host.enable` itself: enabling the hypervisor stance
  # without naming a bridge failed the build. That was wrong in a way that only showed up once
  # this repo grew a second plane. A host with NO bridge is a complete, correct hypervisor -- it
  # is every laptop on wireless, where bridging onto the physical link is not a thing the
  # hardware does, and where an ad-hoc guest attaches to libvirt's own default NAT network
  # instead. Requiring a bridge from `enable` meant such a host could only be declared by naming
  # an interface that does not exist, which is precisely the silent-strand failure the
  # `nixvm.host.bridge` option doc warns about.
  #
  # What genuinely cannot be null is the bridge a DECLARED guest attaches to, because that value
  # is rendered verbatim into a domain document. So the requirement moves to the point of use,
  # and it now names the guest rather than the host -- which is also the more useful message, on
  # a host with several guests where only one of them declines to say.
  bridgeAssertions = lib.concatMap (
    name:
    let
      guest = cfg.${name};
    in
    lib.optional (guest.network.bridge == null && config.nixvm.host.bridge == null) {
      assertion = false;
      message = ''
        nixvm.guests.${name} has no bridge to attach to: neither
        nixvm.guests.${name}.network.bridge nor nixvm.host.bridge is set. A libvirt domain's
        <source bridge='...'/> is rendered verbatim, so there is no value this module could
        substitute that would not silently strand the guest without network the moment `virsh
        define` runs. Set nixvm.host.bridge to the bridge this host's own network config
        already brings up (nixvm never creates one), or give this one guest its own
        network.bridge.
      '';
    }
  ) (lib.attrNames cfg);

  # ── memory: ALWAYS required to resolve, present or not -- see the header block above for why
  # this is the one ceiling with no safe "render nothing" fallback.
  memoryRequiredAssertions = lib.concatMap (
    name:
    lib.optional (memoryEnvelopeMissing name) {
      assertion = false;
      message = ''
        nixvm.guests.${name} has no RAM ceiling: nixhost.environments.${name}.resources.ram.limitMiB
        is not set (or nixhost is not imported into this configuration at all). A libvirt
        domain has no equivalent of "run unbounded" the way an LXC container or a podman
        container can -- proven empirically against the real libvirt XML parser (`virsh
        define` against the `test:///default` driver): a domain document with no `<memory>`
        element is refused outright ("Memory size must be specified via <memory> or in the
        <numa> configuration"), never merely under-specified. So unlike nixlxc's
        identical-looking cgroup ceiling (silently absent means unbounded), this one has no
        safe "render nothing" fallback -- set
        nixhost.environments.${name}.resources.ram.limitMiB, either by importing nixhost
        alongside this module or by declaring the environment if nixhost is already imported.
      '';
    }
  ) (lib.attrNames cfg);

  # ── Cross-check against nixhost: the two declarations must agree on WHAT this is ───────────
  #
  # `nixvm.guests.foo` and `nixhost.environments.foo` describe the same object from two sides --
  # the substrate that builds it and the host that budgets for it. If nixhost has been told that
  # `foo` is, say, an lxc container while this module is building it as a libvirt VM, one of
  # those is wrong, and the consequence is not cosmetic: nixhost's envelope arithmetic would be
  # budgeting for the wrong KIND of thing, and this module would silently read a ceiling meant
  # for something else.
  #
  # Only checked when nixhost actually declares that name -- a guest with no corresponding
  # environment is the ordinary un-adopted case (caught instead by `memoryRequiredAssertions`
  # above), not this check's concern.
  #
  # `or null` alone is not enough here, unlike every other defensive read in this file: the real
  # nixhost's own `kind` option carries NO default (see its own description -- deliberately, an
  # environment nixhost "cannot classify" is one whose resource claims cannot be reasoned about
  # at all). So a real deployment that declares `nixhost.environments.<name>` for its RAM/CPU
  # envelope but genuinely forgets `kind` does not make `.kind` resolve to `null` the way a truly
  # ABSENT environment does -- it makes reading `.kind` raise NixOS's own "option ... was
  # accessed but has no value defined" error, which `or` does NOT catch (that idiom only catches
  # a missing ATTRIBUTE, not an arbitrary `throw` raised while computing one that exists but was
  # never given a value). `builtins.tryEval` is what actually catches it, so an environment
  # declared without `kind` is treated the same as one not declared at all for THIS check --
  # never a raw crash -- while `memoryRequiredAssertions` above still fires on its own terms if
  # that same half-declared environment also left `ram.limitMiB` unset.
  declaredKind =
    name:
    let
      r = builtins.tryEval ((hostEnvs.${name} or { }).kind or null);
    in
    if r.success then r.value else null;

  kindAssertions = lib.concatMap (
    name:
    let
      declared = declaredKind name;
    in
    lib.optional (declared != null && declared != "vm") {
      assertion = false;
      message = "nixvm.guests.${name} builds a libvirt VM, but nixhost.environments.${name}.kind = \"${declared}\". The same name is declared as two different kinds of thing: nixhost is budgeting an envelope for a ${declared} while this module defines a VM domain against it. Rename one, or correct the kind.";
    }
  ) (lib.attrNames cfg);
in
{
  options.nixvm.guests = lib.mkOption {
    type = lib.types.attrsOf guestType;
    default = { };
    description = ''
      Persistent guest VM definitions, one attrset key per guest name. Each
      guest renders to a libvirt domain XML document kept applied via
      `virsh define` -- see this file's own header for exactly what "kept
      applied" does and does not mean.
    '';
  };

  config = lib.mkIf (cfg != { }) {
    assertions = [
      {
        assertion = config.nixvm.host.enable;
        message = ''
          nixvm.guests defines at least one guest, but nixvm.host.enable is
          false. A guest needs a host to run on -- import modules/vm-host
          alongside modules/guests and set nixvm.host.enable = true.
        '';
      }
    ]
    ++ guestAssertions
    ++ bridgeAssertions
    ++ memoryRequiredAssertions
    ++ kindAssertions;

    # THE SHARED READ CONTRACT'S OWN OUTPUT: state (c) on `nixhost.environments` -- composed but
    # renamed -- warns here even when no guest currently matches any declared environment, the
    # case `memoryRequiredAssertions`/`kindAssertions` above can never catch because nothing
    # forces either to look. See `nixhostEnvironmentsProbe`'s own comment above and
    # `checks/default.nix`'s `fact-wiring/*` group for the proof.
    warnings = nixhostEnvironmentsProbe.warnings;

    environment.etc = lib.mapAttrs' (name: guest: {
      name = "nixvm/guests/${name}.xml";
      value.text = mkGuestXml name guest;
    }) cfg;

    systemd.services = lib.mapAttrs' (name: guest: {
      name = "nixvm-guest-${name}-apply";
      value = {
        description = "Declare and keep applied the nixvm guest '${name}'";
        after = [ "libvirtd.service" ];
        requires = [ "libvirtd.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig.Type = "oneshot";
        # `virsh define` only ever changes what this guest boots into NEXT
        # time it starts -- it never touches a guest that is currently
        # running (see this file's own SCOPE block). Setting autostart is
        # equally non-disruptive: it only affects behavior at the HOST's
        # next boot.
        script = ''
          ${lib.getExe' config.virtualisation.libvirtd.package "virsh"} define /etc/nixvm/guests/${name}.xml
          ${lib.getExe' config.virtualisation.libvirtd.package "virsh"} autostart ${
            if guest.autostart then "" else "--disable"
          } '${name}'
        '';
      };
    }) cfg;
  };
}
