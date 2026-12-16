# NixOS on the Orange Pi 5B (RK3588S)

Two NixOS images for the Orange Pi 5B (RK3588S), usable on eMMC or SD card:

| Profile | Image build | Description |
| --- | --- | --- |
| **server** | `nix build .#server` | Headless server: eMMC/SD, Ethernet, USB-C/PD, RTC, serial + HDMI console, SSH, Wi-Fi/Bluetooth |
| **full** | `nix build .#full` | Adds HDMI acceleration, Mali-G610 GPU, NPU, video decode and `rkmon` |

The board runs `aarch64-linux`. Build an image on `x86_64-linux` (cross) or
`aarch64-linux` (native), flash it once, then update the board natively
(recommended) or from another machine.

Not supported by mainline yet: H.264/H.265 hardware encoding and the vendor
RKNN-Toolkit2/librknnrt stack.

## Contents

- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Update the board](#update-the-board)
- [Flake outputs](#flake-outputs)
- [Use this flake as board support](#use-this-flake-as-board-support)
- [Design notes](#design-notes)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## Requirements

- A Linux machine with Nix and flakes enabled (`x86_64-linux` or `aarch64-linux`).
- An Orange Pi 5B, plus either:
  - a USB-C data cable and access to the maskrom button (for flashing eMMC), or
  - a microSD card and reader (for booting from SD).
- A USB-TTL serial adapter (`ttyS2`, `1500000` baud) is strongly recommended.
  HDMI also works.

## Quick start

### 1. Personalize (optional)

Board-local settings (SSH keys, hostname, extra packages) live in
[hosts/orangepi5b/local.nix](hosts/orangepi5b/local.nix). It is imported by both
profiles and applies to both images and on-board rebuilds. Keep it git-tracked,
since flakes ignore untracked files.

The stock image logs in as `nixos` with password `nixos` (`root` has no usable
password: log in as `nixos` and use `sudo`). To enable SSH key login from the
first boot, uncomment the SSH key lines in `hosts/orangepi5b/local.nix` before
building (add a `root` key too if you plan to deploy remotely with
`--target-host root@...`). Once key login works, uncomment
`services.openssh.settings.PasswordAuthentication = false`.

### 2. Build the image

```shell
nix build .#server --out-link result-server
# or:
nix build .#full --out-link result-full
```

On `x86_64-linux` this cross-compiles; on `aarch64-linux` it builds natively.
The `.img` file is written to `result-server/sd-image/*.img` (or
`result-full/sd-image/*.img`). `nix develop` provides `rkdeveloptool` and
`nixfmt`.

### 3. Flash the image

#### Option A: eMMC (maskrom)

1. Enter `nix develop` for `rkdeveloptool`.
2. Power off the board, connect the USB-C port to your build machine, hold the
   maskrom button, and apply power. Verify maskrom mode:

   ```shell
   rkdeveloptool ld
   ```

3. Build the RK3588 loader (only needed once):

   ```shell
   git clone https://github.com/rockchip-linux/rkbin --depth 1
   cd rkbin
   ./tools/boot_merger RKBOOT/RK3588MINIALL.ini
   cd ..
   ```

4. Upload the loader and flash the image (swap `result-full` for
   `result-server` if flashing the server image):

   ```shell
   sudo rkdeveloptool db rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool ul rkbin/rk3588_loader_*.bin
   sudo rkdeveloptool wl 0 result-full/sd-image/*.img
   sudo rkdeveloptool rd
   ```

#### Option B: SD card

Find your card reader's whole-disk device with `lsblk` (it may be `/dev/sdX` or
`/dev/mmcblkX`), then write the image to that device (swap `result-server` for
`result-full` if flashing the full image):

```shell
sudo dd if=result-server/sd-image/*.img of=/dev/sdX bs=4M status=progress conv=fsync
```

U-Boot is included in the image. Do not leave a flashed SD card inserted next to
a flashed eMMC: both use the root label `NIXOS_SD`.

### 4. First boot

Connect the serial console (`ttyS2`, `1500000` baud) or HDMI, then power on.
The root partition grows to fill the disk automatically on first boot.

1. Log in as `nixos` / `nixos`.
2. Run `passwd` to change the password.
3. Connect to your network (Ethernet, or Wi-Fi with `nmtui` / `nmcli`).

If you added SSH keys in step 1, key-based SSH works immediately; otherwise add
them to `hosts/orangepi5b/local.nix` on the board and rebuild.

## Update the board

Update flake inputs first if needed (`flake.lock` pins `nixpkgs`, which also
selects the kernel and U-Boot):

```shell
nix flake update            # all inputs
nix flake update nixpkgs    # only nixpkgs
```

### Option A: build on the board (recommended)

Native builds hit `cache.nixos.org` directly. The board rebuilds from the flake
checkout on the board, so clone this repository (or your fork with your
`hosts/orangepi5b/local.nix`) there first; `git` is not in the image, so use
`nix shell nixpkgs#git -c git clone <url> ~/orangepi5b-flake` if needed. Then run
on the board:

```shell
cd ~/orangepi5b-flake
sudo nixos-rebuild switch --flake .#orangepi5b-server
# or .#orangepi5b-full
```

Or trigger the on-board build from another machine:

```shell
nixos-rebuild switch --flake .#orangepi5b-server \
  --target-host root@orangepi5b \
  --build-host root@orangepi5b
```

### Option B: build on another machine and push

This needs key-based root SSH login on the board (see
[Personalize](#1-personalize-optional)). Pick the configuration matching the
build machine's architecture (`-cross` for `x86_64-linux`, native for
`aarch64-linux`):

```shell
# From an x86_64-linux build machine:
nixos-rebuild switch --flake .#orangepi5b-server-cross \
  --target-host root@orangepi5b

# From an aarch64-linux build machine:
nixos-rebuild switch --flake .#orangepi5b-server \
  --target-host root@orangepi5b
```

Use `.#orangepi5b-full-cross` / `.#orangepi5b-full` for the full profile.

- On a non-NixOS build machine, prefix with `nix run nixpkgs#nixos-rebuild --`.
- For kernel or initrd updates, use `boot` instead of `switch` and reboot when
  convenient.
- Pass custom SSH flags via `NIX_SSHOPTS` (e.g.
  `export NIX_SSHOPTS="-p 2222 -i ~/.ssh/orangepi5b"`).

<details>
<summary>Using <code>nh</code> instead of <code>nixos-rebuild</code></summary>

[`nh`](https://github.com/nix-community/nh) provides cleaner build output and
package diffs:

```shell
# On the board from ~/orangepi5b-flake
# (or prefix with `nix run nixpkgs#nh --` if not installed):
nh os switch . -H orangepi5b-server

# Remote build on the board:
nh os switch . -H orangepi5b-server \
  --target-host root@orangepi5b --build-host root@orangepi5b

# Cross-build from x86_64-linux:
nh os switch . -H orangepi5b-server-cross --target-host root@orangepi5b
```

</details>

`deploy-rs` is not listed here because it requires a `deploy.nodes` output,
which this flake does not define; `nixos-rebuild` and `nh` work directly with
its `nixosConfigurations`. To use `deploy-rs`, add that output in a wrapper or
derivative flake (see the
[`deploy-rs` example](#use-this-flake-as-board-support)). The example uses
`remoteBuild = true` (build on the board, matching Option A); set
`remoteBuild = false` to build on the machine running `deploy`.

Delete old generations and free eMMC/SD space when needed. The store is
auto-optimised during builds, so a separate optimise pass is optional:

```shell
sudo nix-collect-garbage -d
# with nh (nh clean all --keep-since 14d --optimise)
```

`nixos-rebuild` updates the OS and boot entries, never the partition table or
U-Boot. To update U-Boot in place without reflashing, see
[docs/u-boot.md](docs/u-boot.md).

## Flake outputs

| Output | Purpose |
| --- | --- |
| `packages.<system>.{server,full}` | Flashable SD/eMMC image (cross on `x86_64-linux`, native on `aarch64-linux`) |
| `packages.<system>.uboot` | `u-boot-rockchip.bin` matching the images |
| `nixosConfigurations.orangepi5b-{server,full}` | Native `aarch64-linux` system configs (for on-board / `aarch64` builds) |
| `nixosConfigurations.orangepi5b-{server,full}-cross` | Cross `x86_64-linux -> aarch64-linux` system configs |
| `nixosModules.{default,common,server,full}` | Reusable board modules (without `hosts/orangepi5b/local.nix`; `default` is `server`) |
| `lib.{mkBoardFlake,mkSystem,hostSystem,imageBuildSystem}` | Helpers for derivative flakes |

## Use this flake as board support

Rather than editing this repo directly, you can consume it as an input and keep
your keys, hostname, and services in your own flake. `lib.mkBoardFlake` wires up
the full native + cross `nixosConfigurations`, images, `uboot`, formatter, and
`devShells` (without importing this repo's `hosts/orangepi5b/local.nix`):

```nix
{
  inputs = {
    orangepi5b-flake.url = "github:phaitonican/orangepi5b-flake";
    nixpkgs.follows = "orangepi5b-flake/nixpkgs";
  };

  outputs =
    { orangepi5b-flake, nixpkgs, ... }:
    let
      boardOutputs = orangepi5b-flake.lib.mkBoardFlake {
        commonModules = [ ./hosts/my-board.nix ];
        variants = {
          server.module = orangepi5b-flake.nixosModules.server;
          # Optional: also expose the full profile.
          # full.module = orangepi5b-flake.nixosModules.full;
        };
      };
    in
    boardOutputs;
}
```

Other board options are available if the defaults do not fit:
`orangepi5b.username` (default `nixos`), `orangepi5b.initialPassword` (default
`nixos`; set to `null` to create the account without a password), and
`orangepi5b.uboot` (override to boot a U-Boot package you build yourself).

Put your board settings in `hosts/my-board.nix`:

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

Build and deploy:

```shell
nix build .#server --out-link result-server

# On the board:
sudo nixos-rebuild switch --flake .#orangepi5b-server

# From another machine (build natively on the board):
nixos-rebuild switch --flake .#orangepi5b-server \
  --target-host root@my-board --build-host root@my-board
```

`lib.mkBoardFlake` produces the same output names and native/cross matrix as
this repo, so the on-board, remote-build and `nh` workflows in
[Update the board](#update-the-board) apply here too (just add
`--target-host root@my-board` where relevant).

Update board support (and `nixpkgs`, since it follows `orangepi5b-flake/nixpkgs`):

```shell
nix flake update orangepi5b-flake
```

<details>
<summary>Remote deploy with automatic rollback (<code>deploy-rs</code>)</summary>

Add `deploy-rs` as a flake input and merge a `deploy.nodes` block into
`boardOutputs` (`remoteBuild = true` builds natively on the board):

```nix
boardOutputs
// {
  deploy.nodes.my-board = {
    hostname = "my-board";
    sshUser = "root";
    remoteBuild = true;
    profiles.system = {
      user = "root";
      path =
        deploy-rs.lib.${orangepi5b-flake.lib.hostSystem}.activate.nixos
          boardOutputs.nixosConfigurations.orangepi5b-server;
    };
  };
}
```

Then run `deploy .#my-board`.

</details>

<details>
<summary>Alternative: single configuration (<code>lib.mkSystem</code> or direct module import)</summary>

Using `lib.mkSystem` (builds natively by default; add
`buildSystem = orangepi5b-flake.lib.imageBuildSystem;` for `x86_64`
cross-compilation):

```nix
nixosConfigurations.my-board = orangepi5b-flake.lib.mkSystem {
  module = orangepi5b-flake.nixosModules.server;
  extraModules = [ ./hosts/my-board.nix ];
};
```

Or import the self-contained module directly for a native-only config (this
requires `nixpkgs` in the flake's `outputs` arguments, as shown above):

```nix
nixosConfigurations.my-board = nixpkgs.lib.nixosSystem {
  modules = [
    orangepi5b-flake.nixosModules.server
    ./hosts/my-board.nix
  ];
};
```

</details>

## Design notes

### Hardware support and upstreaming

The AP6275P Wi-Fi/Bluetooth device-tree overlay
(`overlays/orangepi-5b-wifi-bt.dts`) is only needed because upstream does not
describe those nodes yet. The patch adding them was posted on 23 November 2026
([lore.kernel.org/linux-rockchip/20261123105358.640680-1-cenk.uluisik@googlemail.com](https://lore.kernel.org/linux-rockchip/20261123105358.640680-1-cenk.uluisik@googlemail.com/T/#u))
and is expected to be included in the next kernel release, Linux 7.5, which is
scheduled for around late February / early March 2027. Even after 7.5 is
released, it takes a while until nixpkgs updates its kernel to a version that
contains the patch, so the overlay will stay until then and can be removed once
the flake's kernel already includes the upstream nodes.

Testing status:

- **Wi-Fi:** tested and works.
- **GPU and HDMI:** tested once with another flake and worked, so they should
  work here too.
- **NPU and Bluetooth:** not tested yet, but they should theoretically work.

Where mature, stock-nixpkgs Rust implementations have first-class NixOS support
and preserve binary-cache hits and cross-compilation, this flake prefers them by
default (currently `sudo-rs` and `ntpd-rs`; disable them with
`lib.mkForce false` in your own module to get the stock services back).
Interactive CLI toolkits are left to `hosts/orangepi5b/local.nix` or derivative
flakes to keep the base images minimal. See [AGENTS.md](AGENTS.md) for the full
maintainer guidelines.

## Troubleshooting

### An update does not boot

The extlinux menu defaults to a `3`-second timeout, so you can pick a previous
NixOS generation over serial or HDMI. If the menu is unreachable, recover via
maskrom and reflash a known-good image (note: reflashing wipes `/var` and home
directories). A failed `nixos-rebuild` never touches U-Boot.

### SSH hangs or freezes over Wi-Fi

The image already disables Wi-Fi powersave
(`networking.networkmanager.wifi.powersave = false`) because brcmfmac's powersave
on the AP6275P drops frames and adds latency spikes that stall SSH sessions.

A separate issue is router-side QoS: OpenSSH tags interactive sessions with DSCP
EF, which some routers drop or stall over Wi-Fi. Confirm with:

```shell
ssh -o IPQoS=none nixos@orangepi5b uptime   # works
ssh -o IPQoS=ef   nixos@orangepi5b uptime   # hangs
```

Workaround in `~/.ssh/config` on the client:

```text
Host orangepi5b
    IPQoS none
    TCPKeepAlive yes
    ServerAliveInterval 15
    ServerAliveCountMax 3
```

The real fix is disabling WMM/QoS on the router or using Ethernet.

### Grow the root partition

Images resize partition 2 and ext4 automatically on first boot
(`boot.growPartition` and `fileSystems."/".autoResize`). If an older install is
still ~5 GiB, grow it online (no reboot needed):

```shell
root=$(findmnt -no SOURCE /)
disk=$(lsblk -npo PKNAME "$root")
sudo nix shell nixpkgs#cloud-utils nixpkgs#e2fsprogs -c bash -c \
  'growpart "$1" "${2##*[!0-9]}" || true; resize2fs "$2"' _ "$disk" "$root"
df -h /
```

## License

0BSD (BSD Zero Clause), see [LICENSE](LICENSE). It grants unrestricted use
without requiring attribution or retaining a copyright notice.

`pkgs/u-boot/defconfig` is derived from U-Boot and follows its GPL-2.0 terms.
