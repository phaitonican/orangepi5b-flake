{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Use nixpkgs' rkmon unchanged whenever the build runs on the target
  # platform (including the board itself), so it can come from the binary
  # cache. Its upstream ldflags force a static external link, which fails
  # when cross-compiling because the static aarch64 libc/pthread are not
  # available; only the x86_64 -> aarch64 build needs the internal linker.
  rkmon =
    if pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform then
      pkgs.rkmon
    else
      pkgs.rkmon.overrideAttrs (old: {
        env = (old.env or { }) // {
          CGO_ENABLED = "0";
        };
        ldflags = [
          "-s"
          "-w"
          "-X=main.Version=${old.version or "unknown"}"
          "-X=main.GitSHA=${old.src.rev or ""}"
        ];
      });
in
{
  # Full media/NPU profile:
  # - HDMI 2.1 + Mali-G610 (Panthor) GPU
  # - mainline 3-core NPU (rocket) + Mesa rocket/Teflon userspace
  # - VPU121/AV1 decode and RGA 2D acceleration
  # - GPU firmware and RK3588 monitoring tools

  boot.kernelModules = [
    "rocket" # 3-core NPU (mainline accel driver)
    "panthor" # Mali-G610 GPU
    "rockchipdrm" # VOP2 + HDMI QP display controller
    "hantro-vpu" # VPU121 (H.264/VP8) and AV1 decoder
    "rockchip-rga" # 2D raster/RGA accelerator
  ];

  hardware = {
    # Stock Mesa already builds the panfrost (Mali-G610) and rocket (NPU)
    # Gallium drivers, the panfrost Vulkan driver and Teflon. Keep nixpkgs'
    # package so the normal NixOS cache can provide it instead of compiling a
    # custom Mesa on the board.
    graphics.enable = lib.mkDefault true;
  };

  users.users.${config.orangepi5b.username}.extraGroups = [
    "video" # /dev/dri/card* (KMS/HDMI console)
    "render" # /dev/dri/renderD* (Panthor GPU)
    "audio" # HDMI/ES8388 audio devices
  ];

  environment.systemPackages = [
    rkmon # GPU/NPU/VPU/RGA/thermal monitor for RK3588
  ];

  # Merges with sd-image's "sd-card" tag and determines the image filename
  # (nixos-image-full-sd-card-...). Use lib.mkForce to replace the tags.
  system.nixos.tags = [ "full" ];
}
