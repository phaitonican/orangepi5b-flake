{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  # U-Boot built from nixpkgs' U-Boot tree via `pkgs/u-boot.nix`. The combined
  # u-boot-rockchip.bin contains the idbloader and the U-Boot FIT and is
  # written at sector 64 (32 KiB), which is why the first partition starts at
  # 32 MiB.
  u-boot = "${config.orangepi5b.uboot}/u-boot-rockchip.bin";

  # BCM43752/AP6275P firmware. linux-firmware still does not ship these, so
  # take the vendor files pinned to a specific orangepi-xunlong/firmware
  # revision. This provides the missing brcmfmac43752-pcie.* and the
  # BCM4362A2 Bluetooth patch file.
  firmwareRevision = "dc163b0ed2e0272d9ee31977a0e0a04884f0ae61";
  firmwareFiles = {
    "brcmfmac43752-pcie.bin" = "sha256-ai2+AeciId77qRpS4Vh2jZc6PIXKLYgckkN541rTayM=";
    "brcmfmac43752-pcie.txt" = "sha256-tHgPe4alaA2+SWgV2+B6oiAQcB3i2MYFcLgnSkLbIVs=";
    "brcmfmac43752-pcie.clm_blob" = "sha256-2BuorcizvApViRRrMbwxgSJpPYoRalAo0/6CZVbFqSo=";
    "BCM4362A2.hcd" = "sha256-GJAaW+8dQYtolektCvrjYjT0FgsjdGXfyj116YROk+8=";
  };

  brcm43752Firmware = pkgs.runCommand "brcmfmac43752-firmware" { } (
    lib.concatStrings (
      lib.mapAttrsToList (name: hash: ''
        install -Dm644 ${
          pkgs.fetchurl {
            url = "https://raw.githubusercontent.com/orangepi-xunlong/firmware/${firmwareRevision}/brcm/${name}";
            inherit hash;
          }
        } $out/lib/firmware/brcm/${name}
      '') firmwareFiles
    )
  );
in
{
  imports = [
    ./options.nix
    "${modulesPath}/installer/sd-card/sd-image.nix"
  ];

  # ---------------------------------------------------------------------------
  # Kernel / boot
  # ---------------------------------------------------------------------------

  boot = {
    # Latest mainline kernel from nixos-unstable. It has the RK3588S and
    # Orange Pi 5B device trees, Panthor/Panfrost GPU support, and the RK3588
    # eMMC driver.
    kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

    kernelParams = [
      "rootwait"
      "earlycon" # early serial output on the 3-pin UART header
      "consoleblank=0"
      "console=ttyS2,1500000" # UART
      "console=tty1" # HDMI, harmless on a headless box
    ];

    # The device-tree overlay below describes the radio; load the Broadcom
    # WiFi/Bluetooth stack so userspace has it ready at boot.
    kernelModules = [
      "brcmfmac"
      "brcmutil"
      "bluetooth"
      "hci_uart"
      "btbcm"
    ];

    # sd-image.nix also enables the "all hardware" profile. Disable that and
    # the default initrd module list: the board only needs the MMC/eMMC block
    # driver to mount its root filesystem, so keep the initrd tiny and
    # predictable.
    initrd.includeDefaultModules = lib.mkDefault false;
    # Add "nvme" if you move the root filesystem to an M.2 SSD.
    initrd.availableKernelModules = [ "mmc_block" ];
    initrd.kernelModules = [ "dm_mod" ];

    # Add "btrfs"/"xfs" here if you use those on external disks.
    supportedFilesystems = [
      "ext4"
      "vfat"
    ];

    loader = {
      # sd-image boots via extlinux; GRUB is enabled by default and would
      # otherwise require a device to install to.
      grub.enable = lib.mkDefault false;
      timeout = lib.mkDefault 3; # allow selecting an older generation over serial/HDMI
      generic-extlinux-compatible = {
        enable = lib.mkDefault true;
        configurationLimit = lib.mkDefault 5;
      };
    };

    # Grow the root partition to fill the eMMC/SD card on boot. sd-image.nix's
    # own expand-root-partition service uses partprobe, which cannot re-read
    # the partition table while the root partition is mounted, so it silently
    # did nothing on this board. growpart uses a per-partition kernel ioctl
    # instead and works on a live root; it is a no-op once the partition fills
    # the disk.
    growPartition = lib.mkDefault true;
  };

  hardware = {
    deviceTree = {
      enable = lib.mkDefault true;
      name = lib.mkDefault "rockchip/rk3588s-orangepi-5b.dtb";

      # Wi-Fi and Bluetooth on the 5B are not described by the upstream device
      # tree yet. Applying an overlay to the stock kernel DTB adds the AP6275P
      # nodes without rebuilding the kernel, so the cached nixpkgs kernel can
      # be used. This only compiles a DTB at image/system build time.
      overlays = [
        {
          name = "orangepi-5b-wifi-bluetooth";
          # apply_overlays.py matches this as a substring of the DTB path.
          filter = "rk3588s-orangepi-5b.dtb";
          dtsFile = ../overlays/orangepi-5b-wifi-bt.dts;
        }
      ];
    };

    # WiFi/Bluetooth stack is enabled in software for both profiles. The
    # BCM43752/AP6275P enumerates over PCIe, but linux-firmware does not ship
    # its firmware yet, so the vendor brcmfmac43752-pcie.* files and the
    # BCM4362A2 Bluetooth patch are added separately.
    firmware = [ brcm43752Firmware ];
    enableRedistributableFirmware = lib.mkDefault true;
    wirelessRegulatoryDatabase = lib.mkDefault true;
    bluetooth.enable = lib.mkDefault true;

    # sd-image.nix enables the all-hardware profile at normal priority. Win
    # over that, but stay below lib.mkForce so a derivative can re-enable it
    # with `hardware.enableAllHardware = lib.mkForce true;`.
    enableAllHardware = lib.mkOverride 60 false;
  };

  powerManagement.cpuFreqGovernor = lib.mkDefault "schedutil";

  # Compressed in-memory swap avoids OOM kills during on-board rebuilds or
  # container workloads without adding write wear to the eMMC/SD card.
  zramSwap.enable = lib.mkDefault true;

  # ---------------------------------------------------------------------------
  # Nix
  # ---------------------------------------------------------------------------

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = lib.mkDefault true;
  };

  # ---------------------------------------------------------------------------
  # Security / system services (Rust-first where first-class in NixOS)
  # ---------------------------------------------------------------------------

  # Memory-safe Rust replacement for C sudo. The NixOS sudo-rs module already
  # disables security.sudo while enabled, so a derivative that turns sudo-rs
  # off gets the stock sudo back automatically.
  security.sudo-rs.enable = lib.mkDefault true;

  # Memory-safe Rust NTP/NTS client instead of systemd-timesyncd. The NixOS
  # ntpd-rs module handles disabling timesyncd while enabled, so turning
  # ntpd-rs off restores the stock timesyncd default.
  services.ntpd-rs.enable = lib.mkDefault true;

  # Keep eMMC/SD storage healthy and prevent unbounded log growth.
  services.fstrim.enable = lib.mkDefault true;
  services.journald.settings.Journal.SystemMaxUse = lib.mkDefault "200M";

  # ---------------------------------------------------------------------------
  # Networking / services
  # ---------------------------------------------------------------------------

  networking.hostName = lib.mkDefault "orangepi5b";

  # WiFi/BT management in software. NetworkManager also sets the wireless
  # regulatory domain and pulls in wpa_supplicant.
  networking.networkmanager.enable = lib.mkDefault true;

  # brcmfmac's power save on the AP6275P makes the link drop frames and adds
  # multi-100 ms latency spikes, which stalls TCP sessions (SSH freezes) on an
  # otherwise healthy connection. The board is mains-powered, so keep the
  # radio awake.
  networking.networkmanager.wifi.powersave = lib.mkDefault false;

  services.openssh = {
    # Not part of a stock NixOS install, but the only way to administer a
    # headless board. Password authentication is left at the NixOS default
    # (enabled) so the initial login works; add an SSH key and turn it off
    # once you are set up.
    enable = lib.mkDefault true;
    openFirewall = lib.mkDefault true;
  };

  # ---------------------------------------------------------------------------
  # User
  # ---------------------------------------------------------------------------

  # A single generic user, like the `nixos` user on the installation media.
  # Change `orangepi5b.username` and `orangepi5b.initialPassword`, and change
  # the password after the first login.
  #
  # No SSH keys are trusted by default. Add your own public key in
  # `hosts/orangepi5b/local.nix` (or in your own derivative flake), for
  # example:
  #
  #   users.users.${config.orangepi5b.username}.openssh.authorizedKeys.keys = [
  #     "ssh-ed25519 AAAA... you@example"
  #   ];
  #   users.users.root.openssh.authorizedKeys.keys = [
  #     "ssh-ed25519 AAAA... you@example"
  #   ];
  #
  # The `root` key is what `nixos-rebuild --target-host root@...` uses (see
  # "Personalize (optional)" in README.md). Set
  # `services.openssh.settings.PasswordAuthentication = false` once key login
  # works.
  users.users.${config.orangepi5b.username} = {
    isNormalUser = true;
    description = lib.mkDefault "NixOS User";
    initialPassword = lib.mkDefault config.orangepi5b.initialPassword;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
  };

  # ---------------------------------------------------------------------------
  # SD/eMMC image
  # ---------------------------------------------------------------------------

  # Let systemd grow the ext4 root filesystem after growpart has enlarged the
  # partition (see boot.growPartition). Both steps are no-ops once grown.
  fileSystems."/".autoResize = lib.mkDefault true;

  sdImage = {
    compressImage = lib.mkDefault false;

    # boot.growPartition + fileSystems."/".autoResize replace the one-shot
    # first-boot expansion, which silently did nothing on this board.
    expandOnBoot = lib.mkDefault false;

    # U-Boot lives in the gap before the first partition. 32 MiB is plenty
    # for the ~10 MiB u-boot-rockchip.bin.
    firmwarePartitionOffset = lib.mkDefault 32;
    firmwarePartitionName = lib.mkDefault "BOOT";
    firmwareSize = lib.mkDefault 16; # the FAT partition is unused by this board

    # The FAT partition is only a placeholder on this board; /boot lives on
    # the ext4 root partition.
    populateFirmwareCommands = lib.mkDefault "";

    populateRootCommands = lib.mkDefault ''
      mkdir -p ./files/boot
      ${config.boot.loader.generic-extlinux-compatible.populateCmd} \
        -c ${config.system.build.toplevel} -d ./files/boot
    '';

    # The upstream-built `u-boot-rockchip.bin` combines the idbloader and the
    # U-Boot FIT; it is written at sector 64 (32 KiB / 0x40).
    postBuildCommands = lib.mkDefault ''
      dd if=${u-boot} of=$img bs=512 seek=64 conv=notrunc,fsync status=none
    '';
  };

  system.stateVersion = lib.mkDefault "26.11";
}
