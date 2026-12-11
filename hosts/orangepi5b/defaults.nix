# Defaults for a fresh installation: one normal user called `nixos` with the
# password `nixos`. This file is shared by flake.nix (`lib.mkSystem`) and
# options.nix (standalone `nixosModules` use), so both paths stay in sync.
# Change the password on first login.
{
  username = "nixos";
  initialPassword = "nixos";
}
