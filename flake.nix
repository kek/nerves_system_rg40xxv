# SPDX-FileCopyrightText: None
# SPDX-License-Identifier: CC0-1.0
{
  description = "Build environment for nerves_system_rg40xxv on NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      # The Nerves toolchain and Buildroot's prebuilt host tools are used on
      # x86_64 Linux here; nothing else has been tried.
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      beam = pkgs.beam.packages.erlang_29;

      # Buildroot checks for literal paths such as /usr/bin/file, and packages
      # it builds have #!/usr/bin/perl and the like, so it needs a conventional
      # filesystem layout rather than a mkShell.
      fhs = pkgs.buildFHSEnv {
        name = "nerves-system-rg40xxv-env";

        targetPkgs = p: [
          beam.erlang
          beam.elixir_1_20

          # nixpkgs' gcc hardening rejects fwup's non-literal format strings,
          # and its tests create multi-gigabyte images.
          (p.fwup.overrideAttrs (old: {
            hardeningDisable = (old.hardeningDisable or [ ]) ++ [ "format" ];
            doCheck = false;
          }))
        ] ++ (with p; [
          squashfsTools
          gcc binutils gnumake cmake pkg-config autoconf automake libtool m4
          glibc.dev libxcrypt openssl openssl.dev ncurses ncurses.dev
          zlib zlib.dev libmnl libmnl.dev
          bc bison flex gettext texinfo perl python3
          bash coreutils diffutils file findutils gawk gnugrep gnused patch
          procps util-linux which hostname
          bzip2 cpio gnutar gzip lz4 rsync unzip xz zip zstd
          cacert curl git openssh wget
          glibcLocales
        ]);

        profile = ''
          export LANG=en_US.UTF-8
          export LOCALE_ARCHIVE=/usr/lib/locale/locale-archive

          # Only the tools above, so that a build does not depend on what else
          # is installed on the machine.
          export PATH=/usr/bin:/usr/sbin

          # Buildroot refuses some of these and mis-builds with others. The
          # target is chosen by mix.exs.
          unset LD_LIBRARY_PATH PERL_MM_OPT MIX_TARGET MIX_ENV
          export NIX_HARDENING_ENABLE=""

          # Upstream archives move and get regenerated; Buildroot's own mirror
          # keeps the exact files its hashes were taken from. Hashes are still
          # checked, and upstream is still the fallback.
          export BR2_PRIMARY_SITE="''${BR2_PRIMARY_SITE:-https://sources.buildroot.net}"

          # Archives are compiled for one Erlang; keep them apart from ~/.mix.
          export MIX_HOME="$PWD/.nix-mix"
        '';

        # `nix run . -- cmd args` runs a command, `nix run .` opens a shell.
        runScript = pkgs.writeShellScript "nerves-system-rg40xxv-run" ''
          set -e
          if [ ! -f nerves_defconfig ]; then
            echo "Run this from the nerves_system_rg40xxv checkout." >&2
            exit 1
          fi
          if ! ls "$MIX_HOME"/archives/nerves_bootstrap-* >/dev/null 2>&1; then
            # Outside the project: mix.exs needs nerves_bootstrap to load.
            (cd / && mix local.hex --force && mix local.rebar --force &&
              mix archive.install hex nerves_bootstrap "~> 1.17" --force)
          fi
          if [ $# -eq 0 ]; then exec bash; fi
          exec "$@"
        '';
      };

      build = pkgs.writeShellScriptBin "build-system" ''
        exec ${fhs}/bin/nerves-system-rg40xxv-env sh -c 'mix deps.get && mix compile'
      '';
    in
    {
      packages.${system} = {
        default = fhs;
        inherit build;
      };

      apps.${system} = {
        default = {
          type = "app";
          program = "${fhs}/bin/nerves-system-rg40xxv-env";
        };
        build = {
          type = "app";
          program = "${build}/bin/build-system";
        };
      };

      devShells.${system}.default = fhs.env;
    };
}
