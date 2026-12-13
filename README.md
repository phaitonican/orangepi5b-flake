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

## Personalize (optional)

Personal settings, including SSH keys, go in `hosts/orangepi5b/local.nix`. It is
imported by both profiles, applies to images and on-board rebuilds, and is empty
by default. Keep it tracked, since flakes ignore untracked files.

The stock image logs in as `nixos` with password `nixos`; `root` has no
password. Add keys before building if you want SSH from the first boot:

```nix
# interactive login
users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];
# nixos-rebuild --target-host root@...
users.users.root.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];
```

If you already flashed, add the same to `local.nix` on the board and rebuild
once (see [Update the board](#update-the-board)). Once key login works, set
`services.openssh.settings.PasswordAuthentication = false`.

## Build the image

Settings and keys from [Personalize](#personalize-optional) are baked into the
image, so set them up first.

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

If you set up keys in [Personalize](#personalize-optional) before flashing,
key-based SSH works now; otherwise add them there and rebuild on the board.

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

If you prefer the Rust-based [`nh`](https://github.com/nix-community/nh)
wrapper (cleaner build output and package diffs):

```shell
nh os switch . -H orangepi5b-server
# or without installing nh first:
nix run nixpkgs#nh -- os switch . -H orangepi5b-server
```

From another machine you can also ask the board to do the build:

```shell
nixos-rebuild switch --flake .#orangepi5b-full \
  --target-host root@orangepi5b \
  --build-host root@orangepi5b

# or with nh:
nh os switch . -H orangepi5b-full \
  --target-host root@orangepi5b \
  --build-host root@orangepi5b
```

### Option B: build on another machine and push

Use the attribute that matches the machine doing the build:

```shell
# x86_64-linux build machine
nixos-rebuild switch --flake .#orangepi5b-server-cross \
  --target-host root@orangepi5b
# or with nh:
nh os switch . -H orangepi5b-server-cross \
  --target-host root@orangepi5b

# aarch64-linux build machine
nixos-rebuild switch --flake .#orangepi5b-server \
  --target-host root@orangepi5b
# or with nh:
nh os switch . -H orangepi5b-server \
  --target-host root@orangepi5b
```

Use `.#orangepi5b-full-cross` / `.#orangepi5b-full` for the full image. On a
non-NixOS build machine, prefix the command with
`nix run nixpkgs#nixos-rebuild --`.

For remote deploys with **automatic rollback** if SSH/networking breaks after
activation, derivative flakes can wire up Rust-based
[`deploy-rs`](https://github.com/serokell/deploy-rs) (see
[Use this flake as board support](#use-this-flake-as-board-support)).

For kernel or initrd changes, use `boot` instead of `switch` and reboot when
convenient.

SSH options can be passed through `NIX_SSHOPTS`, for example:

```shell
export NIX_SSHOPTS="-p 2222 -i ~/.ssh/orangepi5b"
```

`nixos-rebuild` updates the system and the boot entries but never rewrites the
partition table or U-Boot. A new U-Boot is written separately, as described in
[Update only U-Boot](#update-only-u-boot).

### Update only U-Boot

U-Boot is written at LBA 64 (32 KiB), and the first partition starts at
32 MiB, so the bootloader sits in a reserved gap outside every partition. A
new `u-boot-rockchip.bin` can be written into that gap without touching the
GPT, the root filesystem, `/var`, home directories or NixOS generations. This
is only needed when a `flake.lock` update or a defconfig change rebuilds
U-Boot; `nixos-rebuild` never updates it.

Build the same package the image uses (cross on `x86_64-linux`, native on the
board):

```shell
nix build .#uboot --out-link result-uboot
stat -c '%s bytes' result-uboot/u-boot-rockchip.bin  # about 10 MiB
```

Enter maskrom as in [Flash the eMMC (maskrom)](#flash-the-emmc-maskrom), then
load the loader and write only the bootloader region:

```shell
sudo rkdeveloptool ld
sudo rkdeveloptool db rkbin/rk3588_loader_*.bin
sudo rkdeveloptool cs 1          # 1 = eMMC, 2 = SD
sudo rkdeveloptool rfi           # confirm the storage and size
sudo rkdeveloptool wl 0x40 result-uboot/u-boot-rockchip.bin
```

`0x40` is 64 sectors (32 KiB). Do not use `wl 0`: it starts at LBA 0 and would
overwrite the partition table. `ul` is not needed here: `db` runs the loader
from RAM, and `wl 0x40` writes the complete TPL/SPL and U-Boot FIT.

Read the region back if you want to be sure, then reboot:

```shell
size=$(stat -c%s result-uboot/u-boot-rockchip.bin)
sectors=$(( (size + 511) / 512 ))
sudo rkdeveloptool rl 0x40 "$sectors" /tmp/uboot-readback.bin
cmp -n "$size" result-uboot/u-boot-rockchip.bin /tmp/uboot-readback.bin
sudo rkdeveloptool rd
```

The U-Boot version in the serial console banner shows whether the update took
effect.

Keep in mind:

- This still requires maskrom and physical access; the board is not running
  during the write. It preserves the installation, but it is not a remote
  update.
- Select the correct storage with `cs`. Updating the eMMC while an SD card is
  inserted can target the wrong device, and the board may still boot from the
  card. Remove the card when updating the eMMC.
- Keep the RK3588 loader and a known-good image at hand. The 5B has no SPI
  fallback, and a power loss during the write requires maskrom to recover.
- This only applies while the partition layout matches the image. Changing
  `sdImage.firmwarePartitionOffset`, partition sizes or anything else in the
  partition table still requires a full reflash.
- When updating nixpkgs, compare `pkgs/u-boot/defconfig` with the
  new upstream `orangepi-5-rk3588s_defconfig`. The eMMC SDHCI options are this
  repository's additions; a renamed option would silently disable eMMC boot.

If the maskrom button is hard to reach, the same bytes can be written from the
running board. The root filesystem is still untouched, but a crash mid-write
needs maskrom to recover:

```shell
nix build .#uboot --out-link result-uboot
findmnt -no SOURCE /             # e.g. /dev/mmcblk0p2 -> disk /dev/mmcblk0
lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
sudo dd if=result-uboot/u-boot-rockchip.bin of=/dev/mmcblk0 \
  bs=512 seek=64 conv=notrunc,fsync status=progress
```

Use the whole-disk device, not a partition and not `mmcblk0boot0`.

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
in your own flake. Use `lib.mkBoardFlake` for a complete native + cross flake,
`lib.mkSystem` with `nixosModules.{server,full}` for individual systems, or
import `nixosModules.server`/`nixosModules.full` directly. (The equivalent for
building this checkout directly is `hosts/orangepi5b/local.nix`; the exported
modules and helpers do not include it.)

```nix
{
  inputs = {
    orangepi5b-flake.url = "github:phaitonican/orangepi5b-flake";
    nixpkgs.follows = "orangepi5b-flake/nixpkgs";
  };

  outputs =
    { orangepi5b-flake, ... }:
    orangepi5b-flake.lib.mkBoardFlake {
      commonModules = [ ./hosts/my-board.nix ];
      variants = {
        server.module = orangepi5b-flake.nixosModules.server;
      };
    };
}
```

For a single custom configuration instead of the full native/cross matrix, call
`lib.mkSystem` directly (pass `buildSystem = orangepi5b-flake.lib.imageBuildSystem`
for an `x86_64` cross-compiled variant):

```nix
board = orangepi5b-flake.lib.mkSystem {
  module = orangepi5b-flake.nixosModules.server;
  extraModules = [ ./hosts/my-board.nix ];
};
```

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
  programs.nh.enable = true;
  environment.systemPackages = [ pkgs.bottom ];
}
```

Build or deploy with your own attribute names:

```shell
nix build .#server --out-link result

# Standard nixos-rebuild:
nixos-rebuild switch --flake .#orangepi5b-server --target-host root@my-board
sudo nixos-rebuild switch --flake .#orangepi5b-server   # on the board

# Or with Rust-based nh:
nh os switch . -H orangepi5b-server                    # on the board
```

To deploy remotely with automatic SSH-loss rollback using
[`deploy-rs`](https://github.com/serokell/deploy-rs), add `deploy-rs` as an
input in your derivative flake and expose a `deploy.nodes` entry (with
`remoteBuild = true` so the board builds natively from `cache.nixos.org`):

```nix
deploy.nodes.my-board = {
  hostname = "my-board";
  sshUser = "root";
  remoteBuild = true;
  profiles.system = {
    user = "root";
    path = deploy-rs.lib.${orangepi5b-flake.lib.hostSystem}.activate.nixos
      boardOutputs.nixosConfigurations.orangepi5b-server;
  };
};
```

Then deploy with:

```shell
deploy .#my-board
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

The bootloader timeout defaults to `3` seconds, so you can pick a previous
NixOS generation from the extlinux menu over the serial console or HDMI. If the
boot menu itself is unreachable, the reliable recovery is maskrom mode and
reflashing a known-good image. Reflashing resets `/var` and home directories,
so keep important data elsewhere.

U-Boot itself is only changed by a deliberate bootloader write (see
[Update only U-Boot](#update-only-u-boot)); a failed `nixos-rebuild` leaves the
bootloader intact.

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
