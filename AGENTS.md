# AGENTS.md

Guidance for automated agents and humans working on this repository.

## What this repository is

NixOS board support for the Orange Pi 5B (RK3588S). It provides two profiles
(`server`, `full`), native `aarch64-linux` and cross `x86_64-linux -> aarch64`
configurations, reusable `lib`/`nixosModules` outputs, SD/eMMC images and a
small U-Boot build.

## Primary goal

Keep full hardware functionality while minimizing what has to be compiled,
especially when `nixos-rebuild` runs on the board itself.

- Prefer stock nixpkgs packages and configurations that the NixOS binary cache
  already provides.
- Do not override a package merely to reduce closure size, firmware size or
  build time if the stock package provides the same functionality. Cache hits
  beat small local builds.
- A custom package/build is acceptable only when stock cannot provide the
  required functionality, or when it is needed to make the supported build
  paths work (for example native and cross builds). Document the reason next
  to the override.
- Keep all existing functionality. Do not drop GPU/NPU/Wi-Fi/Bluetooth/eMMC
  support to make a build cheaper.

## Rust-first guideline

Prefer mature, stock-nixpkgs Rust implementations over C/Go/Python equivalents
when they have first-class NixOS support and preserve binary-cache hits,
`x86_64-linux -> aarch64-linux` cross-compilation, and hardware/runtime
stability.

- **Use Rust defaults in `modules/common.nix`** (with `lib.mkDefault`) for
  well-supported system services such as `security.sudo-rs` (replacing `sudo`)
  and `services.ntpd-rs` (replacing `systemd-timesyncd`).
- **Keep stock non-Rust infrastructure** when no drop-in, NixOS-supported Rust
  equivalent exists or when replacing it would hurt reliability or cacheability
  (for example OpenSSH, U-Boot, the mainline kernel, Mesa, NetworkManager, and
  `rkmon`).
- **Do not globally override `pkgs.coreutils`** with `uutils`; that invalidates
  NixOS binary-cache hits across the closure and risks script incompatibilities.
- **Keep this public flake minimal**: put interactive Rust CLI toolkits (such
  as `bottom`, `ripgrep`, `fd`, `eza`, `bat`, `helix`, `nh`) in derivative
  flakes or `hosts/orangepi5b/local.nix` rather than `modules/common.nix`.

### Current intentionally custom pieces

| Piece | Why it is custom | What not to do |
| --- | --- | --- |
| `pkgs/u-boot.nix` + `pkgs/u-boot/defconfig` | Upstream U-Boot has a 5B device tree but no defconfig. nixpkgs' `ubootOrangePi5` supplies the Rockchip blobs; only the defconfig and artifact list differ. | Do not pin a second U-Boot source/version in this repo. Follow nixpkgs. Do not claim a stock U-Boot package boots eMMC on the 5B unless it actually does. |
| `overlays/orangepi-5b-wifi-bt.dts` | Upstream does not describe the AP6275P Wi-Fi/Bluetooth nodes yet. The overlay keeps the kernel package stock and only rebuilds the DTB. | Do not turn this back into `boot.kernelPatches`; that forces a local kernel build. Preserve fragment order (later fragments reference labels from earlier ones). |
| Vendor BCM43752 / BCM4362A2 firmware in `modules/common.nix` | `linux-firmware` still does not ship these files. | Keep hashes and the pinned vendor revision. This is a fetch, not a compile. |
| `rkmon` override in `modules/full.nix` | Only used for cross builds (e.g. `x86_64 -> aarch64`); upstream's static external link fails cross-compilation. Native builds use stock `pkgs.rkmon`. | Do not apply the override unconditionally or drop the conditional; that either breaks cross builds or prevents cache hits on the board. |

Mesa must stay stock (`pkgs.mesa`). Its default build already contains the
`panfrost` and `rocket` Gallium drivers, the `panfrost` Vulkan driver and
Teflon. Do not add a driver-restricting `mesa.override` for size reasons.

## Architecture invariants

- `hostSystem = aarch64-linux` is the board/target. `imageBuildSystem =
  x86_64-linux` is the optional cross build machine.
- `nixosConfigurations` must stay native for `orangepi5b-<profile>` and cross
  for `orangepi5b-<profile>-cross`.
- `packages.<system>.<profile>` selects the matching build for the machine
  running the build.
- `modules/common.nix` is shared by both profiles, `lib.mkSystem`,
  `lib.mkBoardFlake`, and the `nixosModules` outputs. Board options
  (`orangepi5b.*`) live in `modules/options.nix`.
- Prefer `lib.mkDefault` or an explicit `lib.mkOverride <priority>` so
  derivative flakes can override board defaults. Use `lib.mkForce` only when
  replacement, not a default, is intended.
- Configure board settings through the `orangepi5b.*` options rather than
  `specialArgs` or extra `mkSystem` parameters.

## Repository layout

- `flake.nix`: inputs, native/cross systems, `lib` (`mkSystem`,
  `mkBoardFlake`), `nixosModules`, packages, formatter and dev shell.
- `modules/common.nix`: shared kernel/boot/storage/firmware/user/service/image
  configuration.
- `modules/server.nix`, `modules/full.nix`: only profile differences.
- `modules/options.nix`: board options and defaults (`orangepi5b.*`).
- `pkgs/u-boot.nix`, `pkgs/u-boot/defconfig`: Orange Pi 5B U-Boot package and
  defconfig.
- `overlays/`: device-tree overlays.
- `hosts/orangepi5b/local.nix`: personal settings for this checkout (SSH keys,
  hostname, packages). Imported only by this flake's own `boardOutputs`, so
  the images and `nixosConfigurations` use it while the exported
  `lib`/`nixosModules` outputs stay reusable board support.
- `docs/u-boot.md`: in-place U-Boot update procedure. Keep it in sync with
  `sdImage.firmwarePartitionOffset`, the LBA 64 write offset and the partition
  layout.
- `.github/workflows/`: `Check` (format check, flake evaluation, U-Boot build)
  and scheduled `Image` (both profiles) workflows.
- `flake.lock`: pins `nixpkgs`, which also selects the kernel and U-Boot.
- `README.md`: user-facing behavior and workflows. Keep it in sync with code.

## Working on changes

1. Read the relevant module and its comments before editing. Comments often
   explain a deliberate workaround.
2. Keep modules small and reusable. Put shared behavior in `modules/common.nix`
   or a helper; keep profile files limited to what actually differs.
3. Preserve existing comment quality. When changing a workaround, update or
   remove its comment instead of leaving stale history.
4. Format Nix files (CI checks the same files with `-- --check`):

   ```shell
   nix fmt -- $(git ls-files '*.nix')
   nix fmt -- --check $(git ls-files '*.nix')
   ```

5. Evaluate before building:

   ```shell
   nix flake check --all-systems --no-build
   ```

6. Build the cheapest real artifact first when U-Boot is affected:

   ```shell
   nix build .#uboot --no-link
   ```

7. For kernel/device-tree/image changes, build at least the affected image:

   ```shell
   nix build .#server --no-link
   nix build .#full --no-link
   ```

   The GitHub `Image` workflow also builds both images on a schedule.

## Style and review expectations

- Match the existing Nix formatting (`nixfmt`), naming and file structure.
- Prefer clear, complete sentences in comments; explain *why*, not just *what*.
- Avoid unnecessary duplication. If native and cross paths share logic, factor
  it into `flake.nix` or `modules/common.nix`.
- Do not commit generated `result*` links, images or local secrets.
- Keep the README accurate when changing defaults, build sources, update
  procedures or supported features.
