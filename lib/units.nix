# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/units.nix — the systemd units of the clones that follow their golden and of the replicas, as plain attribute sets. The same text serves a NixOS
# host (modules/layout) and a distro host managed by system-manager (which takes `systemd.services` in the NixOS shape), so nothing here assumes a
# NixOS option beyond `systemd.services` and an /etc file.
#
#   follow { pkgs; layout; user; saves ? { }; path; tools; }
#       one root oneshot per `layout.follows` row, `nixvm-follow-<purpose>-<os>` (nixvm-seat follow), and the polkit rule that lets `user` (the account
#       of the domains' session) START exactly these units. The domain's start command starts the unit at a COLD start, before it opens the disk.
#       saves."<purpose>/<os>" = files that, while they exist, mean a saved session of the disk's domain (the follow is refused then).
#   replica { pkgs; layout; from; path; tools; }
#       one unit per `layout.replicas` row, `nixvm-replica-<os>` (nixvm-replica follow --from <from>): it pulls, then blocks on the update host's next
#       acceptance and pulls again, and ends with the connection. `from` is the ssh destination of the update host in this host's ssh configuration.
#       `dispatcher` is a NetworkManager dispatcher script that starts the units when a connection comes up (the event "the source came into reach").
#   send { pkgs; layout; path; }
#       on the update host: one oneshot that delegates `zfs send` of every golden another host receives to `layout.sendAs` (nothing else).
#   path is the PATH string the units run with (the host's zfs, fuser, udevadm, ssh: /usr/bin on a distro host, the store on NixOS); tools is
#   { seat; replica; } (the packages).
{ lib }:
let
  esc = lib.escapeShellArg;
in
{
  follow =
    {
      pkgs,
      layout,
      user,
      saves ? { },
      path,
      tools,
    }:
    {
      services = lib.listToAttrs (
        map (f: {
          name = f.service;
          value = {
            description = "nixvm: make ${f.disk} again from the current version of ${f.golden} when it moved on (the replaced disk is parked under ${f.tmp})";
            environment.PATH = lib.mkForce path; # the units' whole PATH (NixOS and system-manager both set one from `path`)
            serviceConfig = {
              Type = "oneshot";
              ExecStart = pkgs.writeShellScript f.service ''
                exec ${tools.seat}/bin/nixvm-seat follow --disk ${esc f.disk} --golden ${esc f.golden} --tmp ${esc f.tmp} --keep ${toString f.keep} ${
                  lib.concatMapStringsSep " " (s: "--save ${esc s}") (saves."${f.purpose}/${f.os}" or [ ])
                }
              '';
            };
          };
        }) layout.follows
      );
      polkit = lib.optionalString (layout.follows != [ ]) ''
        // nixvm: ${user} may start the follow units of its seats (and nothing else of them): ${
          lib.concatMapStringsSep ", " (f: f.service) layout.follows
        }
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == ${builtins.toJSON user} &&
              action.lookup("verb") == "start" &&
              ${builtins.toJSON (map (f: "${f.service}.service") layout.follows)}.indexOf(action.lookup("unit")) >= 0) {
            return polkit.Result.YES;
          }
        });
      '';
    };

  replica =
    {
      pkgs,
      layout,
      from,
      path,
      tools,
    }:
    {
      services = lib.listToAttrs (
        map (r: {
          name = r.service;
          value = {
            description = "nixvm: receive the accepted versions of ${r.golden} from ${r.from}, then wait there for the next one (ends with the connection)";
            wantedBy = [ "multi-user.target" ];
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            environment.PATH = lib.mkForce path; # the units' whole PATH (NixOS and system-manager both set one from `path`)
            serviceConfig = {
              Type = "simple";
              ExecStart = pkgs.writeShellScript r.service ''
                exec ${tools.replica}/bin/nixvm-replica follow --from ${esc from} --golden ${esc r.golden} --remote-golden ${esc r.remote}
              '';
            };
          };
        }) layout.replicas
      );
      dispatcher = lib.optionalString (layout.replicas != [ ]) ''
        #!/bin/sh
        # nixvm: a connection came up, so the update host may be in reach: the replica units pull (a running one is left as it is)
        case "$2" in
          up | connectivity-change) systemctl start --no-block ${lib.concatMapStringsSep " " (r: "${r.service}.service") layout.replicas} ;;
        esac
      '';
    };

  send =
    {
      pkgs,
      layout,
      path,
    }:
    lib.optionalAttrs (layout.sources != [ ] && layout.sendAs != null) {
      nixvm-golden-send-allow = {
        description = "nixvm: ${layout.sendAs} may zfs send the goldens other hosts receive (${lib.concatMapStringsSep ", " (s: s.golden) layout.sources})";
        wantedBy = [ "multi-user.target" ];
        after = [ "zfs-import.target" ];
        environment.PATH = lib.mkForce path; # the units' whole PATH (NixOS and system-manager both set one from `path`)
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "nixvm-golden-send-allow" (
            lib.concatMapStringsSep "\n" (s: "zfs allow -u ${esc layout.sendAs} send ${esc s.golden}") layout.sources
          );
        };
      };
    };
}
