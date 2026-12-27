#!/bin/bash

set -ouex pipefail

### Universal Blue layer

# The base is Fedora's base-atomic: Fedora Atomic with no desktop. Universal
# Blue's base-main was this plus the packages and settings in this section; it
# was retired in December 2026, so we apply them ourselves.

# ujust, TPM unlock helpers, image signature policy and update timers, from
# ublue's COPR. Enabled just for this install. ublue-os-just recommends powerstat
# for a recipe we leave out (see system_files' justfile).
dnf5 -y copr enable ublue-os/packages
dnf5 -y install --exclude=powerstat \
		ublue-os-just \
		ublue-os-luks \
		ublue-os-signing \
		ublue-os-update-services
dnf5 -y copr remove ublue-os/packages

# ublue-os-signing ships its policy.json in /usr/etc, which ostree reserves
mv /usr/etc/containers/policy.json /etc/containers/policy.json
rm -rf /usr/etc

# Codecs: Fedora's ffmpeg, Mesa and VA-API drivers leave out patented formats
# (H.264, H.265...), so replace them with negativo17's builds. A missing
# package must fail the build, not quietly ship without codecs.
install -Dm644 /ctx/system_files/etc/yum.repos.d/negativo17-fedora-multimedia.repo \
		/etc/yum.repos.d/negativo17-fedora-multimedia.repo
dnf5 -y distro-sync --repo=fedora-multimedia \
		intel-gmmlib \
		intel-mediasdk \
		libheif \
		libva \
		libva-intel-media-driver \
		mesa-dri-drivers \
		mesa-filesystem \
		mesa-libEGL \
		mesa-libGL \
		mesa-libgbm \
		mesa-vulkan-drivers
dnf5 -y install --allowerasing \
		ffmpeg \
		ffmpeg-libs \
		intel-vaapi-driver \
		libavcodec \
		libfdk-aac \
		pipewire-libs-extra

# The parts of base-main's other additions that we keep
dnf5 -y install \
		distrobox \
		ffmpegthumbnailer \
		flatpak-spawn \
		fuse \
		fzf \
		google-noto-sans-balinese-fonts \
		google-noto-sans-egyptian-hieroglyphs-fonts \
		google-noto-sans-javanese-fonts \
		google-noto-sans-sundanese-fonts \
		libcamera-gstreamer \
		libimobiledevice-utils \
		openssl \
		pam-u2f \
		pam_yubico \
		pamu2fcfg \
		tmux \
		vim \
		xhost \
		xorg-x11-xauth

# Flathub instead of Fedora's Flatpak remote and third-party repo prompts
# (system_files replaces flatpak-add-fedora-repos.service with one that adds it)
dnf5 -y remove fedora-flathub-remote fedora-third-party fedora-workstation-repositories

# Firefox ships as a Flatpak (see flatpak/preinstall.d), so drop the base's RPM
dnf5 -y remove firefox firefox-langpacks

# Download updates in the background and stage them for the next reboot
cp /usr/share/ublue-os/update-services/etc/rpm-ostreed.conf /etc/rpm-ostreed.conf
systemctl enable rpm-ostreed-automatic.timer flatpak-system-update.timer
systemctl --global enable flatpak-user-update.timer

# Let sudo find Homebrew's programs, for anyone who installs it
sed -Ei 's|^(Defaults\s+secure_path = .*)|\1:/home/linuxbrew/.linuxbrew/bin|' /etc/sudoers
visudo -c

### Install packages

# Desktop session essentials that the base doesn't ship
dnf5 -y install \
		alacritty \
		bluez \
		NetworkManager-wifi \
		oo7-daemon \
		oo7-portal \
		pam_oo7 \
		pipewire \
		pipewire-pulseaudio \
		playerctl \
		power-profiles-daemon \
		upower \
		wireplumber \
		xdg-desktop-portal-gnome \
		xdg-desktop-portal-gtk \
		xdg-user-dirs

