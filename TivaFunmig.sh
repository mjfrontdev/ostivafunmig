#!/usr/bin/env bash
# TivaFunmig -- bootable x86-64 prototype built from the supplied Linux source.
set -euo pipefail

write_cli() {
    cat <<'TIVA'
#!/bin/sh

welcome() {
    if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR:-}" ]; then
        accent=$(printf '\033[1;36m')
        muted=$(printf '\033[2m')
        reset=$(printf '\033[0m')
    else
        accent='' muted='' reset=''
    fi

    printf '\n%s  T I V A  /  F U N M I G%s\n' "$accent" "$reset"
    printf '  %sDeveloper Console%s\n\n' "$muted" "$reset"
    printf '  %-16s %s\n' \
        'tiva help'   'Show developer console commands' \
        'tiva status' 'Inspect kernel, memory, and uptime' \
        'cd /work'    'Open your temporary workspace' \
        'vi demo.sh'  'Edit a shell script'
    printf '\n'
}

case "${1:-help}" in
    welcome) welcome ;;
    help|-h|--help)
        printf '%s\n' \
            'TivaFunmig Developer Console' \
            '  tiva welcome   Show the welcome screen' \
            '  tiva status    Show system information' \
            '  cd /work       Open the workspace (cleared on reboot)' \
            '  vi FILE        Edit a file' \
            '  poweroff -f    Shut down this virtual machine'
        ;;
    status)
        printf 'Kernel       %s\n' "$(uname -r)"
        printf 'Architecture %s\n' "$(uname -m)"
        if [ -r /proc/meminfo ]; then
            awk '/^MemTotal:/ {printf "Memory       %.0f MiB\n", $2 / 1024}' /proc/meminfo
        fi
        if [ -r /proc/uptime ]; then
            awk '{printf "Uptime       %d s\n", $1}' /proc/uptime
        fi
        ;;
    *)
        printf 'Unknown command: %s. Try tiva help.\n' "$1" >&2
        exit 2
        ;;
esac
TIVA
}

usage() {
    cat <<'HELP'
TivaFunmig requires an x86-64 Linux build host (Debian VM or Ubuntu on WSL 2).
Install build tools:
  sudo apt update
  sudo apt install build-essential bc bison flex libssl-dev libelf-dev dwarves binutils util-linux unzip gzip busybox-static
To run or make a BIOS-bootable ISO, install the corresponding tools:
  sudo apt install qemu-system-x86 grub-pc-bin grub-common xorriso

  bash TivaFunmig.sh preview
  bash TivaFunmig.sh build [path/to/linux-master.zip]
  bash TivaFunmig.sh run
  bash TivaFunmig.sh check-boot
  bash TivaFunmig.sh iso
  bash TivaFunmig.sh desktop
Desktop build tools: sudo apt install debootstrap debian-archive-keyring squashfs-tools gnupg

Artifacts default to ~/.local/share/tivafunmig. Set TIVAFUNMIG_BUILD_DIR
to use another location on a Linux filesystem.
HELP
}

