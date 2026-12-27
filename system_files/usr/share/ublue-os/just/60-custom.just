# Aerinite recipes (imported by ../justfile)

# Menu used by the recipes below; load:pos starts the cursor on the current choice
_menu := "fzf --height=~6 --layout=reverse --no-info --no-separator"

# Turn the update notifications ("Update ready", "out of date") on or off (on by default)
toggle-update-notifications:
    #!/usr/bin/bash
    units=(aerinite-update-notify.path aerinite-update-age.timer)
    if [ "$(systemctl --user is-enabled aerinite-update-notify.path)" = masked ]; then
        systemctl --user unmask "${units[@]}"
        systemctl --user start "${units[@]}"
        echo "Update notifications: on"
    else
        systemctl --user mask --now "${units[@]}"
        echo "Update notifications: off"
    fi

# Set how often the system image updates automatically: daily (default), weekly or monthly
update-schedule SCHEDULE="prompt":
    #!/usr/bin/bash
    set -euo pipefail
    source /usr/lib/ujust/ujust.sh
    dropin=/etc/systemd/system/rpm-ostreed-automatic.timer.d/update-schedule.conf
    current=daily
    [ -f "$dropin" ] && current=$(sed -n 's/^# schedule: //p' "$dropin")
    schedule={{ SCHEDULE }}
    if [ "$schedule" = prompt ]; then
        echo "Current schedule: ${bold}${current}${normal}"
        pos=1
        [ "$current" = weekly ] && pos=2
        [ "$current" = monthly ] && pos=3
        schedule=$(printf '%s\n' "daily (default)" weekly monthly |
            {{ _menu }} --prompt="Schedule: " --bind="load:pos($pos)")
        schedule=${schedule% (default)}
    fi
    case "$schedule" in
        daily) sudo rm -f "$dropin" ;;
        weekly | monthly)
            # Replace the timer's triggers (daily at 4:00 and 1h after boot);
            # Persistent=true still catches up on a missed run at boot. The
            # file must sort after ublue's override.conf, which adds the 4:00.
            calendar="Sun *-*-* 04:00:00"
            [ "$schedule" = monthly ] && calendar="*-*-01 04:00:00"
            sudo mkdir -p "${dropin%/*}"
            printf '# schedule: %s\n[Timer]\nOnBootSec=\nOnUnitInactiveSec=\nOnCalendar=\nOnCalendar=%s\n' \
                "$schedule" "$calendar" | sudo tee "$dropin" >/dev/null
            ;;
        *) echo "Usage: ujust update-schedule [daily|weekly|monthly]" >&2; exit 1 ;;
    esac
    sudo systemctl daemon-reload
    sudo systemctl restart rpm-ostreed-automatic.timer
    echo "Automatic updates: $schedule"
    systemctl list-timers --no-pager rpm-ostreed-automatic.timer

# Switch release channel: latest (default) or beta (testing)
update-channel CHANNEL="prompt":
    #!/usr/bin/bash
    set -euo pipefail
    source /usr/lib/ujust/ujust.sh
    image=ostree-image-signed:docker://ghcr.io/tedohayer/aerinite
    # The first deployment is the one that boots next
    current=$(rpm-ostree status --json | jq -r '.deployments[0]["container-image-reference"] // "unknown"')
    channel={{ CHANNEL }}
    if [ "$channel" = prompt ]; then
        echo "Current channel: ${bold}${current##*:}${normal}"
        pos=1
        [ "${current##*:}" = beta ] && pos=2
        channel=$(printf '%s\n' "latest (default)" beta |
            {{ _menu }} --prompt="Channel: " --bind="load:pos($pos)")
        channel=${channel% (default)}
    fi
    case "$channel" in
        latest | beta) ;;
        *) echo "Usage: ujust update-channel [latest|beta]" >&2; exit 1 ;;
    esac
    if [ "$current" = "$image:$channel" ]; then
        echo "Already on $channel"
        exit 0
    fi
    # rebase, unlike bootc switch, also works with layered packages
    sudo rpm-ostree rebase "$image:$channel"
    echo "Reboot to use $channel"

# The recipes below are copied from ublue-os-just's 00-default.just

# Boot into this device's BIOS/UEFI screen
bios:
    #!/usr/bin/bash
    if [ -d /sys/firmware/efi ]; then
      systemctl reboot --firmware-setup
    else
      echo "Rebooting to legacy BIOS from OS is not supported."
    fi

# Show all messages from this boot
logs-this-boot:
    sudo journalctl --no-hostname -b 0

# Show all messages from last boot
logs-last-boot:
    sudo journalctl --no-hostname -b -1

# Gather device info to a pastebin
device-info:
    #!/usr/bin/bash
    fpaste <(rpm-ostree status) <(fpaste --sysinfo --printonly) <(flatpak list --columns=application,version,options)

# Check for local overrides
check-local-overrides:
    #!/usr/bin/bash
    diff -r \
      --suppress-common-lines \
      --color="always" \
      --exclude "passwd*" \
      --exclude "group*" \
      --exclude="subgid*" \
      --exclude="subuid*" \
      --exclude="machine-id" \
      --exclude="adjtime" \
      --exclude="fstab" \
      --exclude="system-connections" \
      --exclude="shadow*" \
      --exclude="gshadow*" \
      --exclude="ssh_host*" \
      --exclude="cmdline" \
      --exclude="crypttab" \
      --exclude="hostname" \
      --exclude="localtime" \
      --exclude="locale*" \
      --exclude="*lock" \
      --exclude=".updated" \
      --exclude="*LOCK" \
      --exclude="vconsole*" \
      --exclude="00-keyboard.conf" \
      --exclude="grub" \
      --exclude="system.control*" \
      --exclude="cdi" \
      --exclude="default.target" \
      /usr/etc /etc 2>/dev/null | sed '/Binary\ files\ /d'
