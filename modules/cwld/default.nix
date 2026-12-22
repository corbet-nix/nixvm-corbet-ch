# SPDX-License-Identifier: MIT OR Apache-2.0
# cwld — the DEPLOYMENT of the VM/GPU workload runtime on a libvirt/QEMU host.
#
# SCOPE: this module deploys; the software is the `cwld` crate (and, once published, `clnx`, the
# Linux driver behind the standard interface). What a host gets when it enables this:
#   - the `cwld` binary in the system profile (and `clnx` when its package is set);
#   - the class data file `/etc/cwld/classes.json`, generated from options, validated at eval time
#     against the rules cwld itself enforces at load (so a bad class fails the build, not the host);
#   - the per-instance virtio-serial channel convention the conductor daemon (`cdct serve`, see
#     nixgpu's `nixgpu.conductor`) listens on: one Unix socket per instance under `channelDir`,
#     with `channelXml` producing the libvirt <channel> element a guest's `extraDomainXML` takes;
#   - ordering: libvirtd starts after the conductor, so a channel's socket exists when QEMU
#     connects (events, not retry timers).
#
# The libvirt/QEMU host stance itself is `nixvm.host` (modules/vm-host); this module REQUIRES it
# rather than restating it. IOMMU/VFIO and the GPU's PCI functions are hardware facts and live in
# the hardware layer (nixgpu); nothing here touches the GPU. OFF until a host sets
# `nixvm.cwld.enable`; no host does yet.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption mkEnableOption types;
  cfg = config.nixvm.cwld;
  render = import ./render.nix { inherit lib; };

  memoryType = types.submodule {
    options = {
      kind = mkOption {
        type = types.enum [
          "fixed"
          "balloon"
        ];
        description = "A fixed claim (VFIO-pinned) or a balloon between a floor and a ceiling.";
      };
      fixedMiB = mkOption {
        type = types.ints.positive;
        default = 24 * 1024;
        description = "The fixed claim in MiB (kind = fixed).";
      };
      minMiB = mkOption {
        type = types.ints.positive;
        default = 1024;
        description = "The balloon floor in MiB (kind = balloon).";
      };
      maxMiB = mkOption {
        type = types.ints.positive;
        default = 24 * 1024;
        description = "The balloon ceiling in MiB (kind = balloon).";
      };
      sizeClassesMiB = mkOption {
        type = types.listOf types.ints.positive;
        default = [ ];
        description = "The sizes an instance may take as its ceiling (kind = balloon).";
      };
    };
  };

  classType = types.submodule {
    options = {
      memory = mkOption { type = memoryType; };
      persistence = mkOption {
        type = types.enum [
          "persistent"
          "ephemeral"
        ];
      };
      reset = mkOption {
        type = types.enum [
          "never"
          "after_each_job"
        ];
      };
      gpu = mkOption {
        type = types.enum [
          "none"
          "gpu"
        ];
        default = "none";
      };
      hibernation = mkOption {
        type = types.enum [
          "never"
          "when_idle"
        ];
        default = "never";
      };
      exec = mkOption {
        type = types.bool;
        default = false;
        description = "Whether the guest exposes command execution (the ci class only).";
      };
      freePageReporting = mkOption {
        type = types.bool;
        default = false;
      };
      readinessTimeoutSecs = mkOption {
        type = types.ints.positive;
        default = 300;
      };
      stopTimeoutSecs = mkOption {
        type = types.ints.positive;
        default = 120;
      };
    };
  };

  # The house classes.
  house = {
    dev = {
      memory = {
        kind = "balloon";
        minMiB = 1024;
        maxMiB = 24 * 1024;
        sizeClassesMiB = [
          (8 * 1024)
          (12 * 1024)
          (16 * 1024)
          (24 * 1024)
        ];
      };
      persistence = "persistent";
      reset = "never";
    };
    desktop = {
      memory = {
        kind = "fixed";
        fixedMiB = 24 * 1024;
      };
      persistence = "persistent";
      reset = "never";
      gpu = "gpu";
      stopTimeoutSecs = 180;
    };
    ci = {
      memory = {
        kind = "balloon";
        minMiB = 2048;
        maxMiB = 16 * 1024;
      };
      persistence = "ephemeral";
      reset = "after_each_job";
      exec = true;
      freePageReporting = true;
      readinessTimeoutSecs = 600;
    };
    office = {
      memory = {
        kind = "balloon";
        minMiB = 4096;
        maxMiB = 24 * 1024;
      };
      persistence = "persistent";
      reset = "never";
      hibernation = "when_idle";
      freePageReporting = true;
      stopTimeoutSecs = 180;
    };
  };
