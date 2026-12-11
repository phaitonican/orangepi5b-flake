{ lib, pkgs, ... }:

let
  defaults = import ./defaults.nix;

  # U-Boot is needed at image-build time, so it must be built for the build
  # platform. mk-uboot.nix knows the board's target system and selects the
  # native or cross package set accordingly.
  defaultUboot = import ./mk-uboot.nix {
    buildPkgs = pkgs.buildPackages;
  };
in
{
  options.orangepi5b = {
    username = lib.mkOption {
      type = lib.types.str;
      default = defaults.username;
      description = ''
        Initial normal user created for the board. Override this with
        `orangepi5b.username`, or through `lib.mkSystem`'s `username`
        argument, instead of copying the board modules.
      '';
    };

    initialPassword = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = defaults.initialPassword;
      description = ''
        Initial password for `orangepi5b.username`. Change it on first login.
        Set to `null` to create the account without a password (for example
        when SSH keys are provisioned out of band).
      '';
    };

    uboot = lib.mkOption {
      type = lib.types.package;
      default = defaultUboot;
      description = ''
        U-Boot package whose `u-boot-rockchip.bin` is written into the SD/eMMC
        image. The default is a U-Boot built for the build platform; override
        it if you build U-Boot yourself.
      '';
    };
  };
}
