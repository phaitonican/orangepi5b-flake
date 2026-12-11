# NixOS on the Orange Pi 5B (RK3588S)

Two NixOS images for the Orange Pi 5B, usable on SD or eMMC. The normal way to
run this board is:

1. build the image on an `x86_64-linux` machine (cross-compiled, no emulation);
2. write it to the board's eMMC via maskrom;
3. from then on, build updates on the PC and push them to the board over SSH.

The board itself runs `aarch64-linux`, but it never has to compile anything
during normal maintenance.

## The architecture in one minute

| | Build machine | Board |
| --- | --- | --- |
| Platform | `x86_64-linux` (normal PC) | `aarch64-linux` (RK3588S) |
| Job | compiles images and updates | runs the result |
| Flake attribute | `orangepi5b-<profile>-cross` | `orangepi5b-<profile>` |
| Image output | `nix build .#server` / `.#full` | — |

Every profile exists twice:

- **`orangepi5b-server` / `orangepi5b-full`** are native `aarch64-linux`
  configurations. Build these on the board or on another ARM machine.
- **`orangepi5b-server-cross` / `orangepi5b-full-cross`** are the same systems
  with `buildPlatform = x86_64-linux`. Build these on your PC.

The `packages` outputs select the right one automatically: on `x86_64-linux`,
`nix build .#server` uses the cross build; on the board, the same command uses
the native build.

**Do not mix them.** Building a `-cross` configuration on the board asks an ARM
machine to run an x86_64 toolchain, and building a native configuration on the
PC needs an aarch64 builder. Pair the attribute with the machine that does the
build:

| Build runs on | Use |
| --- | --- |
| x86_64 PC | `orangepi5b-<profile>-cross` |
| the board | `orangepi5b-<profile>` |
| another aarch64 machine | `orangepi5b-<profile>` |

## The workflow at a glance

```text
x86_64 PC ── nix build .#server ──▶ image ── rkdeveloptool ──▶ eMMC
     │                                                          │
     └──────── nixos-rebuild --target-host root@orangepi5b ─────┘
                 (build on the PC, copy, activate)
```

