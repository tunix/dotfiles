#!/usr/bin/env bash

K9S_LIGHT_THEME="catppuccin-latte"
K9S_DARK_THEME="catppuccin-frappe"
BAT_LIGHT_THEME="Catppuccin Latte"
BAT_DARK_THEME="Catppuccin Frappe"
# gtk-theme moves with color-scheme (GNOME Settings' Appearance toggle writes
# both): GTK3 apps and X11 window frames only follow gtk-theme.
GTK_LIGHT_THEME="Adwaita"
GTK_DARK_THEME="Adwaita-dark"

COLOR_SCHEME_PREFERENCE="$1"

# --no-scheme: touch the CLI themes only, never write color-scheme/gtk-theme
# back to dconf. The theme-sync watcher passes it: it reacts to a scheme
# change that already happened, so a write-back is redundant at best and, if
# the watcher read a value older than the sun scheduler's fresh write, it
# would revert that fresh write (the boot race that pins last session's
# theme until the next boundary).
WRITE_SCHEME=1
for arg in "$@"; do
    [[ "$arg" == "--no-scheme" ]] && WRITE_SCHEME=0
done

SED_OPTS=""
OS=$(uname -s)

if [[ "$OS" == "Darwin" ]]; then
    SED_OPTS="-"
fi

# The zellij desktop terminal does not follow the OS light/dark change yet
# (zellij-org/zellij#5911, fix pending in #5921): it never reports the hue to
# the session, so sessions start with an unknown hue — dark by default. Push
# the theme to every running session the way the manual actions do; sessions
# inside terminals that do report their hue get the same value re-asserted,
# harmlessly. The long-running desktop app resolves its options once at
# startup and hands them to every session it creates, overriding config.kdl
# (observed on 0.46.1), so new sessions are covered by the launcher Exec
# rewritten below: `terminal options --explicit-theme-hue` wins over both the
# app's stale options and the config file.
sync_zellij_theme() {
    local action="$1"
    command -v zellij > /dev/null 2>&1 || return 0
    zellij list-sessions -n 2>/dev/null | awk '!/EXITED/' | sed 's/ \[.*//' | while read -r session; do
        [ -n "$session" ] || continue
        zellij --session "$session" action "$action" &> /dev/null
    done
}

if [[ "$COLOR_SCHEME_PREFERENCE" == "dark" ]]; then
    echo "Enabling dark mode..."

    sync_zellij_theme set-dark-theme
    sed -i $SED_OPTS "s/skin:.*/skin: $K9S_DARK_THEME/g" ~/.config/k9s/config.yaml &> /dev/null
    sed -i $SED_OPTS "s/$BAT_LIGHT_THEME/$BAT_DARK_THEME/g" ~/.config/bat/config &> /dev/null
    sed -i $SED_OPTS 's/explicit_theme_hue .*/explicit_theme_hue "dark"/' ~/.config/zellij/config.kdl &> /dev/null
    sed -i $SED_OPTS 's/--explicit-theme-hue light/--explicit-theme-hue dark/g; s/^\(Exec=.*zellij terminal\)\( --[a-z]*\)\?$/\1\2 options --explicit-theme-hue dark/' ~/.local/share/applications/dev.zellij.Zellij.desktop &> /dev/null

    if [[ "$OS" != "Darwin" && "$WRITE_SCHEME" == 1 ]]; then
        dconf write /org/gnome/desktop/interface/color-scheme "'prefer-dark'"
        dconf write /org/gnome/desktop/interface/gtk-theme "'$GTK_DARK_THEME'"
    fi
else
    echo "Enabling light mode..."

    sync_zellij_theme set-light-theme
    sed -i $SED_OPTS "s/skin:.*/skin: $K9S_LIGHT_THEME/g" ~/.config/k9s/config.yaml &> /dev/null
    sed -i $SED_OPTS "s/$BAT_DARK_THEME/$BAT_LIGHT_THEME/g" ~/.config/bat/config &> /dev/null
    sed -i $SED_OPTS 's/explicit_theme_hue .*/explicit_theme_hue "light"/' ~/.config/zellij/config.kdl &> /dev/null
    sed -i $SED_OPTS 's/--explicit-theme-hue dark/--explicit-theme-hue light/g; s/^\(Exec=.*zellij terminal\)\( --[a-z]*\)\?$/\1\2 options --explicit-theme-hue light/' ~/.local/share/applications/dev.zellij.Zellij.desktop &> /dev/null

    if [[ "$OS" != "Darwin" && "$WRITE_SCHEME" == 1 ]]; then
        dconf write /org/gnome/desktop/interface/color-scheme "'prefer-light'"
        dconf write /org/gnome/desktop/interface/gtk-theme "'$GTK_LIGHT_THEME'"
    fi
fi

mkdir -p ~/.cache
echo "$COLOR_SCHEME_PREFERENCE" > ~/.cache/nvim-theme