# nautilus is also the file chooser: xdg-desktop-portal-gnome, which niri's
# portal config uses for open/save dialogs, hands them to Nautilus.
# noctalia recommends gnome-keyring, which oo7 replaces (checked below).
dnf5 -y install --exclude=gnome-keyring \
		brightnessctl \
		cascadia-fonts-all \
		fastfetch \
		fish \
		fprintd \
		fprintd-pam \
		google-noto-sans-fonts \
		google-noto-sans-mono-fonts \
		google-noto-serif-fonts \
		imv \
		jetbrains-mono-fonts-all \
		nautilus \
		noctalia \
		podman-compose \
		zsh \
		zsh-autosuggestions \
		zsh-syntax-highlighting

# Skip niri's recommends (waybar, swaylock, fuzzel...): Noctalia replaces them
# and the parts we need (alacritty, portals, secrets service) are installed above.
dnf5 -y install --setopt=install_weak_deps=False niri xwayland-satellite

### Desktop: Noctalia shell + Noctalia greeter

# Noctalia provides the bar, notifications, launcher, lock screen, idle,
# wallpaper and polkit agent, so no separate tools for those are installed.

# greetd from Fedora, before Terra is enabled, so a newer Terra build can't win
dnf5 -y install greetd greetd-selinux

# Noctalia Greeter is only packaged in Terra; enable it just for this install.
dnf5 -y install --nogpgcheck --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' terra-release
dnf5 -y install noctalia-greeter
# Fedora 45's terra-release moved terra.repo to /usr/share/dnf5/repos.d, so
# disable it with an override rather than by editing the file.
dnf5 config-manager setopt terra.enabled=0

# The greeter runs confined like GDM (xdm_t), which can only read the generic
# var_lib_t its state directory would get, so it can't save sync.toml. Label
# the directory like greetd's own /var/lib/greetd.
semanage fcontext -a -e /var/lib/greetd /var/lib/noctalia-greeter

# Noctalia's own launcher entry only starts the shell, which is already running
desktop-file-edit --set-key=NoDisplay --set-value=true \
	/usr/share/applications/dev.noctalia.Noctalia.desktop

### Display settings: Monique

# Not packaged for Fedora, so unpack the pinned release from PyPI (pure Python;
# GTK, libadwaita and PyGObject are already here). Its launcher, desktop entry
# and icon are in system_files. To update: change the version, URL and checksum.
MONIQUE_VERSION=1.1.0
MONIQUE_URL=https://files.pythonhosted.org/packages/ed/45/a8a25bd3f0c54fbc4fd2da9c9d0e2c3d4fcc4fae96cfc78ba330978b6a5c/monique-${MONIQUE_VERSION}-py3-none-any.whl
MONIQUE_SHA256=a14ba955084b6e340ef4459d45254c0051248cf7d2be4240de0f523a3dde4ee5
curl --fail --retry 3 -sSLo /tmp/monique.whl "${MONIQUE_URL}"
echo "${MONIQUE_SHA256}  /tmp/monique.whl" | sha256sum -c -
python3 -m zipfile -e /tmp/monique.whl /usr/lib/monique
# /usr is read-only at runtime, so Python can't cache its bytecode there later
python3 -m compileall -q --invalidation-mode unchecked-hash /usr/lib/monique

### Branding

