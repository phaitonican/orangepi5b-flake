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
  # Add an SSH key for the unprivileged user (interactive login).
  # users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAA... you@example"
  # ];
  #
  # Deploying with `--target-host root@...` (see README.md) needs the root key.
  # users.users.root.openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAA... you@example"
  # ];
  #
  # Once key login works, stop accepting passwords.
  # services.openssh.settings.PasswordAuthentication = false;
  #
  # Other personal settings, for example:
  # networking.hostName = "my-orangepi5b";
  # programs.nh.enable = true;
  # environment.systemPackages = [ pkgs.bottom ];
}
