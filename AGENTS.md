# AGENTS.md

Guidance for automated agents and humans working on this repository.

## What this repository is

NixOS board support for the Orange Pi 5B (RK3588S). It provides two profiles
(`server`, `full`), native `aarch64-linux` and cross `x86_64-linux -> aarch64`
configurations, reusable `lib`/`nixosModules` outputs, an SD/eMMC image and a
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

### Current intentionally custom pieces

| Piece | Why it is custom | What not to do |
| --- | --- | --- |
| `hosts/orangepi5b/u-boot.nix` + `u-boot/defconfig` | Upstream U-Boot has a 5B device tree but no defconfig. nixpkgs' `ubootOrangePi5` supplies the Rockchip blobs; only the defconfig and artifact list differ. | Do not pin a second U-Boot source/version in this repo. Follow nixpkgs. Do not claim a stock U-Boot package boots eMMC on the 5B unless it actually does. |
| `hosts/orangepi5b/overlays/orangepi-5b-wifi-bt.dts` | Upstream does not describe the AP6275P Wi-Fi/Bluetooth nodes yet. The overlay keeps the kernel package stock and only rebuilds the DTB. | Do not turn this back into `boot.kernelPatches`; that forces a local kernel build. Preserve fragment order (later fragments reference labels from earlier ones). |
| Vendor BCM43752 / BCM4362A2 firmware in `common.nix` | `linux-firmware` still does not ship these files. | Keep hashes and the pinned vendor revision. This is a fetch, not a compile. |
| `rkmon` override in `full.nix` | Only used for `x86_64 -> aarch64`; upstream's static external link fails cross-compilation. Native builds use stock `pkgs.rkmon`. | Do not apply the override unconditionally or drop the conditional; that either breaks cross builds or prevents cache hits on the board. |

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
- `common.nix` is shared by both profiles, `lib.mkSystem`, and the
  `nixosModules` outputs. Board options (`orangepi5b.*`) live in `options.nix`;
  defaults shared with `flake.nix` live in `defaults.nix`.
- Prefer `lib.mkDefault` or an explicit `lib.mkOverride <priority>` so
  derivative flakes can override board defaults. Use `lib.mkForce` only when
  replacement, not a default, is intended.
- Do not reintroduce removed `username`/`initialPassword`/`uboot` special
  arguments; use the `orangepi5b.*` options.

## Repository layout

- `flake.nix`: inputs, native/cross systems, `lib`, `nixosModules`, packages,
  formatter and dev shell.
- `hosts/orangepi5b/common.nix`: shared kernel/boot/storage/firmware/user/
  service/image configuration.
- `hosts/orangepi5b/server.nix`, `full.nix`: only profile differences.
- `hosts/orangepi5b/options.nix`, `defaults.nix`: board options and defaults.
- `hosts/orangepi5b/local.nix`: personal settings for this checkout (SSH keys,
  hostname, packages). Imported only by `configsFor`, so the images and
  `nixosConfigurations` use it while the exported `lib`/`nixosModules` outputs
  stay reusable board support.
- `hosts/orangepi5b/mk-uboot.nix`, `u-boot.nix`, `u-boot/defconfig`: U-Boot
  package-set selection, board package and defconfig.
- `hosts/orangepi5b/overlays/`: device-tree overlays.
- `README.md`: user-facing behavior and workflows. Keep it in sync with code.

## Working on changes

1. Read the relevant module and its comments before editing. Comments often
   explain a deliberate workaround.
2. Keep modules small and reusable. Put shared behavior in `common.nix` or a
   helper; keep profile files limited to what actually differs.
3. Preserve existing comment quality. When changing a workaround, update or
   remove its comment instead of leaving stale history.
4. Format Nix files:

   ```shell
   nix fmt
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
  it into `flake.nix`, `mk-uboot.nix` or `common.nix`.
- Do not commit generated `result*` links, images or local secrets.
- Keep the README accurate when changing defaults, build sources, update
  procedures or supported features.