# Rebrand os-release (boot menu entries, installer, hostname) as aerinite.
# ID stays "fedora" so dnf, the bootloader tooling and anything checking for
# Fedora keep working; AERINITE_VERSION is passed in by CI. the base's
# OSTREE_VERSION is its own build, so replace it with ours.
VERSION="${AERINITE_VERSION:-local}"
sed -i \
    -e "s|^NAME=.*|NAME=\"Aerinite\"|" \
    -e "s|^OSTREE_VERSION=.*|OSTREE_VERSION='${VERSION}'|" \
    -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"Aerinite ${VERSION}\"|" \
    -e "s|^VERSION=.*|VERSION=\"${VERSION} (Fedora $(rpm -E %fedora) Atomic)\"|" \
    -e "s|^VARIANT_ID=.*|VARIANT_ID=aerinite|" \
    -e "s|^DEFAULT_HOSTNAME=.*|DEFAULT_HOSTNAME=\"aerinite\"|" \
    -e "s|^HOME_URL=.*|HOME_URL=\"https://github.com/tedohayer/aerinite\"|" \
    -e "s|^DOCUMENTATION_URL=.*|DOCUMENTATION_URL=\"https://github.com/tedohayer/aerinite#readme\"|" \
    -e "s|^SUPPORT_URL=.*|SUPPORT_URL=\"https://github.com/tedohayer/aerinite/issues\"|" \
    -e "s|^BUG_REPORT_URL=.*|BUG_REPORT_URL=\"https://github.com/tedohayer/aerinite/issues\"|" \
    -e "/^REDHAT_/d" \
    /usr/lib/os-release
grep -q '^VARIANT_ID=' /usr/lib/os-release || echo 'VARIANT_ID=aerinite' >> /usr/lib/os-release
printf 'IMAGE_ID="aerinite"\nIMAGE_VERSION="%s"\n' "${VERSION}" >> /usr/lib/os-release
cat /usr/lib/os-release

### System files

# Config files live under system_files/ at their installed paths. Copied after
# all packages are installed so package defaults can't overwrite them.
cp -avf /ctx/system_files/. /

# Add the pam_systemd session line the greeter needs (upstream helper). It
# leaves a timestamped backup, which is junk in an image and changes the
# initramfs/unpackaged layer on every build, so remove it. Fedora 45's greetd
# ships its PAM file in /usr/lib/pam.d; the helper and the edits below only
# look in /etc/pam.d, so copy it there (an /etc/pam.d file overrides it).
[ -f /etc/pam.d/greetd ] || cp /usr/lib/pam.d/greetd /etc/pam.d/greetd
/usr/share/noctalia-greeter/setup_greetd_pam.sh
rm -f /etc/pam.d/greetd.bak.noctalia.*

# Log in with a password, not a fingerprint: the login password is what
# unlocks the keyring, and without it the keyring is stored unencrypted.
# password-auth is system-auth without pam_fprintd (what GDM uses).
sed -i 's/\bsystem-auth\b/password-auth/' /etc/pam.d/greetd

# Fingerprint auth for everything on system-auth: sudo, polkit prompts and
# text-console logins (greetd uses password-auth, above; Noctalia's lock
# screen talks to fprintd itself). Installing fprintd-pam doesn't enable it;
# authselect has to add pam_fprintd to the PAM stacks.
authselect enable-feature with-fingerprint
grep -q pam_fprintd /etc/pam.d/system-auth
# Checked after authselect, through the stacks greetd includes
if grep -q -e system-auth -e pam_fprintd \
		/etc/pam.d/greetd /etc/pam.d/password-auth /etc/pam.d/postlogin; then
	echo "greetd PAM still reaches pam_fprintd" >&2
	exit 1
fi

# Fedora 45 replaces GNOME Keyring with oo7. Give greetd the same three hooks
# as GDM: pass the login password to oo7, follow password changes, start the
# daemon. Fedora 45's greetd has the first and last; add whichever is missing.
pam=/etc/pam.d/greetd
grep -Eq '^-?auth[[:space:]].*pam_oo7' "$pam" ||
	sed -i '/^auth[[:space:]]*include[[:space:]]*postlogin/i -auth       optional    pam_oo7.so' "$pam"
grep -Eq '^-?password[[:space:]].*pam_oo7' "$pam" ||
	sed -i '/^password[[:space:]]*include[[:space:]]*password-auth/a -password   optional    pam_oo7.so use_authtok' "$pam"
grep -Eq '^-?session[[:space:]].*pam_oo7' "$pam" ||
	sed -i '/^session[[:space:]]*include[[:space:]]*postlogin/i -session    optional    pam_oo7.so auto_start' "$pam"
