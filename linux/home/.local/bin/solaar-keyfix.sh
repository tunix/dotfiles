#!/bin/bash
# MX Keys Mini bekçisi v6
# 1) Klavyenin hidraw düğümü DİNAMİK bulunur (BT yeniden bağlanmada numaralar kayabilir!)
# 2) Düğüm adı VEYA inode değişimi = yeniden bağlanma
# 3) Onarım tek sandbox'ta; doğrulanınca Solaar GUI sessizce yenilenir
APP='io.github.pwr_solaar.solaar'
RUNDIR="${XDG_RUNTIME_DIR:-/run/user/1000}"
STATE="$RUNDIR/solaar-keyfix.node"
PENDING="$RUNDIR/solaar-keyfix.pending"
LOG() { logger -t solaar-keyfix "$1"; }

find_node() {
    grep -l 'MX Keys Mini' /sys/class/hidraw/hidraw*/device/uevent 2>/dev/null \
        | head -n1 | sed 's|.*/\(hidraw[0-9]*\)/device/uevent.*|\1|'
}

# eşzamanlı çalışmayı engelle (dinleyici + timer aynı anda tetiklenebilir)
exec 9>"$RUNDIR/solaar-keyfix.lock"
flock -n 9 || exit 0

NODE=$(find_node)
[ -z "$NODE" ] && exit 0            # klavye bağlı değil/uykuda: dokunma
cur="$NODE:$(stat -c '%i' "/dev/$NODE" 2>/dev/null)"

# 2) yeniden bağlanma tespiti (düğüm adı veya inode değiştiyse)
pending=0
if [ -f "$STATE" ] && [ "$cur" != "$(cat "$STATE" 2>/dev/null)" ]; then
    pending=1
    LOG "klavye yeniden baglandi ($cur), onarim kuyruga alindi"
fi
[ -n "$cur" ] && echo "$cur" > "$STATE" 2>/dev/null
[ -f "$PENDING" ] && pending=1

readstate() { timeout 10 flatpak run --command=solaar "$APP" config 'MX Keys Mini' divert-keys 2>/dev/null; }

if [ "$pending" = 0 ]; then
    state=$(readstate) || exit 0
    [[ "$state" == *divert-keys* ]] || exit 0
    case "$state" in
        *'Emoji:Regular'*|*'Screen Capture:Regular'*|*'Mute Microphone:Regular'*) pending=1 ;;
        *) exit 0 ;;
    esac
fi

# 3) onarım: tek sandbox + doğrulama + GUI yenileme
fixbatch() {
    timeout 30 flatpak run --command=sh "$APP" -c '
solaar config "MX Keys Mini" divert-keys Emoji Diverted >/dev/null 2>&1
solaar config "MX Keys Mini" divert-keys "Screen Capture" Diverted >/dev/null 2>&1
solaar config "MX Keys Mini" divert-keys "Mute Microphone" Diverted >/dev/null 2>&1
solaar config "MX Keys Mini" divert-keys 2>/dev/null'
}
out=$(fixbatch)
if [[ "$out" == *'Emoji:Diverted'* && "$out" == *'Screen Capture:Diverted'* && "$out" == *'Mute Microphone:Diverted'* ]]; then
    LOG "yönlendirme dogrulandi, GUI yenileniyor"
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$RUNDIR/bus"
    flatpak kill "$APP" 2>/dev/null
    sleep 1
    systemd-run --user --unit="solaar-gui-$RANDOM$RANDOM" --collect env \
        WAYLAND_DISPLAY=wayland-0 \
        XDG_SESSION_TYPE=wayland \
        XDG_CURRENT_DESKTOP=GNOME \
        DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" \
        flatpak run "$APP" --window=hide >/dev/null 2>&1 \
        && LOG "GUI yenilendi" || LOG "GUI yenileme BASARISIZ"
    rm -f "$PENDING"
else
    LOG "onarim/dogrulama gecmedi; sonraki turda tekrar denenecek"
fi
exit 0
