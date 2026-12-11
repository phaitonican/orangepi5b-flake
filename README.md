# NixOS on the Orange Pi 5B (RK3588S)

Two NixOS images for the Orange Pi 5B (RK3588S), usable on SD card or eMMC:

| Output | Build | Description |
| --- | --- | --- |
| **server** | `nix build .#server` | Headless server: eMMC/SD, Ethernet, USB-C/PD, RTC, serial + HDMI console, SSH, Wi-Fi/Bluetooth |
| **full** | `nix build .#full` | Adds HDMI acceleration, Mali-G610 GPU, NPU, video decode and `rkmon` |

The board runs `aarch64-linux`. Build the image on an `x86_64-linux` or
`aarch64-linux` machine, flash it, then update the board natively (recommended)
or from a build machine.

Not supported by mainline yet: H.264/H.265 hardware encoding and the vendor
RKNN-Toolkit2/librknnrt stack.

## Requirements

- A Linux build machine with Nix and flakes enabled (`x86_64-linux` or
  `aarch64-linux`).
- An Orange Pi 5B with eMMC.
- A USB-C data cable and access to the maskrom button for the first flash.
- A USB-TTL serial adapter is strongly recommended (`ttyS2`, `1500000` baud).
  HDMI also works.

## Build the image

If you intend to log in or deploy over SSH right after flashing, set up your
keys in `hosts/orangepi5b/local.nix` *before* building: the stock image only
allows password login as `nixos`, and `--target-host root@...` needs a root
key. See [Personalize before flashing](#personalize-before-flashing-optional) and
[SSH access and deployment keys](#ssh-access-and-deployment-keys).

```shell
nix build .#server --out-link result-server
nix build .#full --out-link result-full
```

On `x86_64-linux` these use the cross configurations; on `aarch64-linux` they
build natively. The images are written to:

```text
result-server/sd-image/nixos-image-sd-card-server-*.img
result-full/sd-image/nixos-image-full-sd-card-*.img
```

`nix develop` provides the formatting and flashing tools.

### Personalize before flashing (optional)

The stock image creates the user `nixos` with password `nixos` and no SSH
keys. Everything personal for this repository goes in one file:

```text
hosts/orangepi5b/local.nix
```

It is imported by the `server` and `full` configurations, so it applies to the
images, `nixosConfigurations` and on-board rebuilds alike. The file is empty by
default, so a stock checkout behaves exactly like the published images until
you edit it; it contains commented examples for keys, hostname and packages.
Keep it tracked by git, because flakes ignore untracked files.

If you want SSH access right after the first boot, add your key there before
building. [SSH access and deployment keys](#ssh-access-and-deployment-keys)
has the exact snippets, including the root key that `--target-host` uses.

## Flash the eMMC (maskrom)

`rkdeveloptool` is available in the dev shell (`nix develop`).

1. Power off the board, connect the USB-C port to your build machine, hold the
   maskrom button, then apply power.
2. Verify maskrom mode:

   ```shell
   rkdeveloptool ld
   ```

3. Build the RK3588 loader:

   ```shell
   git clone https://github.com/rockchip-linux/rkbin --depth 1
   cd rkbin
   ./tools/boot_merger RKBOOT/RK3588MINIALL.ini
   cd ..
   ```

4. Upload the loader and write the image (use `result-server` for the server
   image):

   ```shell
   sudo rkdeveloptool db rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool ul rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool wl 0 result-full/sd-image/nixos-image-full-sd-card-*.img
   sudo rkdeveloptool rd
   ```

The root partition grows to fill the eMMC on first boot.

## First boot

Connect the serial console (`ttyS2`, `1500000` baud) or an HDMI display, then
power on.

1. Log in as `nixos` with password `nixos`.
2. Run `passwd` and change the password.
3. Connect the board to your network (Ethernet or Wi-Fi via NetworkManager).

From here you can either keep working on the console or set up key-based SSH
access, as described next.

## SSH access and deployment keys

OpenSSH with password authentication is enabled in the stock image, so you can
log in as `nixos` with its password until you add keys. The `root` account has
no password and only becomes reachable once you add a root key. Keys belong in
`hosts/orangepi5b/local.nix`, whether you edit it before flashing or on the
board followed by a rebuild.

For interactive logins, add a key for the unprivileged user:

```nix
users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];
```

Deploying with `--target-host` connects as the user in the target, and the
commands below use `root@`, so add a root key as well:

```nix
users.users.root.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];
```

If you did not add keys before flashing, put this repository on the board, add
them in `hosts/orangepi5b/local.nix` and rebuild once:

```shell
sudo nixos-rebuild switch --flake .#orangepi5b-full
# server image: .#orangepi5b-server
```

Once key login works, set
`services.openssh.settings.PasswordAuthentication = false` in
`hosts/orangepi5b/local.nix` and rebuild again.

## Update the board

Update the inputs first if needed. `flake.lock` pins nixpkgs, which also selects
the kernel and U-Boot:

```shell
nix flake update            # update every input
nix flake update nixpkgs    # update only nixpkgs
```

### Option A: build on the board (recommended)

Copy or clone the flake to the board, then run:

```shell
sudo nixos-rebuild switch --flake .#orangepi5b-server
# or .#orangepi5b-full
```

From another machine you can also ask the board to do the build:

```shell
nixos-rebuild switch --flake .#orangepi5b-full \
  --target-host root@orangepi5b \
  --build-host root@orangepi5b
```

### Option B: build on another machine and push

Use the attribute that matches the machine doing the build:

```shell
# x86_64-linux build machine
nixos-rebuild switch --flake .#orangepi5b-server-cross \
  --target-host root@orangepi5b

# aarch64-linux build machine
nixos-rebuild switch --flake .#orangepi5b-server \
  --target-host root@orangepi5b
```

Use `.#orangepi5b-full-cross` / `.#orangepi5b-full` for the full image. On a
non-NixOS build machine, prefix the command with
`nix run nixpkgs#nixos-rebuild --`.

For kernel or initrd changes, use `boot` instead of `switch` and reboot when
convenient.

SSH options can be passed through `NIX_SSHOPTS`, for example:

```shell
export NIX_SSHOPTS="-p 2222 -i ~/.ssh/orangepi5b"
```

`nixos-rebuild` updates the system and the boot entries but never rewrites the
partition table or U-Boot; updating U-Boot requires a deliberate reflash.

## Use an SD card

The same image boots from an SD card:

```shell
sudo dd if=result-server/sd-image/nixos-image-sd-card-server-*.img \
  of=/dev/sdX bs=4M status=progress conv=fsync
```

U-Boot is included in the image. Do not leave an identical SD card inserted
next to the eMMC: both use the root label `NIXOS_SD`.

## Use this flake as board support

Keep this repository as board support and put your keys, hostname and packages
in your own flake. Use `lib.mkSystem` with `lib.profiles`, or import
`nixosModules.server`/`nixosModules.full` directly. (The equivalent for building
this checkout directly is `hosts/orangepi5b/local.nix`; the exported modules do
not include it.)

```nix
{
  inputs = {
    orangepi5b-flake.url = "github:phaitonican/orangepi5b-flake";
    nixpkgs.follows = "orangepi5b-flake/nixpkgs";
  };

  outputs =
    { orangepi5b-flake, ... }:
    let
      board = orangepi5b-flake.lib.mkSystem {
        profile = orangepi5b-flake.lib.profiles.server;
        extraModules = [ ./hosts/my-board.nix ];
      };
    in
    {
      nixosConfigurations.my-board = board;
    };
}
```

On an `x86_64` build machine, pass
`buildSystem = orangepi5b-flake.lib.imageBuildSystem` to `mkSystem` for a
`my-board-cross` variant, then expose the image as
`packages.x86_64-linux.image = boardCross.config.system.build.sdImage;`.

Put board-specific settings in `hosts/my-board.nix`:

```nix
{ config, pkgs, ... }:
{
  networking.hostName = "my-board";

  users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAA... you@example"
  ];
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAA... you@example"
  ];

  services.openssh.settings.PasswordAuthentication = false;
  environment.systemPackages = [ pkgs.htop ];
}
```

Build or deploy with your own attribute names:

```shell
nix build .#image --out-link result
nixos-rebuild switch --flake .#my-board --target-host root@my-board
sudo nixos-rebuild switch --flake .#my-board   # on the board
```

For a native configuration only, import the self-contained module directly:

```nix
nixosConfigurations.my-board = nixpkgs.lib.nixosSystem {
  modules = [
    orangepi5b-flake.nixosModules.server
    ./hosts/my-board.nix
  ];
};
```

Update the input with:

```shell
nix flake update orangepi5b-flake
```

Because `nixpkgs` follows `orangepi5b-flake/nixpkgs`, this also moves your flake
to the nixpkgs revision pinned here. Commit `flake.lock`, then rebuild or
deploy.

## Troubleshooting

### An update does not boot

The bootloader timeout is `0`, so the default entry boots immediately. The
reliable recovery is maskrom mode and reflashing a known-good image. Reflashing
resets `/var` and home directories, so keep important data elsewhere.

U-Boot itself is only changed by a deliberate reflash; a failed
`nixos-rebuild` leaves the bootloader intact.

### SSH hangs or freezes over Wi-Fi

OpenSSH marks interactive sessions with DSCP EF, and some routers drop or stall
those frames on the way to a Wi-Fi client. Confirm with:

```shell
ssh -o IPQoS=none nixos@orangepi5b uptime   # works
ssh -o IPQoS=ef   nixos@orangepi5b uptime   # hangs
```

Workaround on the client in `~/.ssh/config`:

```text
Host orangepi5b
    IPQoS none
    TCPKeepAlive yes
    ServerAliveInterval 15
    ServerAliveCountMax 3
```

The real fix is on the router (disable WMM/QoS) or by using Ethernet.

### Grow the root partition

The image grows partition 2 and the ext4 filesystem to the full device on boot
(`boot.growPartition` and `fileSystems."/".autoResize`). If an older image is
still ~5 GiB, grow it manually:

```shell
root=$(findmnt -no SOURCE /)
disk=$(lsblk -npo PKNAME "$root")
sudo nix shell nixpkgs#cloud-utils nixpkgs#e2fsprogs -c bash -c \
  'growpart "$1" "${2##*[!0-9]}" || true; resize2fs "$2"' _ "$disk" "$root"
df -h /
```

No reboot is needed: `growpart` resizes the partition online and `resize2fs`
grows the mounted filesystem.

## License

MIT, see [LICENSE](LICENSE).
