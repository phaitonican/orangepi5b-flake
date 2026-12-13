# Update only U-Boot

U-Boot is written at LBA 64 (32 KiB), and the first partition starts at 32 MiB,
so the bootloader sits in a reserved gap outside every partition. A new
`u-boot-rockchip.bin` can be written into that gap without touching the GPT,
root filesystem, `/var`, home directories, or NixOS generations.

This is only needed when a `flake.lock` update or a `pkgs/u-boot/defconfig`
change rebuilds U-Boot; `nixos-rebuild` never updates the bootloader.

## 1. Build U-Boot

Build the same package the images use (cross on `x86_64-linux`, native on the
board):

```shell
nix build .#uboot --out-link result-uboot
stat -c '%s bytes' result-uboot/u-boot-rockchip.bin  # about 10 MiB
```

## 2. Write U-Boot

### Via maskrom (recommended)

Enter maskrom mode and prepare `rkbin/rk3588_loader_*.bin` as in
[Flash the image](../README.md#option-a-emmc-maskrom), then load the loader and
write only the bootloader region (`rkdeveloptool` is available in `nix develop`):

```shell
sudo rkdeveloptool ld
sudo rkdeveloptool db rkbin/rk3588_loader_*.bin
sudo rkdeveloptool cs 1          # 1 = eMMC, 2 = SD
sudo rkdeveloptool rfi           # confirm the storage and size
sudo rkdeveloptool wl 0x40 result-uboot/u-boot-rockchip.bin
```

`0x40` is 64 sectors (32 KiB). Do not use `wl 0`: it starts at LBA 0 and would
overwrite the partition table. `ul` is not needed here because `db` runs the
loader from RAM and `wl 0x40` writes the complete TPL/SPL and U-Boot FIT.

Optionally read the region back to verify, then reboot:

```shell
size=$(stat -c%s result-uboot/u-boot-rockchip.bin)
sectors=$(( (size + 511) / 512 ))
sudo rkdeveloptool rl 0x40 "$sectors" /tmp/uboot-readback.bin
cmp -n "$size" result-uboot/u-boot-rockchip.bin /tmp/uboot-readback.bin
sudo rkdeveloptool rd
```

The U-Boot version in the serial console banner confirms whether the update took
effect.

### From the running board (no maskrom)

If the maskrom button is hard to reach, you can write the same bytes directly on
the running board. The root filesystem stays untouched, but a power loss or
crash mid-write requires maskrom to recover:

```shell
nix build .#uboot --out-link result-uboot
findmnt -no SOURCE /             # e.g. /dev/mmcblk0p2 -> disk /dev/mmcblk0
lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
sudo dd if=result-uboot/u-boot-rockchip.bin of=/dev/mmcblk0 \
  bs=512 seek=64 conv=notrunc,fsync status=progress
```

Write to the whole-disk device, not a partition and not `mmcblk0boot0`.

## Caveats

- **Physical access:** The maskrom method preserves your installation, but it is
  not a remote update.
- **Target storage:** Select the right device with `cs`. Updating the eMMC while
  an SD card is inserted can target the wrong device, and the board may still
  boot from the card. Remove any SD card when updating the eMMC.
- **Recovery:** Keep the RK3588 loader and a known-good image on hand. The 5B
  has no SPI fallback, so an interrupted write requires maskrom to recover.
- **Partition layout:** This only works while the partition layout matches the
  image. Changing `sdImage.firmwarePartitionOffset` or partition sizes still
  requires a full reflash.
- **nixpkgs updates:** Compare `pkgs/u-boot/defconfig` against the new upstream
  `orangepi-5-rk3588s_defconfig`. The eMMC SDHCI options are this repository's
  additions; a renamed option would silently disable eMMC boot.
