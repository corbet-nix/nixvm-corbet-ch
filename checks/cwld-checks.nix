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
  following = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      kubeconfig = "/etc/example/kubeconfig.yaml";
      desktop = {
        unit = "desktop-session.service";
        containerInitProcs = "/sys/fs/cgroup/lxc.payload.desk/init.scope/cgroup.procs";
      };
      instances.guest-a = {
        spec = {
          kind = "vm";
          guest_os = "macos";
          class = "desktop";
        };
        cleanStop = [ "ssh" "guest-a" "halt" ];
      };
    };
  };
  hostJson = builtins.fromJSON following.environment.etc."cwld/host.json".text;
  followUnit = following.systemd.services.cwld-follow;
  eventsFile = "/var/lib/cwld/events.jsonl";
  recording = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      desktop.unit = "desktop-session.service";
      events = {
        file = eventsFile;
        rotate = {
          size = "10M";
          keep = 5;
        };
      };
    };
  };
  recordingJson = builtins.fromJSON recording.environment.etc."cwld/host.json".text;
  rotateUnit = recording.systemd.services.cwld-events-rotate;
  rendered = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      desktop.unit = "desktop-session.service";
      render = { opencore_iso = "/example/oc.iso"; mmio64_mib = 1024; };
    };
  };
  renderedJson = builtins.fromJSON rendered.environment.etc."cwld/host.json".text;
  reconciling = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      desktop.unit = "desktop-session.service";
      reconcile.enable = true;
    };
  };
  reconcileUnit = reconciling.systemd.services.cwld-reconcile;
  laddered = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      desktop.unit = "desktop-session.service";
      instances.guest-a = {
        spec = {
          kind = "vm";
          guest_os = "macos";
          class = "desktop";
        };
        barLimits = [ { bar = 0; mib = 1024; } ];
        hardStop = true;
      };
      ladder = {
        enable = true;
        node = "example-node";
        broker = { service = "llm/example-broker"; port = 8080; };
        guard = { resources = [ "example.com/slot" ]; namespace = "kube-system"; labels = "app=example-plugin"; };
      };
    };
  };
  ladderJson = builtins.fromJSON laddered.environment.etc."cwld/host.json".text;
  unsampled = withChange {
    nixvm.cwld.follow = {
      enable = true;
      hostDriver = "amdgpu";
      desktop.unit = "desktop-session.service";
      ladder = {
        enable = true;
        node = "example-node";
        sampler.enable = false;
      };
    };
  };
  unsampledJson = builtins.fromJSON unsampled.environment.etc."cwld/host.json".text;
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
  (check "cwld/an-events-file-without-rotation-is-refused"
    (failsWith {
      nixvm.cwld.follow = {
        enable = true;
        hostDriver = "amdgpu";
        desktop.unit = "desktop-session.service";
        events.file = eventsFile;
      };
    }) "a file that only grows must fail the build")
  (check "cwld/the-events-file-is-rotated-under-its-lock-when-written"
    (recordingJson.events_file == eventsFile
      && recording.systemd.paths.cwld-events-rotate.pathConfig.PathChanged == eventsFile
      && lib.hasInfix "/bin/flock ${eventsFile}.lock " rotateUnit.serviceConfig.ExecStart
      && lib.hasInfix "/bin/logrotate --state ${eventsFile}.rotated " rotateUnit.serviceConfig.ExecStart
      && !(recording.systemd.timers ? cwld-events-rotate))
    "unit: ${builtins.toJSON rotateUnit.serviceConfig}")
  (check "cwld/without-an-events-file-nothing-is-rotated"
    (!(following.systemd.paths ? cwld-events-rotate)
      && !(following.systemd.services ? cwld-events-rotate)
      && !(hostJson ? events_file))
    "host.json: ${following.environment.etc."cwld/host.json".text}")
  (check "cwld/follow-is-off-unless-enabled"
    (!(on.systemd.services ? cwld-follow) && !(on.environment.etc ? "cwld/host.json"))
    "cwld.enable alone must not start the executor")
  (check "cwld/follow-renders-the-host-file"
    (hostJson.host_driver == "amdgpu"
      && hostJson.conductor == "/run/cdct/control.sock"
      && hostJson.inventory == "/etc/nixgpu/gpu-inventory.json"
      && hostJson.classes == "/etc/cwld/classes.json"
      && hostJson.desktop.unit == "desktop-session.service"
      && hostJson.desktop.container_init_procs == "/sys/fs/cgroup/lxc.payload.desk/init.scope/cgroup.procs"
      && !(hostJson.desktop ? sunshine_unit))
    "host.json: ${following.environment.etc."cwld/host.json".text}")
  (check "cwld/follow-instance-carries-its-id-and-clean-stop"
    (let i = lib.head hostJson.instances; in i.spec.id == "guest-a" && i.clean_stop == [ "ssh" "guest-a" "halt" ])
    "instances: ${builtins.toJSON hostJson.instances}")
  (check "cwld/follow-unit-never-cuts-a-plan"
    (followUnit.serviceConfig.KillMode == "mixed"
      && lib.hasInfix "follow --config /etc/cwld/host.json" followUnit.serviceConfig.ExecStart
      && followUnit.environment.KUBECONFIG == "/etc/example/kubeconfig.yaml"
      && lib.elem "cdct.socket" followUnit.wants)
    "unit: ${builtins.toJSON followUnit.serviceConfig}")
  (check "cwld/follow-without-a-ladder-or-limits-renders-neither"
    (!(hostJson ? ladder) && !((lib.head hostJson.instances) ? bar_limits) && !((lib.head hostJson.instances) ? hard_stop))
    "host.json: ${following.environment.etc."cwld/host.json".text}")
  (check "cwld/the-ladder-broker-puts-curl-on-the-follow-path"
    (lib.any (p: lib.hasInfix "curl" (toString p)) laddered.systemd.services.cwld-follow.path
      && !(lib.any (p: lib.hasInfix "curl" (toString p)) following.systemd.services.cwld-follow.path))
    "path: ${toString laddered.systemd.services.cwld-follow.path}")
  (check "cwld/follow-renders-bar-limits-and-the-ladder"
    ((lib.head ladderJson.instances).bar_limits == [ { bar = 0; mib = 1024; } ]
      && (lib.head ladderJson.instances).hard_stop
      && ladderJson.ladder == {
        node = "example-node";
        broker = { service = "llm/example-broker"; port = 8080; };
        guard = { resources = [ "example.com/slot" ]; namespace = "kube-system"; labels = "app=example-plugin"; };
        # the card sampler is on by default, with the retired pressure-watcher's cadence and thresholds
        sampler = { interval_secs = 6; gtt_delta_bytes = 67108864; vram_full_fraction = 0.85; };
      })
    "host.json: ${laddered.environment.etc."cwld/host.json".text}")
  (check "cwld/a-ladder-without-the-sampler-renders-none"
    (unsampledJson.ladder == { node = "example-node"; })
    "host.json: ${unsampled.environment.etc."cwld/host.json".text}")
  (check "cwld/a-sane-override-is-accepted"
    ((withChange { nixvm.cwld.classes.ci.memory.maxMiB = 8192; }).environment.etc."cwld/classes.json".text != "")
    "ci max 8192 evaluates")
  (check "cwld/reconcile-is-a-restart-triggered-oneshot-and-has-no-timer"
    (reconcileUnit.serviceConfig.Type == "oneshot"
      && reconcileUnit.serviceConfig.RemainAfterExit
      && lib.hasInfix "reconcile --config /etc/cwld/host.json" reconcileUnit.serviceConfig.ExecStart
      && lib.hasPrefix "-" reconcileUnit.serviceConfig.ExecStart
      && reconcileUnit.restartTriggers != [ ]
      && !(reconciling.systemd.timers ? cwld-reconcile)
      && !(following.systemd.services ? cwld-reconcile))
    "unit: ${builtins.toJSON reconcileUnit.serviceConfig}")
  (check "cwld/the-render-section-reaches-the-host-file-and-is-absent-when-empty"
    (renderedJson.render == { opencore_iso = "/example/oc.iso"; mmio64_mib = 1024; } && !(hostJson ? render))
    "host.json: ${rendered.environment.etc."cwld/host.json".text}")
]
