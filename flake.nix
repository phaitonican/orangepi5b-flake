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

      # The shared board module, with the platform defaulted so it is usable
      # on its own. Profile modules are layered on top of this.
      commonModule = {
        imports = [ ./modules/common.nix ];
        nixpkgs.hostPlatform = lib.mkDefault hostSystem;
      };

      # Complete modules for direct `imports = [ ... ]` or `lib.mkSystem` use.
      # They include common.nix and default the platform, so they do not need
      # any special arguments.
      mkBoardModule = profileModule: {
        imports = [
          commonModule
          profileModule
        ];
      };

      serverModule = mkBoardModule ./modules/server.nix;
      fullModule = mkBoardModule ./modules/full.nix;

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

      mkSystem =
        {
          module ? serverModule,
          buildSystem ? hostSystem,
          extraModules ? [ ],
          extraSpecialArgs ? { },
        }:
        nixpkgs.lib.nixosSystem {
          # Must be null because commonModule sets nixpkgs.hostPlatform.
          system = null;

          # Modules configure board settings through the orangepi5b.* options.
          specialArgs = extraSpecialArgs;

          modules = [
            { nixpkgs.buildPlatform = buildSystem; }
            module
          ]
          ++ extraModules;
        };

      # Build the standard native + cross nixosConfigurations, SD/eMMC image
      # packages, U-Boot package, formatter and devShells for a set of board
      # variants. Derivative flakes can reuse this directly instead of
      # repeating the native/cross matrix wiring.
      mkBoardFlake =
        {
          variants,
          commonModules ? [ ],
          hostPrefix ? "orangepi5b",
          ubootVariant ? "server",
        }:
        let
          configsFor = lib.genAttrs systems (
            buildSystem:
            lib.mapAttrs (
              _name: variant:
              mkSystem {
                inherit buildSystem;
                module = variant.module or serverModule;
                extraModules = commonModules ++ (variant.extraModules or [ ]);
                extraSpecialArgs = variant.extraSpecialArgs or { };
              }
            ) variants
          );
        in
        {
          nixosConfigurations =
            lib.mapAttrs' (
              name: config: lib.nameValuePair "${hostPrefix}-${name}" config
            ) configsFor.${hostSystem}
            // lib.mapAttrs' (
              name: config: lib.nameValuePair "${hostPrefix}-${name}-cross" config
            ) configsFor.${imageBuildSystem};

          # `nix build .#<variant>` selects the cross-compiled image on
          # x86_64-linux and the native image on aarch64-linux (including the
          # board). `uboot` comes from the same config option that the images
          # use.
          packages = lib.genAttrs systems (
            system:
            let
              configs = configsFor.${system};
              ubootConfig =
                if configs ? ${ubootVariant} then
                  configs.${ubootVariant}
                else
                  builtins.head (lib.attrValues configs);
            in
            lib.mapAttrs (_name: config: config.config.system.build.sdImage) configs
            // {
              uboot = ubootConfig.config.orangepi5b.uboot;
            }
          );

          inherit formatter devShells;
        };

      boardOutputs = mkBoardFlake {
        # Personal settings for this checkout: hostname, users, SSH keys,
        # packages. It is empty by default. Only `boardOutputs` adds it, so the
        # images and `nixosConfigurations` pick it up while `lib.mkSystem`,
        # `lib.mkBoardFlake` and `nixosModules` stay free of this repository's
        # personal settings.
        commonModules = [ ./hosts/orangepi5b/local.nix ];
        variants = {
          server.module = serverModule;
          full.module = fullModule;
        };
      };
    in
    boardOutputs
    // {
      # Reusable building blocks for derivative flakes. Use `lib.mkBoardFlake`
      # for a full native/cross flake or `lib.mkSystem` with `nixosModules.*`
      # for individual configurations:
      #
      #   board = orangepi5b-flake.lib.mkSystem {
      #     module = orangepi5b-flake.nixosModules.server;
      #     extraModules = [ ./hosts/my-board.nix ];
      #   };
      lib = {
        inherit
          hostSystem
          imageBuildSystem
          mkSystem
          mkBoardFlake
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
    };
}
