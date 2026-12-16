# AGENTS.md

Guidance for automated agents and humans working on this repository.

NixOS board support for the Orange Pi 5B (RK3588S): `server`/`full` profiles,
native `aarch64` and cross `x86_64 -> aarch64` configs, reusable
`lib`/`nixosModules`, SD/eMMC images, and a small U-Boot build.

## Goals

- Keep full hardware support (GPU/NPU/Wi-Fi/Bluetooth/eMMC) while minimizing
  local compilation, especially for on-board `nixos-rebuild`.
- Prefer stock nixpkgs packages/configs that hit the binary cache. Do not
  override a package just to reduce closure size, firmware size or build time.
- Custom builds are acceptable only when stock cannot provide required
  functionality or native/cross build paths need them; document the reason next
  to the override.

## Rust-first guideline

Prefer mature stock Rust implementations when they have first-class NixOS
support and preserve cache hits, cross-compilation, and runtime stability.

- Use `security.sudo-rs` and `services.ntpd-rs` defaults in `modules/common.nix`
  via `lib.mkDefault`.
- Keep stock non-Rust infrastructure where no reliable drop-in exists
  (OpenSSH, U-Boot, kernel, Mesa, NetworkManager, `rkmon`).
- Do not globally override `pkgs.coreutils` with `uutils`; that breaks cache hits
  and risks script incompatibilities.
- Keep the public flake minimal: interactive Rust CLIs (`bottom`, `ripgrep`,
  `fd`, `eza`, `bat`, `helix`, `nh`) belong in derivative flakes or
  `hosts/orangepi5b/local.nix`, not `modules/common.nix`.

### Intentionally custom pieces

| Piece | Why it is custom | What not to do |
| --- | --- | --- |
| `pkgs/u-boot.nix` + `pkgs/u-boot/defconfig` | Upstream U-Boot has a 5B device tree but no defconfig; nixpkgs' `ubootOrangePi5` provides the Rockchip blobs. | Do not pin a second U-Boot source/version; follow nixpkgs. Do not claim stock U-Boot boots eMMC unless verified. |
| `overlays/orangepi-5b-wifi-bt.dts` | Upstream lacks AP6275P Wi-Fi/Bluetooth nodes; the overlay keeps the kernel stock and only rebuilds the DTB. | Do not turn it into `boot.kernelPatches` (forces a kernel build). Preserve fragment order. |
| Vendor BCM43752 / BCM4362A2 firmware in `modules/common.nix` | Not shipped by `linux-firmware`. | Keep hashes and the pinned revision; it is a fetch, not a compile. |
| `rkmon` override in `modules/full.nix` | Cross builds only; upstream's static external link fails cross-compilation, while native builds use stock `pkgs.rkmon`. | Do not apply unconditionally or drop the conditional (breaks cross builds or loses cache hits). |

Mesa must stay stock (`pkgs.mesa`): it already includes the `panfrost`/`rocket`
Gallium drivers, `panfrost` Vulkan and Teflon. No size-motivated
`mesa.override`.

## Architecture invariants

- Target is `hostSystem = aarch64-linux`; optional cross builder is
  `imageBuildSystem = x86_64-linux`.
- Keep `nixosConfigurations.orangepi5b-<profile>` native and
  `orangepi5b-<profile>-cross` cross; `packages.<system>.<profile>` picks the
  matching build.
- `modules/common.nix` is shared by profiles, `lib.mkSystem`,
  `lib.mkBoardFlake`, and `nixosModules`; board options live in
  `modules/options.nix`.
- Prefer `lib.mkDefault`/`lib.mkOverride <priority>` for overridable defaults;
  use `lib.mkForce` only for intentional replacement.
- Configure board settings through `orangepi5b.*`, not `specialArgs` or extra
  `mkSystem` parameters.

## Repository layout

- `flake.nix`: inputs, systems, `lib`, `nixosModules`, packages, formatter, dev
  shell.
- `modules/common.nix`: shared config; `server.nix`/`full.nix`: profile
  differences only; `options.nix`: `orangepi5b.*` options.
- `pkgs/u-boot.nix`, `pkgs/u-boot/defconfig`: U-Boot package/defconfig;
  `overlays/`: device-tree overlays.
- `hosts/orangepi5b/local.nix`: personal settings imported only by this flake's
  `boardOutputs`; exported `lib`/`nixosModules` stay reusable.
- `docs/u-boot.md`: in-place U-Boot procedure; keep in sync with
  `sdImage.firmwarePartitionOffset`, the LBA 64 write offset and partition
  layout. `docs/troubleshooting.md`: SSH-over-Wi-Fi and legacy resize notes.
- `.github/workflows/`: `Check` (format, flake evaluation, U-Boot build) and
  scheduled `Image` (both profiles).
- `flake.lock` pins `nixpkgs` (also kernel/U-Boot); `README.md` documents
  user-facing behavior/workflows and must stay in sync.

## Working on changes

- Read the module and its comments first; comments explain deliberate
  workarounds. Keep modules small/reusable: shared behavior goes in
  `modules/common.nix` or a helper, profile files only hold differences.
- Match `nixfmt` formatting, naming and file structure; explain *why* in
  comments; factor shared native/cross logic; never commit `result*`, images or
  secrets; keep the README accurate.
- Format Nix files (CI checks with `-- --check`):

  ```shell
  nix fmt -- $(git ls-files '*.nix')
  nix fmt -- --check $(git ls-files '*.nix')
  ```

- Evaluate before building:

  ```shell
  nix flake check --all-systems --no-build
  ```

- When U-Boot is affected, build the cheapest real artifact first:

  ```shell
  nix build .#uboot --no-link
  ```

- For kernel/device-tree/image changes, build at least the affected image (the
  GitHub `Image` workflow also builds both profiles on a schedule):

  ```shell
  nix build .#server --no-link
  nix build .#full --no-link
  ```
