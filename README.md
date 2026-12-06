# TivaFunmig Studio

TivaFunmig Studio is an English-language live Linux desktop for software development. It builds a custom Linux kernel from a source archive and combines it with a Debian 13 userland, Xfce, and a custom desktop shell.

## What’s inside

| Area | Included |
| --- | --- |
| Desktop | Glass-inspired panels, Papirus Dark icons, Aurora, Glacier, and Ember themes, and an English login screen |
| Taskbar | Running windows, clock, network status, and shortcuts for Studio, VS Code, Firefox, Projects, and Terminal |
| App search | Open the magnifier or press **Super+Space**. Type an app name, press **Enter** to launch, or **Esc** to close |
| Session controls | Lock screen, sign out, restart, and shut down from **Session & Power** |
| Development | Visual Studio Code, Python with pip, venv, and pytest, Node.js with npm, Git, GCC/G++, GDB, CMake, Ninja, jq, and ripgrep |
| Browser and office | Firefox ESR and LibreOffice Writer, Calc, and Impress |

## Build the desktop ISO

Use an x86-64 Debian or Ubuntu build host with internet access. Put the kernel archive at `linux-master.zip` in the project directory. The archive must contain a top-level `linux-master/` source tree. The Studio build was verified with Linux 7.4-rc5.

```bash
sudo apt update
sudo apt install build-essential bc bison flex libssl-dev libelf-dev dwarves \
  binutils util-linux unzip gzip busybox-static grub-pc-bin grub-common xorriso \
  debootstrap debian-archive-keyring squashfs-tools gnupg qemu-system-x86

bash TivaFunmig.sh build
bash TivaFunmig.sh check-boot
bash TivaFunmig.sh desktop
```

The resulting image is `~/.local/share/tivafunmig/image/TivaFunmig-Desktop.iso`. The build directory can be changed with `TIVAFUNMIG_BUILD_DIR`. The GitHub repository contains the build source. The kernel archive and bootable ISO are local build inputs and outputs.

## Run in VMware

1. Create a 64-bit Linux VM with BIOS firmware and at least 4 GB of RAM. Use an E1000 virtual network adapter with NAT for internet access.
2. Attach the ISO to the virtual DVD drive, enable **Connect at power on**, and boot the VM.
3. Choose **TivaFunmig Desktop** and sign in as `developer` with password `tiva`.

The ISO runs as a live session. Keep projects you want to retain on persistent storage. Disk installation is not provided.

## Create a starter project

Open **Tiva Agent** in Studio or run either command below. The local agent creates a project under `~/Projects`, initializes Git, and verifies the starter by executing it. Python projects also get a virtual environment. The Studio launcher can open the generated project in VS Code. No model, login, or API key is required.

```bash
tiva-agent python my-python-app
tiva-agent node my-node-app
```
