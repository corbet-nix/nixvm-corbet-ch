# SPDX-License-Identifier: MIT OR Apache-2.0
# The cwld deployment module (modules/cwld): real NixOS evaluations, reading the RESULTING values.
{
  lib,
  pkgs,
  check,
  evalNixos,
  buildFails,
  cwldModule,
  ...
}:
let
  hostOn = {
    nixvm.host = {
      enable = true;
      bridge = "examplebr0";
    };
  };
  # pkgs.hello stands in for the crate so these stay EVAL checks (nothing is fetched or built).
  stubPkg = {
    nixvm.cwld.package = pkgs.hello;
  };
  on = evalNixos [
    cwldModule
    hostOn
    stubPkg
    { nixvm.cwld.enable = true; }
  ];
  off = evalNixos [
    cwldModule
    hostOn
    stubPkg
  ];
  withChange = change: evalNixos [ cwldModule hostOn stubPkg { nixvm.cwld.enable = true; } change ];
  failsWith = change: buildFails [ cwldModule hostOn stubPkg { nixvm.cwld.enable = true; } change ];
  classes = builtins.fromJSON on.environment.etc."cwld/classes.json".text;
in
[
  (check "cwld/off-by-default-writes-no-class-file" (!(off.environment.etc ? "cwld/classes.json"))
    "etc keys: ${toString (lib.filter (lib.hasPrefix "cwld") (lib.attrNames off.environment.etc))}")
  (check "cwld/off-by-default-adds-no-ordering-on-libvirtd"
    (!(lib.elem "cdct.service" off.systemd.services.libvirtd.after))
    "libvirtd.after: ${toString off.systemd.services.libvirtd.after}")
  (check "cwld/enabled-without-host-stance-is-refused" (buildFails [
    cwldModule
    stubPkg
    { nixvm.cwld.enable = true; }
  ]) "expected an assertion: cwld needs nixvm.host.enable")
  (check "cwld/class-file-has-exactly-the-four-classes"
    (lib.sort (a: b: a < b) (lib.attrNames classes) == [ "ci" "desktop" "dev" "office" ])
    "classes: ${toString (lib.attrNames classes)}")
  (check "cwld/desktop-is-fixed-24gib-with-the-gpu"
    (classes.desktop.memory == { kind = "fixed"; mib = 24576; } && classes.desktop.gpu == "gpu")
    "desktop: ${builtins.toJSON classes.desktop}")
  (check "cwld/dev-balloons-with-the-four-size-classes"
    (classes.dev.memory.kind == "balloon" && classes.dev.memory.size_classes_mib == [ 8192 12288 16384 24576 ])
    "dev: ${builtins.toJSON classes.dev.memory}")
  (check "cwld/ci-is-ephemeral-reset-after-each-job-with-exec"
    (classes.ci.persistence == "ephemeral" && classes.ci.reset == "after_each_job" && classes.ci.exec)
    "ci: ${builtins.toJSON classes.ci}")
  (check "cwld/office-hibernates-only-when-idle-and-never-with-the-gpu"
    (classes.office.hibernation == "when_idle" && classes.office.gpu == "none")
    "office: ${builtins.toJSON classes.office}")
  (check "cwld/every-class-hands-over-by-clean-stop"
    (lib.all (c: c.handover_stop == "clean") (lib.attrValues classes))
    "handover_stop values")
  (check "cwld/class-fields-are-exactly-the-crates-fields"
    (lib.all (
      c:
      lib.sort (a: b: a < b) (lib.attrNames c) == [
        "exec" "free_page_reporting" "gpu" "handover_stop" "hibernation" "memory" "persistence"
        "readiness_timeout_secs" "reset" "stop_timeout_secs"
      ]
    ) (lib.attrValues classes))
    "the crate rejects unknown fields")
  (check "cwld/channel-xml-connects-to-the-conductors-socket"
    (on.nixvm.cwld.channel.xml "windows-desktop" == ''
      <channel type='unix'>
        <source mode='connect' path='/run/cdct/channels/windows-desktop.sock'/>
        <target type='virtio' name='org.corbet.cdct.0'/>
      </channel>
    '') "xml: ${on.nixvm.cwld.channel.xml "windows-desktop"}")
  (check "cwld/libvirtd-starts-after-the-conductor"
    (lib.elem "cdct.service" on.systemd.services.libvirtd.after && lib.elem "cdct.service" on.systemd.services.libvirtd.wants)
    "after: ${toString on.systemd.services.libvirtd.after}")
  (check "cwld/gpu-class-with-balloon-memory-is-refused"
    (failsWith { nixvm.cwld.classes.dev.gpu = "gpu"; }) "dev with the GPU and a balloon must fail the build")
  (check "cwld/balloon-floor-above-ceiling-is-refused"
    (failsWith { nixvm.cwld.classes.ci.memory.minMiB = 32768; }) "ci min above max must fail the build")
  (check "cwld/ephemeral-without-reset-is-refused"
    (failsWith { nixvm.cwld.classes.ci.reset = "never"; }) "ephemeral + never must fail the build")
  (check "cwld/exec-outside-the-ci-class-is-refused"
    (failsWith { nixvm.cwld.classes.dev.exec = true; }) "exec on dev must fail the build")
  (check "cwld/a-sane-override-is-accepted"
    ((withChange { nixvm.cwld.classes.ci.memory.maxMiB = 8192; }).environment.etc."cwld/classes.json".text != "")
    "ci max 8192 evaluates")
]
