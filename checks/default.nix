# SPDX-License-Identifier: MIT OR Apache-2.0
{
  buildPkgs,
  pkgs,
  lib,
  system,
  vmHostModule,
  guestsModule,
  archModule,
  cwldModule,
  layoutModule,
}:
let
  fixtures = import ./fixtures.nix {
    inherit
      buildPkgs
      pkgs
      lib
      system
      vmHostModule
      guestsModule
      archModule
      cwldModule
      layoutModule
      ;
  };
  results = map (file: import file fixtures) [
    ./check-host-only-toplevel-evaluates.nix
    ./check-host-only-libvirtd-enabled.nix
    ./check-host-only-swtpm-enabled-by-default.nix
    ./check-host-only-no-guest-apply-services.nix
    ./check-host-only-no-bridge-still-evaluates.nix
    ./check-host-socket-activated-opt-in.nix
    ./check-host-socket-activated-default-off.nix
    ./check-guests-need-a-host-fails-when-host-disabled.nix
    ./check-guest-required-no-disks-fails.nix
    ./check-guest-required-disk-source-unset-fails.nix
    ./check-one-guest-toplevel-evaluates.nix
    ./check-one-guest-xml-rendered-to-etc.nix
    ./check-one-guest-xml-contains-memory.nix
    ./check-one-guest-xml-contains-vcpu.nix
    ./check-one-guest-xml-contains-disk-source.nix
    ./check-one-guest-xml-uses-host-bridge-by-default.nix
    ./check-one-guest-xml-defaults-to-uefi-firmware.nix
    ./check-one-guest-xml-defaults-to-localtime-clock.nix
    ./check-one-guest-apply-service-defines-and-disables-autostart-by-default.nix
    ./check-one-guest-apply-service-wanted-by-multi-user.nix
    ./check-guest-own-bridge-xml-uses-guest-override-not-host-default.nix
    ./check-guest-autostart-apply-service-omits-disable-flag.nix
    ./check-storage-pool-apply-service-rendered.nix
    ./check-storage-pool-apply-service-uses-declared-path.nix
    ./check-storage-pool-autostart-false-reaches-disable-flag.nix
    ./check-zvol-nossd-gotcha-passes-when-nossd-present.nix
    ./check-zvol-nossd-gotcha-fails-when-nossd-missing.nix
    ./check-zvol-nossd-gotcha-not-checked-when-zvolBacked-false.nix
    ./check-envelope-memory-required-fails-without-nixhost-at-all.nix
    ./check-envelope-absent-nixhost-produces-a-named-assertion-not-a-raw-crash.nix
    ./check-envelope-memory-required-fails-when-nixhost-declares-guest-without-ram.nix
    ./check-envelope-read-from-nixhost-renders-memory-and-vcpu.nix
    ./check-envelope-cpu-quota-absent-omits-vcpu-element.nix
    ./check-envelope-cpu-quota-absent-still-builds.nix
    ./check-envelope-fractional-quota-cores-rounds-up-to-whole-vcpu.nix
    ./check-envelope-kind-disagreement-fails.nix
    ./check-envelope-matching-kind-builds-fine.nix
    ./check-envelope-kind-unset-in-real-nixhost-shape-does-not-raw-crash.nix
    ./check-fact-wiring-all-siblings-faithful-has-no-warnings.nix
    ./check-fact-wiring-no-nixhost-composed-has-no-warnings.nix
    ./check-fact-wiring-nixhost-environments-renamed-warns-exactly-once.nix
    ./check-fact-wiring-nixhost-environments-renamed-still-fails-for-its-own-unrelated-mandatory-ram-reason.nix
    ./check-guest-bridge-fails-when-neither-host-nor-guest-names-one.nix
    ./check-guest-bridge-failure-names-the-guest-not-the-host.nix
    ./check-guest-bridge-passes-when-only-the-guest-names-one.nix
    ./check-arch-select-default-is-the-host-cpu-only-qemu.nix
    ./check-arch-select-default-target-list-is-exactly-the-hosts-own.nix
    ./check-arch-select-opting-in-does-not-fall-back-to-the-unrestricted-qemu.nix
    ./check-arch-select-opting-in-adds-exactly-the-named-target.nix
    ./check-arch-select-selecting-images-does-not-widen-the-declared-stance.nix
    ./check-arch-select-the-hosts-own-targets-survive-opting-in.nix
    ./check-tools-empty-selection-adds-nothing-of-its-own.nix
    ./check-tools-selection-reaches-systemPackages.nix
    ./check-tools-manager-and-installer-collapse-to-one-nixpkgs-attribute.nix
    ./check-tools-daemon-rows-are-not-nixvms-to-install.nix
    ./check-tools-daemon-rows-arrive-from-the-libvirtd-module-instead.nix
    ./check-tools-no-warning-on-todays-catalogue.nix
    ./check-remotes-nixos-renders-under-var-lib.nix
    ./check-remotes-nixos-does-not-render-into-etc.nix
    ./check-remotes-nixos-renders-nothing-when-none-declared.nix
    ./check-remotes-bad-alias-name-fails-by-name.nix
    ./check-remotes-a-quote-in-the-uri-fails.nix
    ./check-arch-plane-stub-rejects-a-virtualisation-option.nix
    ./check-arch-plane-stub-rejects-boot-kernel-modules.nix
    ./check-arch-plane-stub-rejects-filesystems.nix
    ./check-arch-plane-stub-rejects-the-nixos-backend.nix
    ./check-arch-plane-backend-evaluates-cleanly.nix
    ./check-arch-plane-backend-sets-no-assertion-of-its-own-when-clean.nix
    ./check-arch-plane-default-installs-the-x86-only-qemu.nix
    ./check-arch-plane-default-installs-no-foreign-arch-package.nix
    ./check-arch-plane-never-selects-qemu-full-or-qemu-emulators-full.nix
    ./check-arch-plane-opting-in-adds-exactly-the-named-architectures.nix
    ./check-arch-plane-daemon-stance-carries-libvirts-nat-dependency.nix
    ./check-arch-plane-tools-are-not-installed-unless-selected.nix
    ./check-arch-plane-selected-tools-reach-the-pacman-list.nix
    ./check-arch-plane-disabled-host-publishes-no-packages.nix
    ./check-arch-plane-package-lists-never-contain-a-null.nix
    ./check-arch-plane-todays-catalogue-needs-no-aur.nix
    ./check-arch-plane-pool-units-use-the-distro-virsh.nix
    ./check-arch-plane-zvol-backed-pool-warns-rather-than-asserting.nix
    ./check-arch-plane-no-warning-for-a-pool-that-is-not-zvol-backed.nix
    ./check-arch-plane-remotes-render-into-etc-libvirt.nix
    ./check-arch-plane-remotes-render-the-declared-uri-as-an-alias.nix
    ./check-arch-plane-remotes-do-not-require-the-host-stance.nix
    ./check-arch-plane-no-remotes-means-the-distro-file-is-left-alone.nix
    ./check-resolve-arch-list-excludes-aur-entries.nix
    ./check-resolve-aur-list-holds-only-aur-entries.nix
    ./check-resolve-an-aur-entry-is-not-unavailable-on-arch.nix
    ./check-resolve-unavailable-on-arch-is-exactly-the-entries-with-no-pacman-name.nix
    ./check-resolve-every-entry-is-in-exactly-one-arch-channel.nix
    ./check-resolve-nixpkgs-list-withholds-libvirtd-delivered-entries.nix
    ./check-resolve-nixpkgs-list-drops-entries-with-no-nixpkgs-attribute.nix
    ./check-resolve-qemu-targets-keep-the-native-ones-and-deduplicate.nix
    ./check-resolve-alias-name-rules-accept-and-reject.nix
    ./check-resolve-uri-rules-reject-a-quote-and-a-newline.nix
    ./check-arch-plane-installs-nothing-from-nixpkgs.nix
    ./check-arch-plane-nothing-in-todays-catalogue-is-unavailable-on-arch.nix
    ./check-arch-plane-pacman-lists-cover-every-selected-entry.nix
    ./check-tools-no-libvirtd-delivered-row-reaches-the-nixos-install-list.nix
    ./check-catalogue-every-entry-names-itself-on-both-channels.nix
    ./check-catalogue-no-row-is-deliverable-by-nothing.nix
    ./check-catalogue-a-null-nixpkgs-attribute-is-always-explained.nix
    ./check-catalogue-daemon-rows-name-a-real-nixpkgs-attribute-and-are-marked-viaLibvirtd.nix
    ./check-catalogue-every-tool-row-carries-a-nixpkgs-attribute-and-is-not-viaLibvirtd.nix
    ./check-catalogue-every-architecture-row-has-a-pacman-name-and-no-nixpkgs-package.nix
    ./check-catalogue-every-architecture-row-names-at-least-one-qemu-target.nix
    ./check-catalogue-architecture-rows-and-their-targets-agree-in-shape.nix
    ./check-catalogue-the-host-architecture-is-not-selectable.nix
  ];
  xmlRenderResults = map (file: import file fixtures) [
    ./check-xml-render-zvol-disk-uses-block-source.nix
    ./check-xml-render-file-disk-uses-file-source.nix
    ./check-xml-render-tpm-block-present-when-enabled.nix
    ./check-xml-render-tpm-block-absent-by-default.nix
    ./check-xml-render-graphics-block-absent-when-disabled.nix
    ./check-xml-render-mac-address-rendered-when-pinned.nix
    ./check-xml-render-bios-firmware-omits-firmware-attribute.nix
    ./check-xml-render-extra-domain-xml-appended.nix
    ./check-xml-render-name-and-bridge-escaped.nix
    ./check-xml-render-vcpu-rendered-when-cores-set.nix
    ./check-xml-render-vcpu-omitted-when-cores-null.nix
  ];
  cwldResults = import ./cwld-checks.nix fixtures;
  layoutResults = import ./layout-checks.nix fixtures;
  allResults = results ++ xmlRenderResults ++ cwldResults ++ layoutResults;
  failed = builtins.filter (r: !r.ok) allResults;
  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
in
if failed != [ ] then
  throw ''
    nixvm eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length allResults)}):
    ${report}
  ''
else
  {
    eval-tests =
      buildPkgs.runCommand "nixvm-eval-tests-${system}"
        { passedCount = toString (builtins.length allResults); }
        ''
          echo "all $passedCount nixvm eval tests passed for ${system}"
          touch $out
        '';
  }
