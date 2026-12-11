{
  description = "NixOS images for the Orange Pi 5B (Rockchip RK3588S)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      lib = nixpkgs.lib;

      # Shared with `hosts/orangepi5b/options.nix`, so the stock images and
      # the standalone `nixosModules` use the same defaults.
      defaults = import ./hosts/orangepi5b/defaults.nix;

      # The board itself. NixOS configurations are built natively for this
      # platform, so `nixos-rebuild switch` on the board does not need any
      # x86_64 build tools (which it cannot run).
      hostSystem = "aarch64-linux";

      # The build machine for the `*-cross` configurations and for
      # `packages.x86_64-linux`. The images also build natively on any
      # `aarch64-linux` machine via `packages.aarch64-linux`; x86_64 is not
      # required. This only applies to the `packages` outputs;
      # `nixosConfigurations` stays native.
      imageBuildSystem = "x86_64-linux";

      systems = [
        hostSystem
        imageBuildSystem
      ];

      # The board profiles. `common.nix` is included by `mkSystem` and by the
      # `nixosModules` outputs; the profiles only add what differs between the
      # images.
      common = ./hosts/orangepi5b/common.nix;
      profiles = {
        server = ./hosts/orangepi5b/server.nix;
        full = ./hosts/orangepi5b/full.nix;
      };

      # Personal settings for this checkout: hostname, users, SSH keys,
      # packages. It is empty by default. Only `configsFor` adds it, so the
      # images and `nixosConfigurations` pick it up while `lib.mkSystem` and
      # `nixosModules` stay free of this repository's personal settings.
      local = ./hosts/orangepi5b/local.nix;

      # The shared board module, with the platform defaulted so it is usable
      # on its own. Profiles are layered on top of this.
      commonModule = {
        imports = [ common ];
        nixpkgs.hostPlatform = lib.mkDefault hostSystem;
      };

      mkSystem =
        {
          profile,
          buildSystem ? hostSystem,
          username ? defaults.username,
          initialPassword ? defaults.initialPassword,
          extraModules ? [ ],
          extraSpecialArgs ? { },
        }:
        nixpkgs.lib.nixosSystem {
          # Must be null because commonModule sets nixpkgs.hostPlatform.
          system = null;

          # Modules get the board values through the orangepi5b.* options.
          specialArgs = extraSpecialArgs;

          modules = [
            {
              nixpkgs.buildPlatform = buildSystem;

              # These are board options, so they can also be overridden by an
              # `extraModules` entry.
              orangepi5b.username = lib.mkDefault username;
              orangepi5b.initialPassword = lib.mkDefault initialPassword;
            }
            commonModule
            profile
          ]
          ++ extraModules;
        };

      configsFor = lib.genAttrs systems (
        buildSystem:
        lib.mapAttrs (
          _name: profile:
          mkSystem {
            inherit profile buildSystem;
            extraModules = [ local ];
          }
        ) profiles
      );

      # Complete modules for direct `imports = [ ... ]` use. They include
      # common.nix and default the platform, so they do not need
      # `lib.mkSystem` or special arguments.
      mkBoardModule = profile: {
        imports = [
          commonModule
          profile
        ];
      };

      serverModule = mkBoardModule profiles.server;
      fullModule = mkBoardModule profiles.full;
    in
    {
      # Reusable building blocks for derivative flakes. Use the profiles in
      # `lib.profiles` with `lib.mkSystem` when you need native/cross variants:
      #
      #   profile = orangepi5b-flake.lib.profiles.server;
      #   board = orangepi5b-flake.lib.mkSystem { inherit profile; };
      #
      # `lib.mkSystem` includes common.nix, the platform settings and the
      # matching U-Boot build.
      lib = {
        inherit
          hostSystem
          imageBuildSystem
          mkSystem
          profiles
          ;
      };

      # Self-contained modules, for example:
      #
      #   nixosConfigurations.my-board = nixpkgs.lib.nixosSystem {
      #     modules = [ orangepi5b-flake.nixosModules.server ];
      #   };
      #
      # `nixosModules.common` is the shared fragment without a profile;
      # normally use `server` or `full`.
      nixosModules = {
        default = serverModule;
        common = commonModule;
        server = serverModule;
        full = fullModule;
      };

      nixosConfigurations =
        lib.mapAttrs' (name: config: lib.nameValuePair "orangepi5b-${name}" config) configsFor.${hostSystem}
        // lib.mapAttrs' (
          name: config: lib.nameValuePair "orangepi5b-${name}-cross" config
        ) configsFor.${imageBuildSystem};

      # `nix build .#server` selects the cross-compiled image on x86_64-linux
      # and the native image on aarch64-linux (including the board). `uboot`
      # comes from the same config option that the images use.
      packages = lib.genAttrs systems (
        system:
        let
          configs = configsFor.${system};
        in
        lib.mapAttrs (_name: config: config.config.system.build.sdImage) configs
        // {
          uboot = configs.server.config.orangepi5b.uboot;
        }
      );

      formatter = lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.nixfmt);

      devShells = lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              nixfmt
              rkdeveloptool
            ];
          };
        }
      );
    };
}