1. [Build the image](#step-1-build-the-image-on-the-pc) on the PC.
2. [Flash it to eMMC](#step-2-flash-the-emmc-maskrom).
3. [Boot and log in](#step-3-first-boot).
4. [Deploy updates from the PC](#step-4-update-from-the-pc).

## Before you start

You need:

- an `x86_64-linux` machine with Nix and flakes enabled;
- an Orange Pi 5B with eMMC;
- a USB-C data cable and access to the maskrom button for the first flash;
- a USB-TTL serial adapter (strongly recommended for the first boot and for
  recovery; the board uses `ttyS2` at `1500000` baud). HDMI also works.

Choose a profile:

| Output | Build | Description |
| --- | --- | --- |
| **server** | `nix build .#server` | Minimal headless server: no Mesa/GPU, no GPU/NPU/media modules, no `rkmon`; Wi-Fi/Bluetooth stack and full `linux-firmware` included |
| **full** | `nix build .#full` | Everything: HDMI + Mali-G610 (Panthor), 3-core NPU (Rocket/Teflon), VPU/AV1 decode, RGA, full `linux-firmware`, `rkmon` |

Both profiles share `hosts/orangepi5b/common.nix`; only the profile module
differs (`server.nix` or `full.nix`).

## Step 1: Build the image on the PC

```shell
cd /path/to/orangepi5b-flake

# Minimal headless server
nix build .#server --out-link result-server

# Full GPU/NPU/media image
nix build .#full --out-link result-full
```

On `x86_64-linux`, these commands select the cross-compiled configurations.
The images are written to:

```text
result-server/sd-image/nixos-image-sd-card-server-*.img
result-full/sd-image/nixos-image-full-sd-card-*.img
```

The first build compiles quite a few packages; later builds reuse the Nix
store. The `sd-image` name is a NixOS convention — the same `.img` is written
to eMMC in the next step.

Formatting and flashing tools are available in the dev shell:

```shell
nix develop
```

### Optional: personalize before flashing

The stock image creates a user `nixos` with password `nixos` and trusts no SSH
keys. If you want to deploy from the PC immediately after the first boot, add
your key (and optionally `trusted-users`) to the configuration before building
the image.

For example, in a local module:

```nix
{ config, ... }:
{
  networking.hostName = "orangepi5b";

  users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAA... you@example"
  ];
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAA... you@example"
  ];
}
```

If you are only experimenting with the stock flake, adding just the two
`users.users...` assignments inside `hosts/orangepi5b/common.nix` is enough.
For a long-lived setup, keep personal settings in your own flake instead; see
[Use this flake in your own configuration](#use-this-flake-in-your-own-configuration).

If you skip this step, you can set up key login after the first boot; see
[Step 3](#step-3-first-boot).

## Step 2: Flash the eMMC (maskrom)

This writes U-Boot, the boot menu and the root filesystem in one go, so it is
the cleanest option for a blank board. You need
[`rkdeveloptool`](https://github.com/rockchip-linux/rkdeveloptool), which is in
the dev shell.

```shell
cd /path/to/orangepi5b-flake
nix develop
```

1. Power off the board, connect the USB-C port to your PC, hold the maskrom
   button, then apply power.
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

4. Upload the loader and write the image (replace `result-full` with
   `result-server` if you built the server image):

   ```shell
   sudo rkdeveloptool db rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool ul rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool wl 0 result-full/sd-image/nixos-image-full-sd-card-*.img
   sudo rkdeveloptool rd
   ```

The board now boots from eMMC. The image grows the root partition to fill the
eMMC on first boot.

## Step 3: First boot

Connect the serial console (`ttyS2`, `1500000` baud) or an HDMI display, then
power on.

1. Log in as `nixos` with password `nixos`.
2. Run `passwd` and change the password.
3. Connect the board to your network (Ethernet is the most predictable; Wi-Fi
   also works through NetworkManager).

### Make SSH deployment work

Pick one of these, depending on how you want to deploy later:

**Deploy as root** — add a root SSH key:

```nix
users.users.root.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];
```

**Deploy as the unprivileged `nixos` user** — add a key for that user and let
the Nix daemon trust `wheel`:

```nix
users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA... you@example"
];

nix.settings.trusted-users = [ "@wheel" ];
```

If you added these before flashing, just confirm that `ssh` works. Otherwise,
put the flake source on the board (clone or copy this repository; the image does
not include it), then run this from the repository root:

```shell
sudo nixos-rebuild switch --flake .#orangepi5b-full
# server image: .#orangepi5b-server
```

That one build happens on the board, but after it succeeds all further updates
can come from the PC. Once key login works, set
`services.openssh.settings.PasswordAuthentication = false` and switch again.

The server image puts `nixos` in `wheel` and `networkmanager`; the full image
adds `video`, `render` and `audio`.

## Step 4: Update from the PC

This is the normal maintenance loop. On the PC, in the flake root:

```shell
nixos-rebuild switch --flake .#orangepi5b-server-cross \
  --target-host root@orangepi5b
```

Use `.#orangepi5b-full-cross` for the full image. `nixos-rebuild` builds the
system locally on the PC, copies the closure over SSH, and activates it on the
board. No compiler or cross toolchain runs on the board. On a non-NixOS build
machine, prefix the command with `nix run nixpkgs#nixos-rebuild --`.

For kernel or initrd changes, use `boot` instead of `switch` and reboot when
convenient; `switch` also works, but the running kernel stays in use until the
next reboot.

After editing the configuration, just run the same command again; there is no
separate install step.

### Deploy as the unprivileged user

If you added `nix.settings.trusted-users = [ "@wheel" ]` and a key for `nixos`:

```shell
nixos-rebuild switch --flake .#orangepi5b-server-cross \
  --target-host nixos@orangepi5b \
  --elevate sudo --ask-elevate-password
```

Current `nixos-rebuild` uses `--elevate sudo --ask-elevate-password`; older
versions spell this `--use-remote-sudo`.

### SSH options

Pass SSH options through `NIX_SSHOPTS`, for example:

```shell
export NIX_SSHOPTS="-p 2222 -i ~/.ssh/orangepi5b"
```

### What an update does not touch

`nixos-rebuild` updates the system closure and the extlinux entries in `/boot`.
It does **not** rewrite the partition table or U-Boot. U-Boot updates are
deliberate reflashes; see [U-Boot release](#u-boot-release).

## Other ways to install and deploy

The path above is the recommended one. The following options exist for testing,
fallbacks and special cases.

### Use an SD card instead of eMMC

The same image works from an SD card. This is useful for a first look or as a
rescue system:

```shell
sudo dd if=result-server/sd-image/nixos-image-sd-card-server-*.img \
  of=/dev/sdX bs=4M status=progress conv=fsync
```

Use `result-full/...` for the full image. The U-Boot image is already written
into the gap before the first partition, so you only write the `.img`.

For the real system, eMMC is faster and more reliable. For a blank board,
maskrom flashing to eMMC is simpler than bootstrapping from SD.

> Keep in mind that the image uses the root label `NIXOS_SD`. If you leave an
> identical SD card inserted next to the eMMC, the label is ambiguous; only
> use an SD rescue image with a different label, or use maskrom to recover.

### Build on the board

If you have no x86_64 machine, or a package does not cross-compile, let the
board build its native configuration. From the PC:

```shell
nixos-rebuild switch --flake .#orangepi5b-full \
  --target-host root@orangepi5b \
  --build-host root@orangepi5b
```

Or log in to the board, enter the flake directory, and run it there (clone or
copy the flake to the board first):

```shell
sudo nixos-rebuild switch --flake .#orangepi5b-full
# or
sudo nixos-rebuild switch --flake .#orangepi5b-server
```

This avoids the cross toolchain and the `trusted-users` requirement, but the
RK3588 does the work (unchanged store paths are still reused). Expect kernel
and Mesa builds to be much slower than on the PC.

### Build on another aarch64 machine

On an `aarch64-linux` builder, the plain `orangepi5b-<profile>` configurations
are native. Build or deploy them the same way as on the board:

```shell
nixos-rebuild switch --flake .#orangepi5b-full \
  --target-host root@orangepi5b
```

## Use this flake in your own configuration

For a long-lived setup, keep this repository as board support and consume it
from a private flake that contains your keys, hostname and packages. Use
`lib.mkSystem` with the profiles in `lib.profiles`, or use the self-contained
`nixosModules.server`/`nixosModules.full` directly.

```nix
{
  inputs = {
    orangepi5b-flake.url = "github:phaitonican/orangepi5b-flake";
    nixpkgs.follows = "orangepi5b-flake/nixpkgs";
  };

  outputs =
    { orangepi5b-flake, ... }:
    let
      mkBoard =
        {
          profile,
          buildSystem ? orangepi5b-flake.lib.hostSystem,
          username ? "admin",
          initialPassword ? "change-me",
          extraModules ? [ ],
          extraSpecialArgs ? { },
        }:
        orangepi5b-flake.lib.mkSystem {
          inherit
            profile
            buildSystem
            username
            initialPassword
            extraModules
            extraSpecialArgs
            ;
        };

      board = mkBoard {
        profile = orangepi5b-flake.lib.profiles.server;
        extraModules = [ ./hosts/my-board.nix ];
      };
      boardCross = mkBoard {
        profile = orangepi5b-flake.lib.profiles.server;
        buildSystem = orangepi5b-flake.lib.imageBuildSystem;
        extraModules = [ ./hosts/my-board.nix ];
      };
    in
    {
      nixosConfigurations = {
        my-board = board;
        my-board-cross = boardCross;
      };

      packages.x86_64-linux.image = boardCross.config.system.build.sdImage;
    };
}
```

`lib.mkSystem` includes `common.nix`, the platform settings and the matching
U-Boot build. It appends `extraModules` after the profile, so the kernel,
Wi-Fi/Bluetooth patch, SD-image assembly and common services stay in sync
automatically. Board defaults are set with `lib.mkDefault`, so ordinary
definitions in your own modules override them. `username` and `initialPassword`
are board options (`orangepi5b.username`/`orangepi5b.initialPassword`), so they
can also be set from `extraModules`. Modules should read those options; the old
`username`/`initialPassword`/`uboot` special arguments are no longer provided.

Put your board-specific overrides in `hosts/my-board.nix`:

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

Build or switch with your own names:

```shell
# Cross-compiled image on x86_64
nix build .#image --out-link result

# Native switch on the board
sudo nixos-rebuild switch --flake .#my-board

# Cross-build on x86_64 and push over SSH
nixos-rebuild switch --flake .#my-board-cross --target-host root@my-board
```

If you only need a native configuration, the self-contained
`nixosModules.server`/`nixosModules.full` can be imported directly; they
default the platform to `aarch64-linux`:

```nix
nixosConfigurations.my-board = nixpkgs.lib.nixosSystem {
  modules = [
    orangepi5b-flake.nixosModules.server
    ./hosts/my-board.nix
  ];
};
```

`nixosModules.common` is the shared board module without a profile;
`lib.profiles` only contains `server` and `full`. Start from `server` or `full`
unless you are composing your own profile.

Use `extraSpecialArgs` for values your own modules consume, for example a
public domain:

```nix
extraSpecialArgs = {
  publicDomain = "my-board.example.net";
};
```

### Update the flake input

If this flake is an input of your own configuration, update it there:

```shell
nix flake update orangepi5b-flake
```

Because `nixpkgs` usually follows `orangepi5b-flake/nixpkgs`, this also moves
your flake to the nixpkgs revision pinned here. Commit the resulting
`flake.lock`, rebuild the image if you need a new install medium, and deploy to
the board as in [Step 4](#step-4-update-from-the-pc).

## Updating

Everything the board boots is pinned, so updates are deliberate. `flake.lock`
pins nixpkgs; the U-Boot release and the vendor Wi-Fi/Bluetooth firmware are
pinned in the source tree.

### nixpkgs, kernel and linux-firmware

The kernel is `pkgs.linuxPackages_latest` from nixpkgs, so updating the
`nixpkgs` input also updates the kernel, Mesa and `linux-firmware`:

```shell
# Update every input
nix flake update

# Or update only nixpkgs
nix flake update nixpkgs
```

Review the lock-file change and rebuild both images:

```shell
git diff flake.lock
nix build .#server --out-link result-server
nix build .#full --out-link result-full
```

Then deploy the updated lock file with the matching cross configuration:

```shell
nixos-rebuild switch --flake .#orangepi5b-full-cross \
  --target-host root@orangepi5b
```

A kernel bump can change the context of the Wi-Fi/Bluetooth device-tree patch
in `hosts/orangepi5b/patches/`. If it no longer applies, refresh it against the
new kernel source and rebuild.

### U-Boot release

The U-Boot `version` and source `hash` are pinned in
`hosts/orangepi5b/u-boot.nix`. Bump `version`, then build; a stale hash makes
the build fail with the correct one, which you can copy in:

```shell
nix build .#uboot
```

If the new release needs different options, regenerate the defconfig with `make
savedefconfig` in a U-Boot tree and copy the result over
`hosts/orangepi5b/u-boot/defconfig`.

**U-Boot is not updated by `nixos-rebuild`.** It lives in the gap before the
first partition (sector 64), outside the filesystems that NixOS manages. The
simple and safe way to deploy a new U-Boot is to rebuild the image and reflash
eMMC via [maskrom](#step-2-flash-the-emmc-maskrom). For an in-place update,
boot a rescue system and write the new `u-boot-rockchip.bin` to sector 64 of
the eMMC (`bs=512 seek=64`); a mistake there can make the board unbootable, so
prefer a full reflash unless you have a recovery path.

### Vendor Wi-Fi/Bluetooth firmware

`linux-firmware` still does not ship the BCM43752 files, so they are fetched
from a pinned `orangepi-xunlong/firmware` revision in
`hosts/orangepi5b/common.nix`:

```nix
firmwareRevision = "dc163b0...";
firmwareFiles = {
  "brcmfmac43752-pcie.bin" = "sha256-...";
  # ...
};
```

Change `firmwareRevision`, then rebuild (`nix build .#server` or `.#full`). For
each file whose contents changed, Nix reports the expected and actual hash;
replace the corresponding entry in `firmwareFiles` with the new `sha256-...`
value.

## Troubleshooting and recovery

### If an update does not boot

The configuration keeps the last five generations in `/boot`, but the
bootloader timeout is `0`, so the default entry boots immediately. Keep a
USB-TTL serial adapter and a known-good `.img` around.

The reliable recovery path is to put the board back into maskrom mode and
reflash eMMC with a known-good image. Reflashing resets `/var` and home
directories, so keep data you care about outside the board or back it up.

U-Boot itself is only changed by a deliberate reflash; a normal
`nixos-rebuild` failure leaves the bootloader intact.

### SSH hangs or freezes over Wi-Fi

Symptom: `ssh` to the board hangs at `Connecting to ...` and times out, or an
established session freezes, while `ping`, DNS and other traffic keep
working. Other clients (phones, `nc`, `ping`) connect fine.

The board is a Wi-Fi client, and OpenSSH marks interactive sessions with
DSCP EF by default (`IPQoS ef`). Some routers drop or stall frames in
certain DSCP classes on the way to a Wi-Fi client — this was observed with a
Telekom Speedport router (`*.speedport.ip`), where `cs1`, `af11`, `af21` and
`ef` timed out but `cs0` worked. The marking comes from the SSH client, not
from the board, so any unmodified OpenSSH client on the same network is
affected, while apps that do not set DSCP (e.g. phone SSH clients) are not.

To confirm, compare a connection with and without the marking:

```shell
ssh -o IPQoS=none nixos@orangepi5b uptime   # works
ssh -o IPQoS=ef   nixos@orangepi5b uptime   # hangs
```

Workaround on the client in `~/.ssh/config`. `IPQoS none` avoids the broken
queue; the keepalives make a stalled connection fail after ~45 s instead of
hanging forever:

```text
Host orangepi5b
    IPQoS none
    TCPKeepAlive yes
    ServerAliveInterval 15
    ServerAliveCountMax 3
```

The actual fix is on the router (disable WMM/QoS, or update its firmware) or
on the link (connect the board over Ethernet). The
`networking.networkmanager.wifi.powersave = false` setting in `common.nix`
also helps, because brcmfmac's power save is what makes the Wi-Fi frame loss
visible. After a rebuild, check with `ssh -o IPQoS=ef` whether the
workaround is still needed.

### Grow the root partition

The `.img` is sized to its contents (roughly 5 GiB), not to the SD card or
eMMC. The configuration in `hosts/orangepi5b/common.nix` grows partition 2
and the ext4 filesystem to the full device on boot:

```nix
boot.growPartition = true;
fileSystems."/".autoResize = true;
```

Both steps run on every boot and are no-ops once the partition fills the disk.

Older images used `sdImage.expandOnBoot`, whose one-shot
`expand-root-partition.service` only ran while `/nix-path-registration`
existed. If such an image is still at ~5 GiB after the first boot, grow it
manually from the running system:

```shell
root=$(findmnt -no SOURCE /)
disk=$(lsblk -npo PKNAME "$root")
sudo nix shell nixpkgs#cloud-utils nixpkgs#e2fsprogs -c bash -c \
  'growpart "$1" "${2##*[!0-9]}" || true; resize2fs "$2"' _ "$disk" "$root"
df -h /
```

`growpart` resizes the partition online and `resize2fs` grows the mounted
ext4, so no reboot is needed. Partition 1 (`BOOT`, 16 MiB) is left alone.

## Features

The module files under `hosts/orangepi5b/` are the source of truth; the lists
below summarize their effects.

### Board support (both images)

- Latest mainline kernel and the `rk3588s-orangepi-5b` device tree.
- eMMC/SD, gigabit Ethernet, USB-C/PD, RTC, PWM fan/LEDs and the ES8388
  analog audio codec.
- Serial console on `ttyS2` at `1500000` baud, plus an HDMI text console.
- SSH and NetworkManager.

### Wi-Fi and Bluetooth (both images)

The BCM43752/AP6275P enumerates over PCIe on the latest kernel, but the
upstream device tree does not describe it yet. The patch in
`hosts/orangepi5b/patches/` adds:

- the Wi-Fi node on PCIe;
- the Bluetooth node on UART9 with hardware flow control.

It is applied via `boot.kernelPatches`, so the kernel's DTB includes both
nodes.

`linux-firmware` does not ship the module's firmware yet, so the vendor files
are pinned from `orangepi-xunlong/firmware`:

- `brcmfmac43752-pcie.bin`
- `brcmfmac43752-pcie.txt`
- `brcmfmac43752-pcie.clm_blob`
- `BCM4362A2.hcd` (Bluetooth)

The rest of the stack is enabled as well:

- `networking.networkmanager.enable` + `wpa_supplicant`
- `hardware.bluetooth.enable` + BlueZ
- the `brcmfmac`, `brcmutil`, `bluetooth`, `hci_uart` and `btbcm` modules
- full `linux-firmware` (Broadcom/Cypress, Mali, etc.)
- the wireless regulatory database
- Wi-Fi power save disabled (`wifi.powersave = false`), since brcmfmac's power
  save drops frames and stalls TCP sessions (see
  [SSH hangs or freezes over Wi-Fi](#ssh-hangs-or-freezes-over-wi-fi))

`nmcli` and `bluetoothctl` are therefore available. After rebuilding,
`brcmfmac` should load the 43752 firmware instead of failing with `-2
(ENOENT)`. If Bluetooth does not attach, check whether the UART/hci side is
described by the kernel/DT.

### Full image

- **HDMI output** via `rockchipdrm` and the in-kernel `dw-hdmi-qp` driver,
  with a text console on `tty1` and Mesa/Panthor GPU acceleration.
- **Mali-G610 GPU** via Panthor, using the CSF firmware from the full
  `linux-firmware` package.
- **3-core NPU** via the mainline `rocket` DRM-accel driver. The 5B device
  tree enables all three cores; Mesa's `rocket` Gallium driver and Teflon
  delegate are included. The node is `/dev/accel/accel0`.
- **Video decode / 2D acceleration**: the `hantro-vpu` (VPU121 H.264/VP8 and
  the AV1 decoder) and `rockchip-rga` kernel modules are loaded. The 8K
  `rkvdec` block is not described by the current mainline device tree yet.
- **`rkmon`**, a GPU/NPU/VPU/RGA/thermal monitor for RK3588.

The full profile overrides Mesa to build only `panfrost` (GPU) and `rocket`
(NPU), so the full Mesa driver set and software rasterisers are not dragged
in (Mesa still links `libLLVM`). If Panfrost ever fails to probe, add
`"llvmpipe"` to `galliumDrivers` in `hosts/orangepi5b/full.nix` as a fallback.

After booting the full image, check the devices with:

```shell
ls -l /dev/dri/ /dev/accel/
dmesg | grep -Ei 'rocket|panthor|hdmi'
rkmon
```

For direct C/C++ NPU work, the out-of-tree
[`rocket-userspace`](https://github.com/gregordinary/rocket-userspace)
(`librocketnpu`) targets the same mainline `rocket` UAPI.

### Server image

The server profile keeps the common board support (eMMC/SD, gigabit Ethernet,
USB-C/PD, RTC, serial + HDMI text console, SSH, Wi-Fi/Bluetooth stack, etc.)
but disables:

- Mesa and `hardware.graphics`;
- `panthor`, `rocket`, `hantro-vpu` and `rockchip-rga` module loading;
- `rkmon` and the `video`/`render`/`audio` group memberships.

Otherwise the configuration stays close to a stock NixOS installation:
documentation, default packages, journald limits, swap and Nix GC are left at
their NixOS defaults. Only board support (kernel, initramfs, device tree, CPU
governor, firmware and U-Boot), the `nixos` user, SSH, the Nix flakes/command
settings and Wi-Fi power save (see
[SSH hangs or freezes over Wi-Fi](#ssh-hangs-or-freezes-over-wi-fi)) are set
explicitly.

### Not supported by mainline yet

- H.264/H.265 hardware *encoding*.
- The vendor RKNN-Toolkit2/librknnrt stack, which expects the vendor `rknpu`
  kernel driver rather than mainline `rocket`.

## U-Boot

U-Boot is built from the upstream release pinned in
`hosts/orangepi5b/u-boot.nix` (currently v2026.10) for `aarch64`: natively on
the board and cross-compiled on x86_64. The result is the combined
`u-boot-rockchip.bin` image (idbloader + U-Boot FIT), written at sector 64
(32 KiB). The image keeps a 32 MiB gap before the first partition
(`firmwarePartitionOffset`) for it. `nix build .#uboot` builds just U-Boot.

Upstream has a device tree for the 5B but no defconfig, so
`hosts/orangepi5b/u-boot/defconfig` is installed into the source tree before
configuring. It is the upstream Orange Pi 5 defconfig plus:

- `CONFIG_DEFAULT_DEVICE_TREE` / `CONFIG_DEFAULT_FDT_FILE` pointing at
  `rockchip/rk3588s-orangepi-5b`;
- the RK3588 eMMC controller (`CONFIG_MMC_SDHCI*`), which the 5B needs but
  the Orange Pi 5 (SD only) does not;
- no `CONFIG_ROCKCHIP_SPI_IMAGE`, because the 5B has no SPI NOR flash.

The device tree is taken from the kernel source tree mirrored in U-Boot
(`dts/upstream/`); the generic `rk3588s-u-boot.dtsi` is applied automatically
and already includes `&sdhci` in the SPL boot order, so eMMC boot works.

To update U-Boot, bump `version` and `hash` in
`hosts/orangepi5b/u-boot.nix`; see [U-Boot release](#u-boot-release) under
[Updating](#updating) for the defconfig and deployment details.

## Repository layout

| File | Purpose |
| --- | --- |
| `flake.nix` | Inputs, native and cross configurations, `lib.profiles`/`lib.mkSystem`, `nixosModules`, formatter and dev shell |
| `hosts/orangepi5b/options.nix` | `orangepi5b.username`, `orangepi5b.initialPassword` and `orangepi5b.uboot` options |
| `hosts/orangepi5b/defaults.nix` | Default username and initial password shared by `flake.nix` and `options.nix` |
| `hosts/orangepi5b/mk-uboot.nix` | Selects the native or cross package set used to build U-Boot |
| `hosts/orangepi5b/common.nix` | Shared kernel, boot, storage, users, services, SD-image assembly |
| `hosts/orangepi5b/server.nix` | Minimal server profile |
| `hosts/orangepi5b/full.nix` | GPU/NPU/media profile |
| `hosts/orangepi5b/u-boot.nix` | U-Boot built from upstream, with the 5B defconfig |
| `hosts/orangepi5b/u-boot/defconfig` | U-Boot config for the 5B (upstream has none) |
| `hosts/orangepi5b/patches/` | Kernel patches applied via `boot.kernelPatches` (5B Wi-Fi/Bluetooth DT) |

## License

MIT, see [LICENSE](LICENSE).
