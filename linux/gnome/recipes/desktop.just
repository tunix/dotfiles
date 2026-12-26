# vim: set ft=just :
# GNOME-integration services that need more than a file copy (the units and
# helpers themselves are deployed by `just apply` from linux/gnome/home/).
# Everything here reads or writes org.gnome.* gsettings.

# Keep CLI themes (zellij/k9s/bat/nvim) in sync with GNOME color-scheme
# (penguix-theme-sync user unit). The unit calls
# ~/.local/bin/toggle-color-preferences.sh from the common layer; the
# restart dependency re-runs it when its script or unit changed, the same
# way sun-scheduler does — the watcher is a long-running process.
[linux]
[group('desktop')]
theme-sync: (user-unit "penguix-theme-sync.service") (user-unit-restart-if-changed "penguix-theme-sync.service" "$HOME/.local/bin/penguix-theme-sync-watch" "$HOME/.config/systemd/user/penguix-theme-sync.service")
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init theme-sync
    if [ ! -x "$HOME/.local/bin/toggle-color-preferences.sh" ]; then
        ui_warn "toggle-color-preferences.sh missing; run 'just apply' (the unit only logs until then)"
    else
        ui_ok "ready (toggle-color-preferences.sh in place)"
    fi

# Keep color-scheme on local sunrise/sunset (penguix-sun-scheduler user
# service, long-running). The service writes the scheme only at start
# (boot or new login — a mere service restart inside the live session
# adopts the current scheme instead), at a sunrise/sunset boundary (one
# switch each, also when the boundary was crossed while suspended) and
# on a resume that woke into stale dark between sunrise and noon;
# everything else — a mid-day suspend, a lock screen, a manual toggle —
# is left alone until the next boundary, so no per-minute timer is
# needed. This recipe is the ONLY writer of color-scheme — it
# is deliberately absent from linux/gnome/dconf/desktop.ini, so a
# dconf-apply cannot flip it back to a fixed scheme. Location comes from
# night-light-last-coordinates (gsd + geoclue; the same location that
# drives Settings > Date & Time; the value persists in dconf when Night
# Light is off). Without coordinates (Night Light never enabled) the
# service logs a warning and falls back to fixed 09:00 light / 18:00 dark.
[linux]
[group('desktop')]
sun-scheduler: (user-unit "penguix-sun-scheduler.service")
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init sun-scheduler
    bin="$HOME/.local/bin/penguix-sun-scheduler"
    unit="$HOME/.config/systemd/user/penguix-sun-scheduler.service"
    if [ ! -f "$bin" ]; then
        ui_fail "$bin missing; run 'just apply' first"
        exit 1
    fi
    # A script in ~/.local/bin is exec'd by the unit: without its executable
    # bit systemd fails every start with 203/EXEC, silently. Restore it and
    # say so (a lost bit in the repo itself is caught by `just check`).
    if [ ! -x "$bin" ]; then
        chmod +x "$bin"
        ui_note "restored the executable bit on ~/.local/bin/penguix-sun-scheduler"
    fi
    # Older setups enabled the per-minute timer; the long-running service
    # replaced it. Disable it here — not in apply, which has no removal
    # logic. The stale unit file itself is left alone (harmless, disabled).
    if systemctl --user list-unit-files penguix-sun-scheduler.timer --no-legend 2>/dev/null | grep -q .; then
        systemctl --user disable --now penguix-sun-scheduler.timer >/dev/null 2>&1 || true
        ui_note "disabled the retired per-minute penguix-sun-scheduler.timer"
    fi
    systemctl --user daemon-reload
    if [ "$(systemctl --user is-active penguix-sun-scheduler.service 2>/dev/null)" != "active" ]; then
        systemctl --user start penguix-sun-scheduler.service
        ui_upd "penguix-sun-scheduler.service started"
    else
        # Restart only when the script or the unit changed since the service
        # started — `setup` must stay idempotent (all ok/skip on rerun).
        started="$(systemctl --user show -p ExecMainStartTimestamp --value penguix-sun-scheduler.service 2>/dev/null)"
        started_ep="$(date -d "$started" +%s 2>/dev/null || echo 0)"
        newest="$(stat -c %Y "$bin" "$unit" 2>/dev/null | sort -rn | head -1)"
        if [ "$started_ep" -lt "${newest:-0}" ]; then
            systemctl --user restart penguix-sun-scheduler.service
            ui_upd "penguix-sun-scheduler.service restarted (script or unit changed)"
        else
            ui_ok "penguix-sun-scheduler.service up to date"
        fi
    fi

# Install a Bibata cursor theme variant into ~/.local/share/icons (userspace)
# and select it. Fast-exits when the variant is already installed.
# Variants: Modern/Original x Ice (white)/Classic (black)/Amber (yellow),
# optional -Right (right-pointing). Release pinned: ful1e5/Bibata_Cursor v2.0.7.
[linux]
[group('desktop')]
bibata variant='Bibata-Modern-Ice':
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init bibata
    did=0
    dest="$HOME/.local/share/icons/{{ variant }}"
    if [ -f "$dest/index.theme" ]; then
        : # already installed
    else
        ver="v2.0.7"
        url="https://github.com/ful1e5/Bibata_Cursor/releases/download/${ver}/{{ variant }}.tar.xz"
        tmp="$(mktemp -d)"
        trap 'rm -rf "$tmp"' EXIT
        ui_run curl -fsSL -o "$tmp/theme.tar.xz" "$url"
        mkdir -p "$HOME/.local/share/icons"
        tar -xf "$tmp/theme.tar.xz" -C "$HOME/.local/share/icons/"
        if [ ! -f "$dest/index.theme" ]; then
            ui_fail "unexpected tarball layout (no $dest/index.theme)"
            exit 1
        fi
        ui_note "installed {{ variant }} (${ver}) into ~/.local/share/icons"
        did=1
    fi
    current="$(gsettings get org.gnome.desktop.interface cursor-theme 2>/dev/null || true)"
    if [ "$current" != "'{{ variant }}'" ]; then
        gsettings set org.gnome.desktop.interface cursor-theme '{{ variant }}'
        ui_note "cursor-theme set; log out/in for every app to pick it up"
        did=1
    fi
    if [ "$did" = 1 ]; then
        ui_upd "{{ variant }} installed and selected"
    else
        ui_ok "{{ variant }} already installed and selected"
    fi
