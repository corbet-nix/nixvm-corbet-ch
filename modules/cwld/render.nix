# SPDX-License-Identifier: MIT OR Apache-2.0
# render.nix — pure functions from the cwld options to the data the runtime reads, and the
# eval-time coherence rules. Kept apart from the NixOS wiring so checks read the values directly.
{ lib }:
rec {
  # The class document cwld loads (`ClassFile`: exactly dev, desktop, ci, office; unknown fields
  # are rejected by the crate, so only its field names appear here).
  memoryRule =
    m:
    if m.kind == "fixed" then
      {
        kind = "fixed";
        mib = m.fixedMiB;
      }
    else
      {
        kind = "balloon";
        min_mib = m.minMiB;
        max_mib = m.maxMiB;
        size_classes_mib = m.sizeClassesMiB;
      };

  classRules = c: {
    memory = memoryRule c.memory;
    inherit (c) persistence reset gpu hibernation exec;
    handover_stop = "clean";
    free_page_reporting = c.freePageReporting;
    readiness_timeout_secs = c.readinessTimeoutSecs;
    stop_timeout_secs = c.stopTimeoutSecs;
  };

  classFile = classes: lib.mapAttrs (_: classRules) classes;

  # One virtio-serial channel, exactly as libvirt domain XML wants it. The hypervisor CONNECTS to
  # the socket the conductor daemon listens on; the channel identifies the instance.
  channelXml =
    {
      dir,
      target,
    }:
    name: ''
      <channel type='unix'>
        <source mode='connect' path='${dir}/${name}.sock'/>
        <target type='virtio' name='${target}'/>
      </channel>
    '';

  problems =
    cfg:
    lib.concatLists (
      lib.mapAttrsToList (
        name: c:
        let
          m = c.memory;
          at = "nixvm.cwld.classes.${name}";
        in
        lib.optional (
          m.kind == "balloon" && m.minMiB > m.maxMiB
        ) "${at}.memory: minMiB is above maxMiB"
        ++ lib.optional (
          m.kind == "balloon" && lib.any (s: s > m.maxMiB) m.sizeClassesMiB
        ) "${at}.memory: a size class is above maxMiB"
        ++ lib.optional (
          m.kind == "fixed" && m.sizeClassesMiB != [ ]
        ) "${at}.memory: size classes make no sense for a fixed claim"
        ++ lib.optional (
          c.gpu == "gpu" && m.kind != "fixed"
        ) "${at}: a class with the GPU needs a fixed memory claim (VFIO pins it; no balloon)"
        ++ lib.optional (
          (c.persistence == "ephemeral") != (c.reset == "after_each_job")
        ) "${at}: an ephemeral class resets after each job, a persistent one never"
        ++ lib.optional (c.exec && name != "ci") "${at}: only the ci class exposes guest command execution"
        ++ lib.optional (
          c.hibernation == "when_idle" && c.gpu == "gpu"
        ) "${at}: a class with the GPU must never hibernate (a GPU handover stops it cleanly)"
      ) cfg.classes
    );
}