[ "$(grep -c pam_oo7 /etc/pam.d/greetd)" -eq 3 ]
# Only one secrets service may own org.freedesktop.secrets
if rpm -q gnome-keyring; then
	echo "gnome-keyring is installed alongside oo7" >&2
	exit 1
fi

# Trust Aerinite's cosign key for ghcr.io/tedohayer/aerinite, so installs can
# use ostree-image-signed:docker:// and refuse unsigned or tampered images.
# (registries.d/aerinite.yaml in system_files fetches the signatures.)
install -Dm644 /ctx/cosign.pub /etc/pki/containers/aerinite.pub
python3 - <<'PY'
import json
p = "/etc/containers/policy.json"
policy = json.load(open(p))
policy["transports"].setdefault("docker", {})["ghcr.io/tedohayer/aerinite"] = [{
    "type": "sigstoreSigned",
    "keyPaths": ["/etc/pki/containers/aerinite.pub"],
    "signedIdentity": {"type": "matchRepository"},
}]
json.dump(policy, open(p, "w"), indent=4)
PY

glib-compile-schemas /usr/share/glib-2.0/schemas
gtk-update-icon-cache -qf /usr/share/icons/hicolor

# Monique starts, and niri accepts the config that includes its layout file
monique --help > /dev/null
niri validate -c /etc/niri/config.kdl

# Boot splash: the Aerinite theme reuses the spinner theme's frames;
# --update=none keeps our watermark.png (from system_files) over Fedora's.
cp --update=none /usr/share/plymouth/themes/spinner/*.png /usr/share/plymouth/themes/aerinite/

systemctl enable aerinite-flatpak-preinstall.service
systemctl --global enable aerinite-update-notify.path aerinite-update-age.timer
systemctl enable greetd.service
systemctl disable getty@tty1.service

# Rebuild the initramfs so the boot splash theme is in it (the base's
# initramfs carries the default theme). Same invocation as Bluefin.
# dracut copies os-release into the initramfs, so build it from a copy without
# the per-build versions (ours and the base's): otherwise its ~240 MB change
# every build and every update downloads them again.
KVER="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | tail -1)"
export DRACUT_NO_XATTR=1
cp /usr/lib/os-release /tmp/os-release
sed -i -E \
    -e '/^(OSTREE_VERSION|IMAGE_VERSION)=/d' \
    -e "s|^VERSION=.*|VERSION=\"$(rpm -E %fedora)\"|" \
    -e 's|^PRETTY_NAME=.*|PRETTY_NAME="Aerinite"|' \
    /usr/lib/os-release
/usr/bin/dracut --no-hostonly --kver "${KVER}" --reproducible -v --add ostree \
    -f "/usr/lib/modules/${KVER}/initramfs.img"
cp /tmp/os-release /usr/lib/os-release
chmod 0600 "/usr/lib/modules/${KVER}/initramfs.img"
# (list to a file first: grep -q exiting early would SIGPIPE lsinitrd under pipefail)
lsinitrd "/usr/lib/modules/${KVER}/initramfs.img" > /tmp/initramfs-contents.txt
grep -q 'plymouth/themes/aerinite/watermark.png' /tmp/initramfs-contents.txt
lsinitrd -f usr/lib/initrd-release "/usr/lib/modules/${KVER}/initramfs.img" > /tmp/initrd-release
if grep -E '^(OSTREE_VERSION|IMAGE_VERSION)=' /tmp/initrd-release; then
	echo "initramfs carries a per-build version" >&2
	exit 1
fi
grep -q '^IMAGE_VERSION=' /usr/lib/os-release

# Firefox ships only as a Flatpak (see the removal above)
if rpm -qa --qf '%{NAME}\n' | grep -x firefox; then
	echo "the Firefox RPM is installed" >&2
	exit 1
fi

# niri's recommends stay out (see the niri install above)
if rpm -qa --qf '%{NAME}\n' | grep -Ex 'waybar|swaylock|fuzzel'; then
	echo "niri's recommends are installed" >&2
	exit 1
fi

dnf5 clean all
