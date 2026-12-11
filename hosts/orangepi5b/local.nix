# Personal settings for this board.
#
# This file is imported by the `server` and `full` configurations in this
# repository: `nixosConfigurations`, the `packages` images and therefore also
# `nixos-rebuild switch` on the board. It is intentionally empty, so a stock
# checkout builds exactly like the published images until you edit it.
#
# Keep this file in the git index. Nix flakes only see files tracked by git,
# so an untracked copy is silently ignored during evaluation.
#
# The exported `nixosModules`/`lib.mkSystem` outputs do not include this file;
# derivative flakes put their own settings in their `extraModules` instead.
{ config, pkgs, ... }:
{
  # Add an SSH key for the unprivileged user. This also enables
  # `nixos-rebuild --target-host nixos@...` once `trusted-users` below is set.
  # users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAA... you@example"
  # ];
  #
  # The root key is what `nixos-rebuild --target-host root@...` uses.
  # users.users.root.openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAA... you@example"
  # ];
  #
  # Let the unprivileged user use the Nix daemon for remote deployments
  # (`--elevate sudo`). Not needed for deployments as root.
  # nix.settings.trusted-users = [ "@wheel" ];
  #
  # Once key login works, stop accepting passwords.
  # services.openssh.settings.PasswordAuthentication = false;
  #
  # Other personal settings, for example:
  # networking.hostName = "my-orangepi5b";
  # environment.systemPackages = [ pkgs.htop ];
}
