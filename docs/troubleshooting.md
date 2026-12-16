# Troubleshooting

## SSH hangs or freezes over Wi-Fi

The image already disables Wi-Fi powersave
(`networking.networkmanager.wifi.powersave = false`) because brcmfmac's
powersave on the AP6275P drops frames and adds latency spikes that stall SSH
sessions.

A separate issue is router-side QoS: OpenSSH tags interactive sessions with
DSCP EF, which some routers drop or stall over Wi-Fi. Confirm with:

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

## Grow the root partition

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
