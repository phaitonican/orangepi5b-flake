{ lib, pkgs, ... }:

{
  options.orangepi5b = {
    username = lib.mkOption {
      type = lib.types.str;
      default = "nixos";
      description = ''
        Initial normal user created for the board. Override this option in
        `hosts/orangepi5b/local.nix` or a derivative flake instead of copying
        the board modules.
      '';
    };

    initialPassword = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "nixos";
      description = ''
        Initial password for `orangepi5b.username`. Change it on first login.
        Set to `null` to create the account without a password (for example
        when SSH keys are provisioned out of band).
      '';
    };

    uboot = lib.mkOption {
      type = lib.types.package;
      # `pkgs` is already the target package set (native on aarch64, cross on
      # x86_64), so calling `pkgs.callPackage` builds U-Boot for the board on
      # whichever build platform evaluates the configuration.
      default = pkgs.callPackage ../pkgs/u-boot.nix { };
      description = ''
        U-Boot package whose `u-boot-rockchip.bin` is written into the SD/eMMC
        image. Override it if you build U-Boot yourself.
      '';
    };
  };
}
