# TivaFunmig 1.0.0

An English-language live developer desktop built from Linux source, with Xfce, Tiva Code, LibreOffice and Firefox ESR. The desktop builder uses Debian packages.

## Build

Use an x86-64 Linux host. Place the Linux source archive named linux-master.zip beside TivaFunmig.sh. It must contain the linux-master/ source tree. The original v1 build used Linux 7.4-rc5.

Run these commands from the project directory. The help command lists the host packages to install first.

```bash
bash TivaFunmig.sh --help
bash TivaFunmig.sh build
bash TivaFunmig.sh check-boot
bash TivaFunmig.sh desktop
```

The resulting BIOS-bootable image is ~/.local/share/tivafunmig/image/TivaFunmig-Desktop.iso. Attach it to a virtual DVD drive in VMware and use an E1000 network adapter with NAT. Sign in to the live session as **developer** with password **tiva**. Session changes are temporary.