prepare_desktop() (
    set -e
    local root="$1" suite=trixie
    local mirror=${TIVA_DEBIAN_MIRROR:-http://deb.debian.org/debian}
    mkdir -p -- "$root"
    if [[ ! -f $root/.tiva-bootstrap-complete ]]; then
        debootstrap --variant=minbase --arch=amd64 "$suite" "$root" "$mirror"
        touch "$root/.tiva-bootstrap-complete"
    fi

    local mounted=() saved_policy=''
    cleanup() {
        local index
        if [[ -n $saved_policy ]]; then
            mv -f -- "$saved_policy" "$root/usr/sbin/policy-rc.d"
        else
            rm -f -- "$root/usr/sbin/policy-rc.d"
        fi
        for ((index=${#mounted[@]}-1; index>=0; index--)); do
            umount -- "${mounted[index]}"
        done
    }
    if [[ -e $root/usr/sbin/policy-rc.d ]]; then
        saved_policy=$(mktemp "$root/usr/sbin/policy-rc.d.tiva.XXXXXXXX")
        cp -a -- "$root/usr/sbin/policy-rc.d" "$saved_policy"
    fi
    trap cleanup EXIT
    printf '#!/bin/sh\nexit 101\n' | install -m 0755 /dev/stdin "$root/usr/sbin/policy-rc.d"
    mount --bind /dev "$root/dev"
    mounted+=("$root/dev")
    mount -t proc proc "$root/proc"
    mounted+=("$root/proc")
    mount -t sysfs sysfs "$root/sys"
    mounted+=("$root/sys")
    printf 'deb %s %s main\n' "$mirror" "$suite" | tee "$root/etc/apt/sources.list" >/dev/null
    printf 'deb http://deb.debian.org/debian-security %s-security main\n' "$suite" >> "$root/etc/apt/sources.list"
    install -m 0644 "$(readlink -f /etc/resolv.conf)" "$root/etc/resolv.conf"
    chroot "$root" apt-get -o Acquire::Retries=3 update
    chroot "$root" env DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 install -y --no-install-recommends \
        systemd-sysv libpam-systemd dbus-user-session ca-certificates kmod \
        xserver-xorg-core xserver-xorg-input-libinput xserver-xorg-video-vmware \
        x11-xserver-utils libgl1-mesa-dri lightdm lightdm-gtk-greeter \
        xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-settings xfconf xfce4-terminal \
        thunar mousepad adwaita-icon-theme fonts-dejavu-core \
        git python3 python3-venv python3-gi python3-pil gir1.2-gtk-3.0 gcc libc6-dev make libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 fonts-liberation open-vm-tools-desktop gir1.2-gtksource-4 xdg-utils xfce4-appfinder light-locker \
        papirus-icon-theme librsvg2-common firefox-esr network-manager network-manager-gnome xdg-user-dirs \
        nodejs npm python3-pip python3-pytest g++ gdb cmake ninja-build pkg-config jq ripgrep openssh-client
    chroot "$root" env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl gnupg
    install -d "$root/etc/apt/keyrings" "$root/etc/apt/sources.list.d"
    chroot "$root" curl -fsSL --retry 3 https://packages.microsoft.com/keys/microsoft.asc |
        gpg --batch --yes --dearmor -o "$root/etc/apt/keyrings/microsoft-vscode.gpg"
    chmod 0644 "$root/etc/apt/keyrings/microsoft-vscode.gpg"
    cat > "$root/etc/apt/sources.list.d/vscode.sources" <<'VSCODE'
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/microsoft-vscode.gpg
VSCODE
    printf 'code code/add-microsoft-repo boolean false\n' | chroot "$root" debconf-set-selections
    chroot "$root" apt-get -o Acquire::Retries=3 update
    chroot "$root" env DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 install -y --no-install-recommends code
    chroot "$root" apt-get clean
    install -d "$root/etc/NetworkManager/conf.d"
    printf '[main]\ndns=default\nrc-manager=file\n' > "$root/etc/NetworkManager/conf.d/20-tiva-dns.conf"
    truncate -s 0 "$root/etc/resolv.conf"
    systemctl --root="$root" enable NetworkManager.service

    install -d "$root/etc/lightdm/lightdm.conf.d" "$root/etc/xdg/autostart" \
        "$root/usr/local/bin" "$root/usr/local/share/tiva" "$root/usr/share/applications"
    if ! chroot "$root" id developer >/dev/null 2>&1; then
        chroot "$root" useradd -m -s /bin/bash developer
    fi
    chroot "$root" usermod -aG video,input developer
    chroot "$root" install -d -o developer -g developer /home/developer/Projects
    printf 'print("Hello from TivaFunmig Desktop!")\n' |
        tee "$root/home/developer/Projects/hello.py" >/dev/null
    chroot "$root" chown developer:developer /home/developer/Projects/hello.py

    printf 'tivafunmig\n' | tee "$root/etc/hostname" >/dev/null
    tee "$root/etc/os-release" >/dev/null <<'RELEASE'
NAME="TivaFunmig"
PRETTY_NAME="TivaFunmig Desktop"
ID=tivafunmig
ID_LIKE=debian
RELEASE
    truncate -s 0 "$root/etc/machine-id"
    systemctl --root="$root" enable lightdm.service
    systemctl --root="$root" set-default graphical.target
    write_cli | install -m 0755 /dev/stdin "$root/usr/local/bin/tiva"

    tee "$root/usr/local/bin/tiva-terminal" >/dev/null <<'TERMINAL'
#!/bin/sh
exec xfce4-terminal --title='TivaFunmig Terminal' --working-directory="$HOME/Projects" \
    --execute bash --init-file /usr/local/share/tiva/bashrc
TERMINAL
    tee "$root/usr/local/share/tiva/bashrc" >/dev/null <<'BASHRC'
[ ! -r "$HOME/.bashrc" ] || . "$HOME/.bashrc"
PS1='\[\e[1;36m\]tiva\[\e[0m\] \w \$ '
tiva welcome
BASHRC
    chmod 0755 "$root/usr/local/bin/tiva-terminal"
    tee "$root/etc/xdg/autostart/tiva-welcome.desktop" >/dev/null <<'AUTOSTART'
[Desktop Entry]
Type=Application
Name=TivaFunmig Welcome
Exec=/usr/local/bin/tiva-welcome
Icon=applications-development
Categories=Development;
AUTOSTART
    cp "$root/etc/xdg/autostart/tiva-welcome.desktop" "$root/usr/share/applications/tiva-welcome.desktop"

    rm -f "$root/etc/xdg/autostart/tiva-welcome.desktop"
    export LC_ALL=C
    printf 'LANG=C.UTF-8\nLANGUAGE=en\n' > "$root/etc/default/locale"
    printf 'developer:tiva\n' | chroot "$root" chpasswd
    cat > "$root/usr/local/bin/tiva-display" <<'DISPLAY'
#!/bin/sh
out=$(xrandr --query | awk '$2=="connected" {print $1; exit}')
[ -n "$out" ] || exit 0
# Give the VMware console a full-HD starting mode. VMware Tools handles later resizes.
if grep -qi vmware /sys/class/dmi/id/sys_vendor 2>/dev/null; then
    xrandr --output "$out" --mode 1920x1080 || {
        xrandr --newmode Tiva-FHD 173.00 1920 2048 2248 2576 1080 1083 1088 1120 -hsync +vsync 2>/dev/null || :
        xrandr --addmode "$out" Tiva-FHD 2>/dev/null || :
        xrandr --output "$out" --mode Tiva-FHD || :
    }
fi
exit 0
DISPLAY
    chmod 755 "$root/usr/local/bin/tiva-display"
    cat > "$root/etc/lightdm/lightdm.conf.d/60-tivafunmig.conf" <<'LOGIN'
[Seat:*]
greeter-session=lightdm-gtk-greeter
greeter-hide-users=false
greeter-show-manual-login=true
display-setup-script=/usr/local/bin/tiva-display
user-session=xfce
allow-guest=false
LOGIN
    cat > "$root/etc/lightdm/lightdm-gtk-greeter.conf" <<'GREETER'
[greeter]
background=/usr/local/share/tiva/Sign-in.jpg
user-background=false
theme-name=Adwaita-dark
icon-theme-name=Papirus-Dark
font-name=DejaVu Sans 11
indicators=~host;~spacer;~clock;~power
clock-format=%a  %H:%M
GREETER
    install -d "$root/var/lib/lightdm/.config/gtk-3.0"
    cat > "$root/var/lib/lightdm/.config/gtk-3.0/gtk.css" <<'LOGINCSS'
#login_window { background:rgba(17,29,46,.92); border:1px solid #719391; border-radius:16px; }
#panel_window { background:#152233; color:#e9fff7; }
#login_button { background:#8de5c8; color:#152b31; border-radius:8px; }
#login_window entry { border-radius:7px; }
LOGINCSS
    chroot "$root" chown -R lightdm:lightdm /var/lib/lightdm/.config
    chroot "$root" /usr/bin/python3 - <<'ART'
from pathlib import Path
import math
from PIL import Image, ImageDraw, ImageFont
dest=Path("/usr/local/share/tiva")
for name, first, second in [
    ("Aurora",(35,207,162),(137,93,245)),("Glacier",(56,173,229),(110,130,251)),("Ember",(240,126,80),(172,79,158))]:
    w,h=960,540
    pic=Image.new("RGB",(w,h))
    pixels=pic.load()
    for x in range(w):
        u=x/w
        c=0.60-0.32*math.sin(5*u-.65)+.10*math.sin(10*u)
        for y in range(h):
            v=y/h
            e=v-c
            a=math.exp(-abs(e)*9)*(.25+.62*u)
            b=math.exp(-abs(e-.26)*8)*(.2+.47*(1-u))
            ridge=math.exp(-abs(e)*110)*.38
            folds=(.5+.5*math.cos(65*e+3*u))**5*.085
            grain=((x*37+y*53+x*y)%13)/8
            pixels[x,y]=tuple(min(255,int(base+grain+(a+ridge)*f+b*s+folds*a*110)) for base,f,s in zip((9,16,31),first,second))
    pic=pic.resize((1920,1080),Image.Resampling.BICUBIC)
    pic.save(dest/(name+".jpg"),quality=94)
    if name=="Aurora":
        pen=ImageDraw.Draw(pic)
        font="/usr/share/fonts/truetype/dejavu/DejaVuSans"
        pen.text((96,830),"TivaFunmig",font=ImageFont.truetype(font+"-Bold.ttf",72),fill="#eafffc")
        pen.text((100,936),"Live login   /   developer     •     Password   /   tiva",font=ImageFont.truetype(font+".ttf",25),fill="#dbf7f0")
        pic.save(dest/"Sign-in.jpg",quality=94)
ART
    cat > "$root/usr/local/share/tiva/studio.py" <<'SHARED'
import configparser
import os
from pathlib import Path
import subprocess
import tempfile

ASSETS = Path("/usr/local/share/tiva")
PROJECTS = Path.home() / "Projects"
PREFS = Path.home() / ".config/tiva/studio.ini"
THEMES = {"Aurora": "#a6f4d4", "Glacier": "#aadfff", "Ember": "#ffc1a2"}

def settings():
    config = configparser.ConfigParser()
    config.read(PREFS)
    return dict(config["studio"]) if config.has_section("studio") else {}

def update(key, value):
    values = settings()
    values[key] = str(value)
    config = configparser.ConfigParser()
    config["studio"] = values
    PREFS.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=PREFS.parent, delete=False) as handle:
        config.write(handle)
    os.replace(handle.name, PREFS)

def theme_name():
    name = settings().get("theme", "Aurora")
    return name if name in THEMES else "Aurora"

def wallpaper():
    outputs = subprocess.check_output(["xrandr", "--listactivemonitors"], text=True)
    for line in outputs.splitlines()[1:]:
        output = line.split()[-1]
        base = "/backdrop/screen0/monitor" + output + "/workspace0/"
        for key, typ, value in [("last-image", "string", str(ASSETS/(theme_name()+".jpg"))), ("image-style","int","5")]:
            subprocess.run(["xfconf-query","-c","xfce4-desktop","-p",base+key,"-n","-t",typ,"-s",value],check=True)
SHARED
    cat > "$root/usr/local/bin/tiva-code" <<'EDITOR'
#!/usr/bin/env python3
import os
import sys
import tempfile
from pathlib import Path
import gi
gi.require_version("Gtk","3.0")
gi.require_version("GtkSource","4")
from gi.repository import Gtk, GtkSource, Gdk, Gio
sys.path.insert(0,"/usr/local/share/tiva")
from studio import settings, PROJECTS, PREFS, theme_name

class Editor(Gtk.Window):
    def __init__(self, path):
        super().__init__(title="Tiva Code")
        self.set_default_size(920,640)
        self.path=None
        self.buffer=GtkSource.Buffer()
        self.view=GtkSource.View.new_with_buffer(self.buffer)
        self.view.set_monospace(True)
        self.view.set_auto_indent(True)
        self.view.set_insert_spaces_instead_of_tabs(True)
        self.view.set_left_margin(12)
        self.view.set_top_margin(10)
        bar=Gtk.HeaderBar(title="Tiva Code",show_close_button=True)
        self.bar=bar
        self.set_titlebar(bar)
        for title,func in [("New",self.new),("Open",self.open),("Save",self.save),("Save As",self.save_as)]:
            b=Gtk.Button(label=title)
            b.connect("clicked",lambda _,f=func:f())
            bar.pack_start(b)
        scroll=Gtk.ScrolledWindow()
        scroll.add(self.view)
        self.add(scroll)
        self.buffer.connect("modified-changed",lambda *_:self.caption())
        self.connect("delete-event",lambda *_:not self.confirm())
        self.connect("destroy",Gtk.main_quit)
        self.connect("key-press-event",self.shortcut)
        self.css=Gtk.CssProvider()
        self.view.get_style_context().add_provider(self.css,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.apply()
        PREFS.parent.mkdir(exist_ok=True,parents=True)
        self.monitor=Gio.File.new_for_path(str(PREFS.parent)).monitor_directory(Gio.FileMonitorFlags.NONE,None)
        self.monitor.connect("changed",lambda *_:self.apply())
        if path:self.load(path)
        self.caption()
        self.show_all()
    def apply(self):
        opts=settings()
        self.view.set_show_line_numbers(opts.get("numbers","1")=="1")
        self.view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR if opts.get("wrap","0")=="1" else Gtk.WrapMode.NONE)
        self.view.set_tab_width(int(opts.get("tabs","4")))
        self.css.load_from_data(("textview { font: %spt monospace; }"%opts.get("font","12")).encode())
        scheme={"Aurora":"oblivion","Glacier":"cobalt","Ember":"solarized-dark"}[theme_name()]
        self.buffer.set_style_scheme(GtkSource.StyleSchemeManager.get_default().get_scheme(scheme))
    def caption(self):
        self.bar.set_subtitle(("* " if self.buffer.get_modified() else "")+(str(self.path) if self.path else "Untitled"))
    def choose(self,save):
        action=Gtk.FileChooserAction.SAVE if save else Gtk.FileChooserAction.OPEN
        dialog=Gtk.FileChooserDialog(title="Save file" if save else "Open file",transient_for=self,action=action)
        dialog.add_buttons("Cancel",Gtk.ResponseType.CANCEL,"Save" if save else "Open",Gtk.ResponseType.OK)
        dialog.set_current_folder(str(self.path.parent if self.path else PROJECTS))
        if save:
            dialog.set_current_name(self.path.name if self.path else "untitled.py")
            dialog.set_do_overwrite_confirmation(True)
        p=dialog.get_filename() if dialog.run()==Gtk.ResponseType.OK else None
        dialog.destroy()
        return Path(p) if p else None
    def error(self,e):
        d=Gtk.MessageDialog(transient_for=self,modal=True,message_type=Gtk.MessageType.ERROR,buttons=Gtk.ButtonsType.CLOSE,text=str(e))
        d.run(); d.destroy()
    def confirm(self):
        if not self.buffer.get_modified():return True
        d=Gtk.MessageDialog(transient_for=self,modal=True,text="Save your changes?")
        d.add_buttons("Cancel",Gtk.ResponseType.CANCEL,"Discard",Gtk.ResponseType.NO,"Save",Gtk.ResponseType.YES)
        answer=d.run(); d.destroy()
        return answer==Gtk.ResponseType.NO or (answer==Gtk.ResponseType.YES and self.save())
    def identify(self,p):
        self.path=p
        self.buffer.set_language(GtkSource.LanguageManager.get_default().guess_language(str(p),None) if p else None)
        self.buffer.set_modified(False)
        self.caption()
    def load(self,p):
        try:data=p.read_text(encoding="utf-8")
        except (OSError,UnicodeError) as e:self.error(e); return
        self.buffer.set_text(data)
        self.identify(p)
    def new(self):
        if self.confirm():self.buffer.set_text(""); self.identify(None)
    def open(self):
        p=self.choose(False)
        if p and self.confirm():self.load(p)
    def save(self):
        return self.write(self.path) if self.path else self.save_as()
    def save_as(self):
        p=self.choose(True)
        return self.write(p) if p else False
    def write(self,p):
        try:
            start,end=self.buffer.get_bounds()
            Gio.File.new_for_path(str(p)).replace_contents(self.buffer.get_text(start,end,True).encode(),None,False,Gio.FileCreateFlags.NONE,None)
        except Exception as e:self.error(e); return False
        self.identify(p)
        return True
    def shortcut(self,_widget,event):
        if not event.state & Gdk.ModifierType.CONTROL_MASK:return False
        key=Gdk.keyval_name(event.keyval).lower()
        fn={"n":self.new,"o":self.open,"s":self.save_as if event.state & Gdk.ModifierType.SHIFT_MASK else self.save}.get(key)
        if fn:fn(); return True
        return False

if __name__=="__main__":
    editor=Editor(Path(sys.argv[1]).absolute() if len(sys.argv)>1 else None)
    Gtk.main()
EDITOR
    chmod 755 "$root/usr/local/bin/tiva-code"
    cat > "$root/usr/share/applications/tiva-code.desktop" <<'CODE'
[Desktop Entry]
Type=Application
Name=Tiva Code
Exec=tiva-code %f
Icon=text-editor
Categories=Development;TextEditor;
MimeType=text/plain;text/x-python;text/x-csrc;text/x-c++src;text/x-shellscript;text/javascript;application/json;
CODE
    user_config="$root/home/developer/.config"
    install -d "$user_config/gtk-3.0" "$user_config/xfce4/terminal"
    {
        echo '[Default Applications]'
        for mime in x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml; do
            printf '%s=firefox-esr.desktop\n' "$mime"
        done
        for mime in text/plain text/x-python text/x-csrc text/x-c++src text/x-shellscript text/javascript application/json; do
            printf '%s=tiva-vscode.desktop\n' "$mime"
        done
    } > "$user_config/mimeapps.list"
    printf '[Settings]\ngtk-icon-theme-name=Papirus-Dark\n' > "$user_config/gtk-3.0/settings.ini"
    printf 'WebBrowser=firefox\n' > "$user_config/xfce4/helpers.rc"
    chroot "$root" install -d -o developer -g developer /home/developer/Downloads
    chroot "$root" python3 - <<'ICONS'
from pathlib import Path
import xml.etree.ElementTree as ET
path = Path("/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml")
path.parent.mkdir(parents=True, exist_ok=True)
channel = ET.parse(path).getroot() if path.exists() else ET.Element("channel", name="xsettings", version="1.0")
net = channel.find("property[@name='Net']")
if net is None: net = ET.SubElement(channel, "property", name="Net", type="empty")
icon = net.find("property[@name='IconThemeName']")
if icon is None: icon = ET.SubElement(net, "property", name="IconThemeName", type="string")
icon.set("value", "Papirus-Dark")
ET.ElementTree(channel).write(path, encoding="utf-8", xml_declaration=True)
ICONS
    cat > "$user_config/gtk-3.0/gtk.css" <<'PANEL'
.xfce4-panel, .xfce4-panel.background { background-color:rgba(16,27,42,.88); color:#eafffa; }
.xfce4-panel button { color:#eafffa; background:transparent; border-radius:7px; }
.xfce4-panel button:checked, .xfce4-panel button:hover { background:#345053; }
PANEL
    cat > "$user_config/xfce4/terminal/terminalrc" <<'TERMCONF'
[Configuration]
ColorForeground=#e4f6f2
ColorBackground=#142236
ColorCursor=#96f4d2
FontName=DejaVu Sans Mono 12
MiscMenubarDefault=FALSE
TERMCONF
    chroot "$root" chown -R developer:developer /home/developer/.config
    cat > "$root/usr/local/bin/tiva-backdrop" <<'BACKDROP'
#!/usr/bin/env python3
import sys,time,subprocess
sys.path.insert(0,"/usr/local/share/tiva")
from studio import wallpaper
subprocess.run(["xfconf-query","-c","xfce4-desktop","-p","/desktop-icons/style","-n","-t","int","-s","0"])
subprocess.run(["xfconf-query","-c","xfwm4","-p","/general/use_compositing","-n","-t","bool","-s","true"])
for attempt in range(5):
    try:
        wallpaper()
        break
    except subprocess.SubprocessError:time.sleep(1)
BACKDROP
    chmod 755 "$root/usr/local/bin/tiva-backdrop"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=TivaFunmig Appearance' 'Exec=tiva-backdrop' 'OnlyShowIn=XFCE;' > "$root/etc/xdg/autostart/tiva-backdrop.desktop"
    cat > "$root/usr/local/bin/tiva-shell" <<'TIVASHELL'
#!/usr/bin/env python3
import subprocess
import sys
import gi
gi.require_version("Gtk","3.0")
from gi.repository import Gtk,Gio,Gdk

ACTIONS = [
    ("Lock screen", ["xflock4"]),
    ("Sign out", ["xfce4-session-logout","--logout"]),
    ("Restart", ["xfce4-session-logout","--reboot"]),
    ("Shut down", ["xfce4-session-logout","--halt"]),
]

def power(window, title, command):
    if title != "Lock screen":
        dialog = Gtk.MessageDialog(transient_for=window, modal=True, text=title+"?",
                                   secondary_text="Save your work before continuing.")
        dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL, title, Gtk.ResponseType.OK)
        dialog.set_default_response(Gtk.ResponseType.CANCEL)
        accepted = dialog.run() == Gtk.ResponseType.OK
        dialog.destroy()
        if not accepted:
            return
    subprocess.Popen(command)
    window.destroy()

def button(text, command):
    item = Gtk.Button(label=text)
    item.connect("clicked", lambda _: power(window,text,command))
    return item

window = Gtk.Window(title="TivaFunmig")
window.set_position(Gtk.WindowPosition.CENTER)
header = Gtk.HeaderBar(show_close_button=True)
window.set_titlebar(header)
window.set_default_size(550,410 if len(sys.argv)==1 else 250)
window.set_border_width(22)
window.connect("destroy",Gtk.main_quit)
window.connect("key-press-event",lambda w,e: (w.destroy() or True) if e.keyval==Gdk.KEY_Escape else False)
sheet = Gtk.CssProvider()
sheet.load_from_data(b"""
window { background:#142033; color:#edf8fd; }
entry { background:#23334b; color:#f4fbff; border:1px solid #629b99; border-radius:10px; padding:8px; }
list { background:#19283d; color:#edf8fd; }
row { padding:8px; }
row:selected, button:hover { background:#305659; color:white; }
button { background-image:none; background-color:#243b4d; color:#edf8fd; border-radius:8px; padding:8px; }
""")
Gtk.StyleContext.add_provider_for_screen(window.get_screen(),sheet,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=11)
window.add(page)
if len(sys.argv)>1:
    header.set_title("Session & power")
    for title,command in ACTIONS:
        page.pack_start(button(title,command),False,False,0)
else:
    header.set_title("Search apps")
    entry = Gtk.SearchEntry(placeholder_text="Find an app…")
    page.pack_start(entry,False,False,0)
    results = Gtk.ListBox()
    results.set_activate_on_single_click(True)
    scroll = Gtk.ScrolledWindow()
    scroll.add(results)
    page.pack_start(scroll,True,True,0)
    apps = sorted((app for app in Gio.AppInfo.get_all() if app.should_show()),
                  key=lambda app:app.get_display_name().casefold())
    def refresh(*_):
        for row in results.get_children():
            results.remove(row)
        terms=entry.get_text().casefold().split()
        for app in apps:
            name=app.get_display_name()
            if not all(term in (name+" "+(app.get_description() or "")).casefold() for term in terms):
                continue
            row=Gtk.ListBoxRow()
            row.app=app
            line=Gtk.Box(spacing=12)
            icon=app.get_icon() or Gio.ThemedIcon.new("application-x-executable")
            line.pack_start(Gtk.Image.new_from_gicon(icon,Gtk.IconSize.LARGE_TOOLBAR),False,False,0)
            line.pack_start(Gtk.Label(label=name,xalign=0),True,True,0)
            row.add(line)
            results.add(row)
        if not results.get_children():
            row=Gtk.ListBoxRow(activatable=False,selectable=False)
            row.add(Gtk.Label(label="No apps found",xalign=0))
            results.add(row)
        results.show_all()
        results.select_row(results.get_row_at_index(0))
    def launch(_,row):
        if row and hasattr(row,"app"):
            try:
                row.app.launch([],None)
            except Exception as error:
                dialog=Gtk.MessageDialog(transient_for=window,modal=True,text=str(error),buttons=Gtk.ButtonsType.CLOSE)
                dialog.run()
                dialog.destroy()
                return
            window.destroy()
    results.connect("row-activated",launch)
    entry.connect("search-changed",refresh)
    entry.connect("activate",lambda _:launch(results,results.get_selected_row()))
    refresh()
    window.set_focus(entry)
window.show_all()
Gtk.main()
TIVASHELL
    chmod 0755 "$root/usr/local/bin/tiva-shell"
    chroot "$root" python3 -m py_compile /usr/local/bin/tiva-shell
    chroot "$root" python3 - <<'TASKBAR'
from pathlib import Path
import xml.etree.ElementTree as X

config = Path("/etc/xdg/xfce4")
applications = Path("/usr/share/applications")
for name, label, icon, command in [
    ("vscode","Visual Studio Code","vscode","code %F"),
    ("search","Search apps","system-search","tiva-shell"),
    ("power","Session & Power","system-shutdown","tiva-shell power"),
    ("files","Projects","folder","thunar /home/developer/Projects"),
    ("terminal","Tiva Terminal","utilities-terminal","tiva-terminal"),
]:
    (applications / f"tiva-{name}.desktop").write_text(
        f"[Desktop Entry]\nType=Application\nName={label}\nIcon={icon}\nExec={command}\nCategories=Utility;\n"
    )

panel = X.Element("channel",name="xfce4-panel",version="1.0")
def prop(parent,name,kind,value=None):
    return X.SubElement(parent,"property",{"name":name,"type":kind,**({"value":str(value)} if value is not None else {})})
def array(parent,name,kind,values):
    target=prop(parent,name,"array")
    for value in values:
        X.SubElement(target,"value",type=kind,value=str(value))
    return target

prop(panel,"configver","int",2)
panels=array(panel,"panels","int",[1])
bar=prop(panels,"panel-1","empty")
for name,kind,value in [("position","string","p=8;x=0;y=0"),("position-locked","bool","true"),
                        ("length","uint",100),("size","uint",50),("icon-size","uint",26)]:
    prop(bar,name,kind,value)
entries=[("launcher","tiva-search.desktop"),("launcher","tiva-welcome.desktop"),
         ("launcher","tiva-vscode.desktop"),("launcher","firefox-esr.desktop"),
         ("launcher","tiva-files.desktop"),("launcher","tiva-terminal.desktop"),
         ("tasklist",None),("separator",None),("systray",None),("clock",None),
         ("launcher","tiva-power.desktop")]
array(bar,"plugin-ids","int",range(1,len(entries)+1))
plugins=prop(panel,"plugins","empty")
for number,(kind,desktop) in enumerate(entries,1):
    plugin=prop(plugins,f"plugin-{number}","string",kind)
    if desktop:
        array(plugin,"items","string",[desktop])
    if kind=="separator":
        prop(plugin,"expand","bool","true")
        prop(plugin,"style","uint",0)
    if kind=="tasklist":
        prop(plugin,"grouping","uint",1)
X.ElementTree(panel).write(config/"panel/default.xml",encoding="utf-8",xml_declaration=True)
channels=config/"xfconf/xfce-perchannel-xml"
path=channels/"xfce4-keyboard-shortcuts.xml"
channel=X.parse(path).getroot() if path.exists() else X.Element("channel",name="xfce4-keyboard-shortcuts",version="1.0")
commands=channel.find("property[@name='commands']")
if commands is None:
    commands=prop(channel,"commands","empty")
custom=commands.find("property[@name='custom']")
if custom is None:
    custom=prop(commands,"custom","empty")
shortcut=custom.find("property[@name='<Super>space']")
if shortcut is None:
    shortcut=prop(custom,"<Super>space","string","tiva-shell")
shortcut.set("value","tiva-shell")
X.ElementTree(channel).write(path,encoding="utf-8",xml_declaration=True)
TASKBAR
    cat > "$root/usr/local/bin/tiva-agent" <<'AGENT'
#!/usr/bin/env python3
import argparse
from pathlib import Path
import re
import subprocess
import sys

STARTERS = {
    "python": ("hello.py", 'print("Hello from Python!")\n'),
    "node": ("hello.js", 'console.log("Hello from Node.js!");\n'),
}
PROJECTS = Path.home() / "Projects"

def create(language, name):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,59}", name):
        raise ValueError("Use 1–60 letters, digits, hyphens or underscores for the project name.")
    PROJECTS.mkdir(exist_ok=True)
    project = PROJECTS / name
    project.mkdir()
    filename, source = STARTERS[language]
    (project / filename).write_text(source, encoding="utf-8")
    subprocess.run(["git", "init", "-q"], cwd=project, check=True, timeout=20)
    if language == "python":
        subprocess.run([sys.executable, "-m", "venv", ".venv"], cwd=project, check=True, timeout=120)
        venv = Path(".venv")
        interpreter = venv / ("Scripts/python.exe" if sys.platform == "win32" else "bin/python")
        command = [str((project / interpreter).resolve()), filename]
    else:
        (project / "package.json").write_text('{"private":true,"scripts":{"start":"node hello.js"}}\n', encoding="utf-8")
        command = ["node", filename]
    subprocess.run(command, cwd=project, check=True, timeout=20)
    print(f"Verified {project}", flush=True)
    return project

def main():
    parser = argparse.ArgumentParser(description="Create a local development project and verify its starter program.")
    parser.add_argument("language", choices=(*STARTERS, "menu"))
    parser.add_argument("name", nargs="?")
    args = parser.parse_args()
    try:
        language = input("Language (python/node): ").strip().lower() if args.language == "menu" else args.language
        if language not in STARTERS:
            parser.error("Choose python or node.")
        project = create(language, args.name or input("Project name: ").strip())
        if args.language == "menu":
            subprocess.run(["code", str(project)], check=True, timeout=20)
    except (OSError, ValueError, EOFError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")

if __name__ == "__main__":
    main()
AGENT
    chmod 0755 "$root/usr/local/bin/tiva-agent"
    chroot "$root" python3 -m py_compile /usr/local/bin/tiva-agent
    cat > "$root/usr/local/bin/tiva-welcome" <<'WELCOME'
#!/usr/bin/env python3
import sys
import subprocess
import gi
gi.require_version("Gtk","3.0")
from gi.repository import Gtk, Gdk
sys.path.insert(0,"/usr/local/share/tiva")
from studio import PROJECTS, THEMES, settings, update, theme_name, wallpaper

class Studio(Gtk.Window):
    def __init__(self):
        super().__init__(title="TivaFunmig Studio")
        self.set_default_size(820,490)
        self.set_position(Gtk.WindowPosition.CENTER)
        visual=self.get_screen().get_rgba_visual()
        if visual:self.set_visual(visual)
        self.get_style_context().add_class("glass")
        bar=Gtk.HeaderBar(title="TivaFunmig Studio",show_close_button=True)
        self.set_titlebar(bar)
        self.sheet=Gtk.CssProvider()
        Gtk.StyleContext.add_provider_for_screen(self.get_screen(),self.sheet,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        root=Gtk.Box(spacing=24)
        root.set_border_width(24)
        self.add(root)
        rail=Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=8)
        rail.set_size_request(135,-1)
        root.pack_start(rail,False,False,0)
        mark=Gtk.Label(label="T / F",xalign=0)
        mark.get_style_context().add_class("mark")
        mark.set_margin_bottom(20)
        rail.pack_start(mark,False,False,0)
        main=Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=16)
        root.pack_start(main,True,True,0)
        self.stack=Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE)
        self.nav={}
        for name in ("Workspace","Office","Settings"):
            b=Gtk.Button(label=name)
            b.get_style_context().add_class("nav")
            b.connect("clicked",lambda _,n=name:self.select(n))
            rail.pack_start(b,False,False,0)
            self.nav[name]=b
        main.pack_start(self.stack,True,True,0)
        self.status=Gtk.Label(label="Live session  ·  Save important files outside this VM.",xalign=0)
        self.status.get_style_context().add_class("sub")
        main.pack_end(self.status,False,False,0)
        self.tiles("Workspace",[
            ("Visual Studio Code","Open your projects","vscode",["code",str(PROJECTS)]),
            ("Tiva Agent","Create and verify a starter project","applications-development",["xfce4-terminal","--hold","--execute","tiva-agent","menu"]),
            ("Terminal","Open a project shell","utilities-terminal",["tiva-terminal"]),
            ("Projects","Browse your files","folder",["thunar",str(PROJECTS)]),
            ("Firefox ESR","Browse the web","firefox-esr",["firefox-esr"]),
            ("Downloads","Open downloaded files","folder-download",["thunar",str(PROJECTS.parent/"Downloads")]),
            ("Run example","Execute hello.py","system-run",["xfce4-terminal","--hold","--execute","python3",str(PROJECTS/"hello.py")])])
        self.tiles("Office",[
            ("Writer","Documents","libreoffice-writer",["libreoffice","--writer"]),
            ("Calc","Spreadsheets","libreoffice-calc",["libreoffice","--calc"]),
            ("Impress","Presentations","libreoffice-impress",["libreoffice","--impress"])])
        page=self.page("Settings")
        opts=settings()
        for title,choices,key,value in [
            ("Appearance",list(THEMES),"theme",theme_name()),("Editor font size",["10","12","14","16","18"],"font",opts.get("font","12")),
            ("Indent width",["2","4","8"],"tabs",opts.get("tabs","4"))]:
            combo=Gtk.ComboBoxText()
            for item in choices:combo.append_text(item)
            combo.set_active(choices.index(value) if value in choices else 0)
            combo.connect("changed",self.preference,key)
            self.row(page,title,combo)
        for title,key,default in [("Line numbers","numbers","1"),("Wrap long lines","wrap","0")]:
            switch=Gtk.Switch(active=opts.get(key,default)=="1")
            switch.connect("notify::active",lambda w,_,k=key:update(k,int(w.get_active())))
            self.row(page,title,switch)
        group=Gtk.Box(spacing=8)
        for title,cmd in [("Display","xfce4-display-settings"),("Keyboard","xfce4-keyboard-settings"),("Mouse","xfce4-mouse-settings"),("Network","nm-connection-editor")]:
            b=Gtk.Button(label=title)
            b.connect("clicked",lambda _,c=cmd:self.launch([c]))
            group.pack_start(b,True,True,0)
        page.pack_start(group,False,False,0)
        self.paint()
        self.select("Workspace")
        self.connect("destroy",Gtk.main_quit)
        self.show_all()

    def page(self,name):
        box=Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=10)
        label=Gtk.Label(label=name,xalign=0)
        label.get_style_context().add_class("heading")
        box.pack_start(label,False,False,0)
        self.stack.add_named(box,name)
        return box
    def tiles(self,name,entries):
        box=self.page(name)
        grid=Gtk.Grid(column_spacing=12,row_spacing=12,column_homogeneous=True)
        box.pack_start(grid,False,False,0)
        for i,(title,caption,icon,command) in enumerate(entries):
            b=Gtk.Button()
            b.get_style_context().add_class("tile")
            col=Gtk.Box(orientation=Gtk.Orientation.VERTICAL,spacing=4)
            image=Gtk.Image.new_from_icon_name(icon,Gtk.IconSize.LARGE_TOOLBAR)
            image.set_pixel_size(36)
            image.set_halign(Gtk.Align.START)
            col.pack_start(image,False,False,0)
            label=Gtk.Label(label=title,xalign=0)
            label.get_style_context().add_class("action")
            col.pack_start(label,False,False,0)
            label=Gtk.Label(label=caption,xalign=0)
            label.get_style_context().add_class("sub")
            col.pack_start(label,False,False,0)
            b.add(col)
            b.connect("clicked",lambda _,cmd=command:self.launch(cmd))
            grid.attach(b,i%2,i//2,1,1)
    def row(self,box,title,control):
        row=Gtk.Box(spacing=12)
        row.pack_start(Gtk.Label(label=title,xalign=0),True,True,0)
        row.pack_end(control,False,False,0)
        box.pack_start(row,False,False,0)
    def preference(self,combo,key):
        update(key,combo.get_active_text())
        if key=="theme":
            self.paint()
            try:wallpaper()
            except subprocess.SubprocessError:self.status.set_text("Display is not ready. The theme will apply at login.")
    def select(self,name):
        self.stack.set_visible_child_name(name)
        for n,b in self.nav.items():
            ctx=b.get_style_context()
            if n==name:ctx.add_class("selected")
            else:ctx.remove_class("selected")
    def launch(self,cmd):
        try:subprocess.Popen(cmd,cwd=PROJECTS)
        except OSError as e:self.status.set_text(str(e))
    def paint(self):
        accent=THEMES[theme_name()]
        self.sheet.load_from_data(("""
window.glass { background: rgba(16,25,43,.87); color:#f2f6fb; }
headerbar { background:rgba(22,33,52,.96); color:#eaf5fa; border-color:#536377; }
.heading { font:bold 32px 'DejaVu Sans'; margin-bottom:10px; }
.mark { font:bold 28px monospace; color:ACCENT; }
.action { font:bold 18px 'DejaVu Sans'; }
.sub { color:#ccd6e6; font-size:12px; }
button { background-image:none; background-color:#303e54; color:#f2f8ff; border:1px solid #627189; border-radius:9px; }
button.tile { background-color:rgba(123,157,181,.17); padding:15px; }
button.nav { padding:9px; border-color:transparent; background:transparent; }
button.selected,button:hover,button:focus { background-color:#364a60; border-color:ACCENT; }
button.selected,image { color:ACCENT; }
combobox cellview { color:#f2f8ff; }
""").replace("ACCENT",accent).encode())

if __name__=="__main__":
    studio=Studio()
    Gtk.main()
WELCOME
    chmod 0755 "$root/usr/local/bin/tiva-welcome"
    chroot "$root" python3 -m py_compile /usr/local/bin/tiva-welcome /usr/local/bin/tiva-code /usr/local/share/tiva/studio.py
    chroot "$root" python3 /home/developer/Projects/hello.py
)
case "${1:-help}" in
    help|-h|--help) usage; exit 0 ;;
    preview) write_cli | bash -s -- welcome; exit ;;
    build|run|iso|desktop|check-boot) ;;
    *) usage >&2; exit 2 ;;