in
{
  options.nixvm.cwld = {
    enable = mkEnableOption "the cwld workload runtime, its class data and the conductor channel convention on this libvirt host";

    package = mkOption {
      type = types.package;
      defaultText = lib.literalExpression "the flake's packages.<system>.cwld";
      description = "The cwld package. Set by the flake's module wrapper.";
    };

    clnxPackage = mkOption {
      type = types.nullOr types.package;
      default = null;
      description = "The Linux driver (`clnx`). null until the crate is published and wired.";
    };

    classes = mkOption {
      type = types.submodule {
        options = lib.genAttrs [ "dev" "desktop" "ci" "office" ] (_: mkOption { type = classType; });
      };
      description = ''
        The four classes (dev, desktop, ci, office) as data; every leaf defaults to the house
        rules (set below with mkDefault, so overriding one field keeps the rest). cwld
        rejects invalid data at load, and the same rules fail the build here first.
      '';
    };

    follow = {
      enable = mkEnableOption ''
        `cwld follow`: the executor that runs every plan the conductor grants on this host,
        through the Linux drivers (`clnx`). Needs the conductor (nixgpu's `nixgpu.conductor`) on
        the same host'';

      hostDriver = mkOption {
        type = types.str;
        example = "amdgpu";
        description = "The kernel driver the card returns to after a guest.";
      };

      inventory = mkOption {
        type = types.path;
        default = "/etc/nixgpu/gpu-inventory.json";
        description = "The GPU inventory nixgpu renders (the card's name and its PCI functions).";
      };

      conductorSocket = mkOption {
        type = types.path;
        default = "/run/cdct/control.sock";
        description = "The conductor's local control socket (nixgpu.conductor.socket.path).";
      };

      libvirtUri = mkOption {
        type = types.str;
        default = "qemu:///system";
        description = "The libvirt connection the GPU guests run on.";
      };

      holderWaitSecs = mkOption {
        type = types.ints.positive;
        default = 60;
        description = "How long the hand-over waits for the card's holders to leave before it refuses.";
      };

      jobTimeoutSecs = mkOption {
        type = types.ints.positive;
        default = 120;
        description = "How long a systemd start or stop of the desktop session may take.";
      };

      render = mkOption {
        type = types.attrsOf types.anything;
        default = { };
        example = lib.literalExpression ''{ opencore_iso = "/path/opencore.iso"; mmio64_mib = 65536; }'';
        description = ''
          Deployment data the instance specs do not carry, rendered as the `render` section of the host
          file (cwld's `RenderConfig`: machine, emulator, loader, nvram_template, nvram, opencore_iso,
          apple_smc_osk_file, cpu_model, mmio64_mib, console_socket, emulated_display,
          hard_limit_extra_mib, device_roms: a list of `{ address = "dddd:bb:ss.f"; file = "/absolute/path"; }`,
          the option ROM a passed-through function presents). Empty: the library defaults. Used by `cwld follow`
          and `cwld reconcile`.
        '';
      };

      events = {
        file = mkOption {
          # it is written into a unit's command line and logrotate's config, so no spaces or quotes
          type = types.nullOr (types.strMatching "/[A-Za-z0-9._/-]*[A-Za-z0-9_-]");
          default = null;
          example = "/var/lib/cwld/events.jsonl";
          description = "Where `cwld follow` records the events of each plan (needs a cwld that knows `events_file`: an older one refuses the host file). Null: no event lines.";
        };
        rotate = mkOption {
          type = types.nullOr (
            types.submodule {
              options = {
                size = mkOption {
                  type = types.strMatching "[1-9][0-9]*[kMG]";
                  example = "10M";
                  description = "The events file is rotated once it has grown past this (logrotate's `size`).";
                };
                keep = mkOption {
                  type = types.ints.positive;
                  example = 5;
                  description = "How many rotated files stay.";
                };
              };
            }
          );
          default = null;
          description = ''
            Rotation of the events file, required where `events.file` is set; there are no default numbers.
            Each write starts logrotate, which holds the lock the writers take turns through
            (`<file>.lock`); `<file>.seq` and `<file>.lock` stay.
          '';
        };
      };

      reconcile.enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Opt-in until a host's declared instances render a definition equivalent to its live domains (check with `cwld reconcile --dry-run --print`). Run `cwld reconcile` when the deployed configuration changes (and at boot): a missing
          domain is defined, a shut-off one whose render changed is redefined, a live one is
          reported `pending` and left alone. Event-driven (the unit restarts when the host file
          changes), no timer.
        '';
      };

      argocdNamespace = mkOption {
        type = types.str;
        default = "argocd";
        description = "The Argo CD namespace whose Applications own the GPU workloads.";
      };

      kubeconfig = mkOption {
        type = types.nullOr types.path;
        default = null;
        example = "/etc/rancher/k3s/k3s.yaml";
        description = "KUBECONFIG for the GPU workloads' cluster; null: none (no pod tenants).";
      };

      desktop = {
        unit = mkOption {
          type = types.str;
          example = "desktop-session.service";
          description = "The system unit that owns the desktop session holding the card.";
        };
        containerInitProcs = mkOption {
          type = types.nullOr types.path;
          default = null;
          example = "/sys/fs/cgroup/lxc.payload.desk/init.scope/cgroup.procs";
          description = ''
            When the session runs in a container: its init scope's `cgroup.procs`. The executor
            reaches the container's own system bus through that pid's root, resolved for every
            plan (the pid changes when the container restarts).
          '';
        };
        systemBus = mkOption {
          type = types.path;
          default = "/run/dbus/system_bus_socket";
          description = "The system bus socket inside that root.";
        };
        sunshineUnit = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Sunshine's unit when it is separate from the session; null: it leaves and returns with the session.";
        };
        sunshineInUserManager = mkOption {
          type = types.bool;
          default = false;
          description = "Whether that Sunshine unit is a user unit.";
        };
      };

      instances = mkOption {
        type = types.attrsOf (
          types.submodule {
            options = {
              spec = mkOption {
                type = types.attrsOf types.anything;
                description = ''
                  The instance's `cdrv` InstanceSpec as data (kind, guest_os, memory, cpu, class,
                  devices, disks, ...); `id` is the attribute name.
                '';
              };
              cleanStop = mkOption {
                type = types.nullOr (types.listOf types.str);
                default = null;
                description = ''
                  For a guest that ignores ACPI (macOS): the command, program first, that makes it
                  halt itself. Private deployment data.
                '';
              };
              barLimits = mkOption {
                type = types.listOf (
                  types.submodule {
                    options = {
                      bar = mkOption {
                        type = types.ints.between 0 5;
                        description = "The BAR index of the card's GPU function (0: the VRAM aperture).";
                      };
                      mib = mkOption {
                        type = types.ints.positive;
                        description = "The largest size this guest gets, in MiB (a power of two the BAR supports).";
                      };
                    };
                  }
                );
                default = [ ];
                example = [ { bar = 0; mib = 1024; } ];
                description = ''
                  BARs of the card's GPU function shrunk before the passthrough bind, for a guest that
                  cannot use the full ReBAR window (macOS); the host driver grows them back on the return.
                '';
              };
              hardStop = mkOption {
                type = types.bool;
                default = false;
                description = ''
                  When the clean stop has not ended the guest within its class's stop timeout (a guest
                  hung in its own shutdown, or one that never came up far enough to answer the stop),
                  destroy the domain and go on with the plan, so a passed-through card returns to the
                  host. Off: a stop timeout ends the plan and a human decides.
                '';
              };
            };
          }
        );
        default = { };
        description = "The instances the executor starts and stops on this host.";
      };

      ladder = {
        enable = mkEnableOption ''
          the live GPU ladder's observer: `cwld follow` watches this node's GPU pods and the node
          (Kubernetes watches) and the model broker's event stream, reads the card's VRAM and GTT at
          each event and reports them to the conductor, which sheds the lowest tenant under
          starvation and returns it when the VRAM it freed is free again. The one clock is the card
          sampler (`sampler`), for the desktop's GTT spill
        '';
        node = mkOption {
          type = types.str;
          default = config.networking.hostName;
          defaultText = lib.literalExpression "config.networking.hostName";
          description = "This host's Kubernetes node name.";
        };
        broker = mkOption {
          type = types.nullOr (
            types.submodule {
              options = {
                service = mkOption {
                  type = types.str;
                  example = "llm/example-broker";
                  description = "The broker's Kubernetes Service, `namespace/name`; its cluster IP is read at each use.";
                };
                port = mkOption {
                  type = types.port;
                  example = 8080;
                  description = "The Service port of the broker's HTTP API (llama-swap: `/api/events`, `/running`).";
                };
              };
            }
          );
          default = null;
          description = "The shared model broker whose model status events wake the observer; null: none.";
        };
        guard = mkOption {
          type = types.nullOr (
            types.submodule {
              options = {
                resources = mkOption {
                  type = types.listOf types.str;
                  example = [ "example.com/gpu-slot" ];
                  description = "The extended resources the GPU device plugin must advertise on this node while it runs.";
                };
                namespace = mkOption {
                  type = types.str;
                  example = "kube-system";
                  description = "The device plugin pods' namespace.";
                };
                labels = mkOption {
                  type = types.str;
                  example = "app=example-device-plugin";
                  description = "The device plugin pods' label selector.";
                };
              };
            }
          );
          default = null;
          description = ''
            The registration guard: a guarded resource that reads zero while the plugin runs (a lost
            registration) makes the conductor restart the plugin; null: no guard.
          '';
        };
        sampler = {
          enable = mkOption {
            type = types.bool;
            default = true;
            description = ''
              The card sampler: a desktop's graphics VRAM spills to system RAM (GTT) without any
              Kubernetes or broker event, so the observer reads the card's two counters every
              `intervalSecs` (local sysfs, no API call) and reports only while the full card spills,
              when a spill ends and when VRAM crosses `vramFullFraction`. The retired
              pressure-watcher's cadence and thresholds are the defaults; set both thresholds to the
              conductor's own policy values (`gttDeltaBytes`, `vramFullFraction`).
            '';
          };
          intervalSecs = mkOption {
            type = types.ints.positive;
            default = 6;
            description = "Seconds between two readings of the card's counters.";
          };
          gttDeltaBytes = mkOption {
            type = types.ints.unsigned;
            default = 64 * 1024 * 1024;
            description = "GTT growth between two readings below which a spill is noise, in bytes.";
          };
          vramFullFraction = mkOption {
            type = types.addCheck types.float (x: x > 0 && x <= 1);
            default = 0.85;
            description = "The VRAM-used fraction above which the card counts as full.";
          };
        };
      };

      hostFile = mkOption {
        type = types.path;
        readOnly = true;
        default = "/etc/cwld/host.json";
        description = "Where the rendered host file is installed.";
      };
    };

    classFile = mkOption {
      type = types.path;
      readOnly = true;
      default = "/etc/cwld/classes.json";
      description = "Where the rendered class data is installed.";
    };

    channel = {
      dir = mkOption {
        type = types.path;
        default = "/run/cdct/channels";
        description = ''
          Directory of the per-instance channel sockets. MUST equal `nixgpu.conductor.channelDir`
          on the same host (both default to the same path).
        '';
      };
      target = mkOption {
        type = types.str;
        default = "org.corbet.cdct.0";
        description = "The virtio-serial port name the guest side opens (the guest tools look for this name).";
      };
      xml = mkOption {
        type = types.functionTo types.str;
        readOnly = true;
        description = "name -> the libvirt <channel> element for that instance; put it in the guest's extraDomainXML.";
      };
      group = mkOption {
        type = types.str;
        default = "cdct";
        description = "The conductor's access group; the hypervisor's account joins it when QEMU does not run as root.";
      };
    };
  };

  config = lib.mkMerge [
    {
      nixvm.cwld.classes = lib.mapAttrsRecursive (_: lib.mkDefault) house;
      nixvm.cwld.channel.xml = render.channelXml {
        inherit (cfg.channel) dir target;
      };
    }
    (lib.mkIf cfg.enable {
      assertions =
        [
          {
            assertion = config.nixvm.host.enable;
            message = "nixvm.cwld.enable needs the libvirt host stance: set nixvm.host.enable";
          }
        ]
        ++ map (message: {
          assertion = false;
          inherit message;
        }) (render.problems cfg);

      environment.systemPackages = [ cfg.package ] ++ lib.optional (cfg.clnxPackage != null) cfg.clnxPackage;

      environment.etc."cwld/classes.json".text = builtins.toJSON (render.classFile cfg.classes);

      # QEMU connects to sockets the conductor owns: the socket must exist first, and an
      # unprivileged QEMU needs the group.
      systemd.services.libvirtd = {
        after = [ "cdct.service" ];
        wants = [ "cdct.service" ];
      };
      users.users.qemu-libvirtd.extraGroups = lib.mkIf (
        !(config.virtualisation.libvirtd.qemu.runAsRoot or true)
      ) [ cfg.channel.group ];
    })
    (lib.mkIf (cfg.enable && cfg.follow.enable) (
      let
        f = cfg.follow;
        hostFile = {
          host = config.networking.hostName;
          conductor = toString f.conductorSocket;
          state_dir = "/var/lib/cwld";
          classes = toString cfg.classFile;
          libvirt_uri = f.libvirtUri;
          inventory = toString f.inventory;
          host_driver = f.hostDriver;
          holder_wait_secs = f.holderWaitSecs;
          job_timeout_secs = f.jobTimeoutSecs;
          argocd_namespace = f.argocdNamespace;
          desktop = {
            inherit (f.desktop) unit;
            system_bus = toString f.desktop.systemBus;
            sunshine_in_user_manager = f.desktop.sunshineInUserManager;
          }
          // lib.optionalAttrs (f.desktop.containerInitProcs != null) {
            container_init_procs = toString f.desktop.containerInitProcs;
          }
          // lib.optionalAttrs (f.desktop.sunshineUnit != null) { sunshine_unit = f.desktop.sunshineUnit; };
          instances = lib.mapAttrsToList (
            id: i:
            { spec = i.spec // { inherit id; }; }
            // lib.optionalAttrs (i.cleanStop != null) { clean_stop = i.cleanStop; }
            // lib.optionalAttrs (i.barLimits != [ ]) { bar_limits = map (l: { inherit (l) bar mib; }) i.barLimits; }
            // lib.optionalAttrs i.hardStop { hard_stop = true; }
          ) f.instances;
        }
        // lib.optionalAttrs (f.events.file != null) { events_file = f.events.file; }
        // lib.optionalAttrs (f.render != { }) { inherit (f) render; }
        // lib.optionalAttrs f.ladder.enable {
          ladder = {
            inherit (f.ladder) node;
          }
          // lib.optionalAttrs (f.ladder.broker != null) {
            broker = { inherit (f.ladder.broker) service port; };
          }
          // lib.optionalAttrs (f.ladder.guard != null) {
            guard = { inherit (f.ladder.guard) resources namespace labels; };
          }
          // lib.optionalAttrs f.ladder.sampler.enable {
            sampler = {
              interval_secs = f.ladder.sampler.intervalSecs;
              gtt_delta_bytes = f.ladder.sampler.gttDeltaBytes;
              vram_full_fraction = f.ladder.sampler.vramFullFraction;
            };
          };
        };
        rotated = f.events.file != null && f.events.rotate != null;
      in
      {
        assertions = [
          {
            assertion = f.events.file == null || f.events.rotate != null;
            message = "nixvm.cwld.follow.events.file needs events.rotate: nothing else would keep the file from growing for ever";
          }
        ];

        environment.etc."cwld/host.json".text = builtins.toJSON hostFile;

        # The events file is rotated when it has been written, by logrotate, under the writers' lock so that
        # no line goes into a file that has just been moved away. Event-driven, no timer.
        systemd.paths.cwld-events-rotate = lib.mkIf rotated {
          wantedBy = [ "paths.target" ];
          pathConfig.PathChanged = f.events.file;
        };
        systemd.services.cwld-events-rotate = lib.mkIf rotated {
          description = "VM/GPU runtime: rotate the events file of cwld follow";
          # one start per write: the start limit would fail the unit after a plan's burst of events
          startLimitIntervalSec = 0;
          unitConfig.ConditionPathExists = f.events.file;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.util-linux}/bin/flock ${f.events.file}.lock ${pkgs.logrotate}/bin/logrotate --state ${f.events.file}.rotated ${
              pkgs.writeText "cwld-events-logrotate.conf" ''
                "${f.events.file}" {
                  size ${f.events.rotate.size}
                  rotate ${toString f.events.rotate.keep}
                  missingok
                  nocreate
                }
              ''
            }";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # The reconcile: the declared instances drive the defined domains. A oneshot that stays
        # "active" so a switch restarts it exactly when its inputs (the host file) changed.
        systemd.services.cwld-reconcile = lib.mkIf f.reconcile.enable {
          description = "VM/GPU runtime: define the declared instances (cwld reconcile)";
          wantedBy = [ "multi-user.target" ];
          after = [ "libvirtd.service" ];
          requires = [ "libvirtd.service" ];
          restartTriggers = [ config.environment.etc."cwld/host.json".source ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # the "-" prefix: a oneshot a switch starts runs INSIDE the switch, so a refused spec or a libvirt
            # error must never fail it (the outcome and the error are in the journal, the next change retries)
            ExecStart = "-${lib.getExe cfg.package} reconcile --config ${toString f.hostFile}";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # The executor. Root: it binds the card (sysfs, modprobe), runs the system libvirt and
        # reaches the desktop's systemd manager (a container's bus through its init's root).
        # It decides nothing: it runs the plans the conductor pushes as `granted`.
        systemd.services.cwld-follow = {
          description = "VM/GPU runtime: executes the plans the conductor grants (cwld follow)";
          wantedBy = [ "multi-user.target" ];
          wants = [ "cdct.socket" ];
          after = [
            "cdct.socket"
            "libvirtd.service"
          ];
          # virsh: libvirt's own event client (lifecycle events); kmod: modprobe; ssh: the
          # clean-stop command of a guest that ignores ACPI; curl: the live ladder's broker event
          # stream and status reads (the house HTTP adapter; without it the broker signal is silent).
          path = [
            config.virtualisation.libvirtd.package
            pkgs.kmod
            pkgs.openssh
          ]
          ++ lib.optional (f.ladder.enable && f.ladder.broker != null) pkgs.curl;
          environment = lib.optionalAttrs (f.kubeconfig != null) { KUBECONFIG = toString f.kubeconfig; };
          restartTriggers = [ (builtins.toJSON hostFile) ];
          serviceConfig = {
            ExecStart = "${lib.getExe cfg.package} follow --config ${toString f.hostFile}";
            StateDirectory = "cwld";
            StateDirectoryMode = "0750";
            Restart = "on-failure";
            RestartSec = 5;
            # SIGTERM never cuts a plan: the process exits after the plan in flight, so the stop
            # may take as long as a guest's clean stop plus the hand-over. 10 min: the longest a
            # switch may wait for a unit it restarts (a plan's own waits are shorter: guest stop
            # 180 s, holder wait 60 s, each systemd job 120 s).
            KillMode = "mixed";
            TimeoutStopSec = "10min";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };
      }
    ))
  ];
}
