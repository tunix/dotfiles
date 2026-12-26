# vim: set ft=just :
# Applications and app integrations that are not plain Brewfile entries.
# Nothing here is GNOME-specific: the flatpak remote, the Toolbox tarball and
# the Brave/1Password flatpak wiring work on any Linux desktop.

# Add the user-level Flathub remote that linux/brew/flatpak.Brewfile
# installs from (brew-sync runs after this in setup). Idempotent.
[linux]
[group('apps')]
flatpak-remote:
    #!/bin/sh
    set -eu
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init flatpak-remote
    if ! command -v flatpak >/dev/null 2>&1; then
        ui_skip "flatpak not installed"
        exit 0
    fi
    if flatpak remotes --user --columns=name 2>/dev/null | grep -qx flathub; then
        ui_ok "flathub user remote present"
        exit 0
    fi
    ui_run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    ui_upd "added the flathub user remote"

# Install JetBrains Toolbox (user-level, no layering).
[linux]
[group('apps')]
install-jetbrains-toolbox:
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init install-jetbrains-toolbox
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
    ui_run curl -sSfL -o "$work/releases.json" \
        "https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release"
    BUILD_VERSION=$(jq -r '.TBA[0].build' "$work/releases.json")
    DOWNLOAD_LINK=$(jq -r '.TBA[0].downloads.linux.link' "$work/releases.json")
    CHECKSUM_LINK=$(jq -r '.TBA[0].downloads.linux.checksumLink' "$work/releases.json")
    (cd "$work" && curl -sSfL -O "${DOWNLOAD_LINK}")
    (cd "$work" && curl -sSfL "${CHECKSUM_LINK}" | sha256sum -c >/dev/null)
    tar zxf "$work/jetbrains-toolbox-${BUILD_VERSION}.tar.gz" -C "$work"
    mkdir -p "$HOME/.local/share/JetBrains/ToolboxApp/"
    mv "$work/jetbrains-toolbox-${BUILD_VERSION}"/* "$HOME/.local/share/JetBrains/ToolboxApp/"
    "$HOME/.local/share/JetBrains/ToolboxApp/bin/jetbrains-toolbox" &
    ui_upd "JetBrains Toolbox $BUILD_VERSION installed and started"

# Install the AWS Session Manager plugin into ~/.local/bin when the AWS CLI
# is present (extracted from AWS's RPM with Homebrew's rpm2cpio + cpio).
# Fast-exits when the plugin is installed or the AWS CLI is missing.
[linux]
[group('apps')]
aws-session-manager:
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init aws-session-manager
    bin="$HOME/.local/bin/session-manager-plugin"
    if [ -x "$bin" ]; then
        ui_ok "session-manager-plugin installed"
        exit 0
    fi
    if ! command -v aws >/dev/null; then
        ui_skip "AWS CLI not installed"
        exit 0
    fi
    if ! command -v rpm2cpio >/dev/null; then ui_run brew install rpm; fi
    if ! command -v cpio >/dev/null; then ui_run brew install cpio; fi
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    ui_run curl -fsSL -o "$tmp/plugin.rpm" \
        https://s3.amazonaws.com/session-manager-downloads/plugin/latest/linux_64bit/session-manager-plugin.rpm
    (cd "$tmp" && rpm2cpio plugin.rpm | cpio -idm --quiet)
    mkdir -p "$HOME/.local/bin"
    install -m 755 "$tmp/usr/local/sessionmanagerplugin/bin/session-manager-plugin" "$bin"
    ui_upd "installed ~/.local/bin/session-manager-plugin"

# Enable 1Password desktop integration for the Brave flatpak. Requires the
# 1Password GUI (linux/brew/apps.Brewfile), which writes the native messaging
# host (1PasswordWrapper.sh + com.1password.1password.json) for a native
# browser into ~/.config/BraveSoftware/Brave-Browser/NativeMessagingHosts.
# The sandboxed browser cannot exec that host, so the pair is copied into the
# flatpak's config with the manifest's path rewritten to the copy; the
# wrapper 'flatpak-spawn --host's the 1Password BrowserSupport binary on the
# host. Reaching the host needs the sandbox to talk to the
# org.freedesktop.Flatpak session-bus name.
#
# flatpak scopes overrides per installation: a --user override
# (~/.local/share/flatpak/overrides, shipped as
# linux/home/.local/share/flatpak/overrides/com.brave.Browser and deployed by
# `just apply`) only applies to apps installed in the user installation.
# brew's flatpak DSL manages Brave in the default system installation, so
# there the same override must be asserted at system level. That is the sudo
# below (red line 2): it writes /var/lib/flatpak/overrides/com.brave.Browser,
# which nothing $HOME-targeted can express.
[linux]
[group('apps')]
brave-1password-fix:
    #!/usr/bin/env bash
    set -euo pipefail
    set -m  # job control: Ctrl-C at sudo's fingerprint prompt must reach sudo, not just
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init brave-1password-fix
    APP=com.brave.Browser
    SRC="$HOME/.config/BraveSoftware/Brave-Browser/NativeMessagingHosts"
    DEST="$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser/NativeMessagingHosts"
    if ! command -v flatpak >/dev/null 2>&1 || ! flatpak info "$APP" >/dev/null 2>&1; then
        ui_skip "Brave flatpak not installed"
        exit 0
    fi
    if [ ! -f "${SRC}/1PasswordWrapper.sh" ] || [ ! -f "${SRC}/com.1password.1password.json" ]; then
        ui_fail "1Password native messaging files not found in $SRC; install the GUI first: just brew-sync"
        exit 1
    fi
    # Assert the override at the installation Brave runs from (user wins when
    # it is installed in both, as flatpak run resolves it).
    if flatpak list --user --app --columns=application 2>/dev/null | grep -qx "$APP"; then
        LEVEL=--user
        OVERRIDE="$HOME/.local/share/flatpak/overrides/$APP"
    else
        LEVEL=--system
        OVERRIDE="/var/lib/flatpak/overrides/$APP"
    fi
    # The DEST manifest is SRC's with the wrapper path rewritten, so compare
    # SRC with DEST modulo that line: refresh the copies when a 1Password
    # update regenerated the host files (new wrapper logic, extension IDs).
    manifest() {
        sed -E "s|\"path\": \".*\"|\"path\": \"${DEST}/1PasswordWrapper.sh\"|" "${SRC}/com.1password.1password.json"
    }
    if [ -f "$OVERRIDE" ] && grep -q 'talk-name=org.freedesktop.Flatpak' "$OVERRIDE" \
        && cmp -s "${SRC}/1PasswordWrapper.sh" "${DEST}/1PasswordWrapper.sh" \
        && [ "$(manifest)" = "$(cat "${DEST}/com.1password.1password.json" 2>/dev/null || true)" ]; then
        ui_ok "1Password integration for the Brave flatpak already in place ($LEVEL)"
        exit 0
    fi
    if [ "$LEVEL" = --user ]; then
        ui_run flatpak override "$LEVEL" --talk-name=org.freedesktop.Flatpak "$APP"
    else
        sudo flatpak override "$LEVEL" --talk-name=org.freedesktop.Flatpak "$APP"
    fi
    mkdir -p "${DEST}"
    install -m 755 "${SRC}/1PasswordWrapper.sh" "${DEST}/1PasswordWrapper.sh"
    manifest >"${DEST}/com.1password.1password.json"
    chmod 644 "${DEST}/com.1password.1password.json"
    ui_note "org.freedesktop.Flatpak talk-name asserted at $OVERRIDE"
    ui_note "restart Brave completely (flatpak kill com.brave.Browser) to activate"
    ui_upd "1Password integration installed for the Brave flatpak"

# Install the flatpak Solaar's config so it keeps the settings and key-remap
# rules from the pre-flatpak native install. The sandbox maps
# ~/.var/app/io.github.pwr_solaar.solaar/config to $HOME/.config, so its state
# lives at .../config/solaar/ and it can neither see nor write the legacy
# ~/.config/solaar/ — a fresh flatpak silently starts with default device
# settings and no rules. rules.yaml (the user-authored remaps) is dotfiles-
# owned and deployed by `just apply` from linux/home/.var/app/...; config.yaml
# is per-device state Solaar rewrites at runtime, so this recipe only copies
# it across when the flatpak has no config yet (e.g. first setup). Also
# refreshes the user icon cache for the vendored "solaar" tray icon
# (linux/home/.local/share/icons/hicolor/scalable/apps/solaar.svg): the
# flatpak renamed its icons to io.github.pwr_solaar.solaar* while the tray
# still asks for legacy "solaar", which otherwise falls back to
# image-loading-symbolic — the three-dot icon. Idempotent.
[linux]
[group('apps')]
solaar-config:
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init solaar-config
    fc="$HOME/.var/app/io.github.pwr_solaar.solaar/config/solaar"
    legacy="$HOME/.config/solaar"
    did=0
    if [ -f "$legacy/config.yaml" ] && [ ! -f "$fc/config.yaml" ]; then
        mkdir -p "$fc"
        install -m 644 "$legacy/config.yaml" "$fc/config.yaml"
        ui_note "migrated legacy ~/.config/solaar/config.yaml into the flatpak config"
        did=1
    fi
    icon="$HOME/.local/share/icons/hicolor/scalable/apps/solaar.svg"
    cache="$HOME/.local/share/icons/hicolor/icon-theme.cache"
    if [ -f "$icon" ] && { [ ! -f "$cache" ] || [ "$icon" -nt "$cache" ]; }; then
        gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
        ui_note "user icon cache refreshed for the Solaar tray icon"
        did=1
    elif [ ! -f "$icon" ]; then
        ui_warn "tray icon missing; run 'just apply' (deploys linux/home/.local/share/icons/hicolor/scalable/apps/solaar.svg)"
    fi
    if [ "$did" = 1 ]; then
        ui_note "restart Solaar (flatpak kill io.github.pwr_solaar.solaar) to pick up the config"
        ui_upd "Solaar flatpak config and tray icon in place"
    else
        ui_ok "Solaar flatpak config and tray icon already in place"
    fi

# Zellij terminal ships its own desktop integration: the `zellij setup
# --install-desktop-entry` launcher (dock/app-grid icon, tray) under
# ~/.local/share/applications. The entry it writes names the Homebrew Cellar
# path of the version that was current when it was written, and brew deletes
# superseded Cellar versions on upgrade — so after a `brew upgrade` the entry
# points at a binary that no longer exists. GLib (which gnome-shell's app
# system is built on) treats a desktop entry whose TryExec target is gone as
# if it did not exist: the app silently vanishes from the dock and the app
# grid although every file is still in place, and `zellij setup
# --install-desktop-entry` alone does not repair it — it sees its own
# X-Zellij-Installed marker and leaves the installed entry alone. The repair
# is uninstall-then-install; the rewritten entry points at brew's version-less
# /home/linuxbrew/.linuxbrew/bin/zellij symlink, which survives upgrades.
# Idempotent: a valid entry is detected and left alone.
[linux]
[group('apps')]
zellij-desktop-entry:
    #!/usr/bin/env bash
    set -euo pipefail
    . "{{ repo_root }}/.scripts/ui.sh"
    ui_init zellij-desktop-entry
    entry="${XDG_DATA_HOME:-$HOME/.local/share}/applications/dev.zellij.Zellij.desktop"
    if ! command -v zellij >/dev/null 2>&1; then
        ui_skip "zellij not installed"
        exit 0
    fi
    zellij="$(command -v zellij)"
    if [ ! -f "$entry" ]; then
        ui_skip "no zellij desktop entry installed"
        exit 0
    fi
    if ! grep -q '^X-Zellij-Installed=' "$entry"; then
        ui_warn "entry exists but was not written by zellij; left alone"
        exit 0
    fi
    # GLib's own admission rule: every binary an Exec/TryExec line names must
    # exist for the shell to see the app at all. Only absolute paths are
    # checked — a PATH-resolved command name is not something GLib drops an
    # entry for, and flagging it would only cause false repairs.
    entry_bins() {
        awk -F= '/^(Exec|TryExec)=/ {print $2}' "$entry" | awk '{print $1}'
    }
    broken=
    while IFS= read -r bin; do
        case $bin in
            */*) [ -x "$bin" ] || { broken=1; ui_note "missing: $bin"; } ;;
        esac
    done < <(entry_bins)
    if [ -z "$broken" ]; then
        ui_ok "desktop entry valid"
        exit 0
    fi
    ui_run "$zellij" setup --uninstall-desktop-entry
    ui_run "$zellij" setup --install-desktop-entry
    still_broken=
    while IFS= read -r bin; do
        case $bin in
            */*) [ -x "$bin" ] || { still_broken=1; ui_note "still missing: $bin"; } ;;
        esac
    done < <(entry_bins)
    if [ -n "$still_broken" ]; then
        ui_fail "reinstall did not fix the desktop entry"
        exit 1
    fi
    # The reinstall rewrote the icons, so the user icon cache may predate them
    # (same reasoning as solaar-config's tray icon).
    cache="$HOME/.local/share/icons/hicolor/icon-theme.cache"
    icon="$HOME/.local/share/icons/hicolor/256x256/apps/dev.zellij.Zellij.png"
    if [ -f "$icon" ] && { [ ! -f "$cache" ] || [ "$icon" -nt "$cache" ]; }; then
        gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
        ui_note "user icon cache refreshed"
    fi
    ui_note "entry now runs $(entry_bins | head -n 1)"
    ui_note "the dock/app-grid icon returns on its own; log out/in only if it does not"
    ui_upd "desktop entry reinstalled"