esac

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo "Use an x86-64 Linux host or VM." >&2
    exit 1
fi

require_tools() {
    local tool
    for tool in "$@"; do
        if ! command -v "$tool" >/dev/null; then
            echo "Missing tool: $tool. See --help for dependencies." >&2
            exit 1
        fi
    done
}

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
build_dir=${TIVAFUNMIG_BUILD_DIR:-"$HOME/.local/share/tivafunmig"}
mkdir -p -- "$build_dir"
build_dir=$(invocation_dir=$PWD
cd -- "$build_dir" && pwd)
if [[ $build_dir == *[[:space:]]* ]]; then
    echo "Choose a Linux build directory without whitespace." >&2
    exit 1
fi
invocation_dir=$PWD
cd -- "$build_dir"
# Keep concurrent builds and ISO generation from mixing kernel and initramfs files.
exec 9>.lock
flock 9

require_image() {
    if [[ ! -s image/bzImage || ! -s image/initramfs.cpio.gz ]]; then
        echo "Build TivaFunmig first with the build command." >&2
        exit 1
    fi
}

case "$1" in
    build)
        require_tools unzip sha256sum make gcc bc bison flex gzip busybox
        archive=${2:-"$project_dir/linux-master.zip"}
        [[ $archive == /* ]] || archive="$invocation_dir/$archive"
        if [[ ! -f $archive ]]; then
            echo "Archive not found: $archive" >&2
            exit 1
        fi
        archive_hash=$(sha256sum < "$archive")
        source_parent="$build_dir/source/${archive_hash%% *}"
        source_tree="$source_parent/linux-master"
        if [[ ! -f $source_parent/.extracted ]]; then
            mkdir -p -- "$source_parent"
            unzip -oq "$archive" -d "$source_parent"
            if [[ ! -f $source_tree/scripts/config || ! -f $source_tree/scripts/gen_init_cpio.c ]]; then
                echo "Expected a Linux source archive with a linux-master directory." >&2
                exit 1
            fi
            touch "$source_parent/.extracted"
        fi

        kernel_build="$build_dir/kernel/${archive_hash%% *}"
        mkdir -p -- "$kernel_build"
        make -C "$source_tree" O="$kernel_build" ARCH=x86 x86_64_defconfig
        bash "$source_tree/scripts/config" --file "$kernel_build/.config" \
            -e BLK_DEV_LOOP -e SQUASHFS -e OVERLAY_FS -e HYPERVISOR_GUEST \
            -e DRM_VMWGFX -e BPF_SYSCALL -e CGROUP_BPF -e USER_NS \
            -e BLK_DEV_INITRD -e RD_GZIP -e DEVTMPFS -e SERIAL_8250_CONSOLE \
            -d DEBUG_INFO_BTF --set-str LOCALVERSION "-tivafunmig" -d LOCALVERSION_AUTO
        make -C "$source_tree" O="$kernel_build" ARCH=x86 olddefconfig
        make -C "$source_tree" O="$kernel_build" ARCH=x86 -j "${JOBS:-$(nproc)}" bzImage

        stage=$(mktemp -d "$build_dir/stage.XXXXXXXX")
        trap 'rm -rf -- "$stage"' EXIT
        cp -- "$(command -v busybox)" "$stage/busybox"
        if LC_ALL=C readelf -l "$stage/busybox" | grep -q 'INTERP'; then
            echo "This build needs a statically linked BusyBox. Install busybox-static." >&2
            exit 1
        fi
        cat > "$stage/init" <<'INIT'
#!/bin/busybox sh
export PATH=/bin
/bin/busybox --install -s /bin
mount -t devtmpfs devtmpfs /dev
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /tmp
boot_desktop() {
    mkdir -p /run /newroot
    mount -t tmpfs -o mode=0755 tmpfs /run || return 1
    mkdir -p /run/tiva/media /run/tiva/base /run/tiva/upper /run/tiva/work
    for attempt in 1 2 3 4 5; do
        for disc in /dev/sr*; do
            [ -b "$disc" ] || continue
            mount -t iso9660 -o ro "$disc" /run/tiva/media || continue
            [ -f /run/tiva/media/desktop.squashfs ] && break 2
            umount /run/tiva/media
        done
        sleep 1
    done
    [ -f /run/tiva/media/desktop.squashfs ] || return 1
    mount -t squashfs -o loop,ro /run/tiva/media/desktop.squashfs /run/tiva/base || return 1
    mount -t overlay -o lowerdir=/run/tiva/base,upperdir=/run/tiva/upper,workdir=/run/tiva/work overlay /newroot || return 1
    [ -x /newroot/sbin/init ] || return 1
    for mountpoint in dev proc sys run; do
        mount --move "/$mountpoint" "/newroot/$mountpoint" || return 1
    done
    exec switch_root /newroot /sbin/init
}

if grep -qw tiva.desktop /proc/cmdline; then
    boot_desktop
    echo 'Could not start the desktop image. Opening the TivaFunmig console.'
fi
if grep -qw tiva.check_boot /proc/cmdline; then
    if grep -q '^ID=tivafunmig$' /etc/os-release && tiva status &&
        [ -w /work ] && touch /work/.boot-check && rm /work/.boot-check; then
        echo 'TIVAFUNMIG_BOOT_OK'
    fi
    poweroff -f
fi
export HOME=/root
export TERM="${TERM:-vt100}"
export ENV=/etc/tiva-shell
cd /work
tiva welcome
while :; do
    setsid cttyhack /bin/sh -i
done
INIT
        cat > "$stage/tiva-shell" <<'PROFILE'
PS1='tiva:\w # '
PROFILE
        write_cli > "$stage/tiva"
        cat > "$stage/os-release" <<'RELEASE'
NAME=TivaFunmig
ID=tivafunmig
PRETTY_NAME="TivaFunmig Developer OS (prototype)"
RELEASE
        cat > "$stage/files" <<FILES
dir /bin 0755 0 0
dir /dev 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /tmp 1777 0 0
dir /root 0700 0 0
dir /etc 0755 0 0
dir /work 0755 0 0
file /etc/tiva-shell $stage/tiva-shell 0644 0 0
file /bin/tiva $stage/tiva 0755 0 0
file /etc/os-release $stage/os-release 0644 0 0
file /bin/busybox $stage/busybox 0755 0 0
slink /bin/sh busybox 0777 0 0
file /init $stage/init 0755 0 0
FILES
        gcc -O2 "$source_tree/scripts/gen_init_cpio.c" -o "$stage/gen_init_cpio"
        "$stage/gen_init_cpio" "$stage/files" | gzip -n > "$stage/initramfs.cpio.gz"
        mkdir -p image
        cp -- "$kernel_build/arch/x86/boot/bzImage" "$stage/bzImage"
        mv -f -- "$stage/bzImage" "$stage/initramfs.cpio.gz" image/
        printf 'Built %s/image\n' "$build_dir"
        ;;
    run)
        require_tools qemu-system-x86_64
        require_image
        exec qemu-system-x86_64 -m 1024 -smp 2 -nographic \
            -kernel image/bzImage -initrd image/initramfs.cpio.gz \
            -append 'console=ttyS0 loglevel=4 rdinit=/init'
        ;;
    check-boot)
        require_tools qemu-system-x86_64 timeout
        require_image
        log=$(mktemp "$build_dir/boot.XXXXXXXX")
        trap 'rm -f -- "$log"' EXIT
        timeout 120 qemu-system-x86_64 -m 1024 -smp 2 -nographic \
            -kernel image/bzImage -initrd image/initramfs.cpio.gz \
            -append 'console=ttyS0 loglevel=4 rdinit=/init tiva.check_boot' | tee "$log"
        if ! grep -Eqx $'TIVAFUNMIG_BOOT_OK\r?' "$log"; then
            echo 'TivaFunmig did not complete its in-guest boot check.' >&2
            exit 1
        fi
        ;;
    iso|desktop)
        require_tools grub-mkrescue xorriso
        require_image
        if [[ ! -f /usr/lib/grub/i386-pc/modinfo.sh ]]; then
            echo 'Install grub-pc-bin to create the BIOS boot image.' >&2
            exit 1
        fi
        stage=$(mktemp -d "$build_dir/iso.XXXXXXXX")
        trap 'rm -rf -- "$stage"' EXIT
        mkdir -p "$stage/tree/boot/grub"
        cp -- image/bzImage image/initramfs.cpio.gz "$stage/tree/boot/"
        output=TivaFunmig.iso
        if [[ $1 == desktop ]]; then
            require_tools sudo debootstrap mksquashfs gpg
            {
                declare -f write_cli prepare_desktop
                printf '%s\n' 'set -euo pipefail' 'prepare_desktop "$1"'
            } | sudo env "TIVA_DEBIAN_MIRROR=${TIVA_DEBIAN_MIRROR:-http://deb.debian.org/debian}" \
                bash -s -- "$build_dir/desktop-root"
            sudo mksquashfs "$build_dir/desktop-root" "$stage/tree/desktop.squashfs" \
                -noappend -comp gzip -processors "${JOBS:-$(nproc)}" -e .tiva-bootstrap-complete
            output=TivaFunmig-Desktop.iso
            cat > "$stage/tree/boot/grub/grub.cfg" <<'DESKTOP_GRUB'
set timeout=3
menuentry 'TivaFunmig Desktop' {
    linux /boot/bzImage console=tty0 loglevel=4 rdinit=/init tiva.desktop
    initrd /boot/initramfs.cpio.gz
}
DESKTOP_GRUB
        else
            : > "$stage/tree/boot/grub/grub.cfg"
        fi
        cat >> "$stage/tree/boot/grub/grub.cfg" <<'GRUB'
set timeout=3
menuentry 'TivaFunmig Console' {
    linux /boot/bzImage console=tty0 loglevel=4 rdinit=/init
    initrd /boot/initramfs.cpio.gz
}
GRUB
        grub-mkrescue -d /usr/lib/grub/i386-pc -o "$stage/$output" "$stage/tree"
        mv -f -- "$stage/$output" image/
        printf 'Built %s/image/%s\n' "$build_dir" "$output"        ;;
esac
