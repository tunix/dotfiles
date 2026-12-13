#!/bin/bash
# BlueZ dinleyici: MX Keys Mini baglandiginda keyfix'i tetikler (system bus uzerinden)
# NOT: PATH'teki gdbus Homebrew'un olabilir (derleme zamani soket yolu yanlis) —
# sistem ikilisi + acik adres kullaniliyor.
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=/run/dbus/system_bus_socket"
GDBUS=/usr/bin/gdbus

KEYFIX="$HOME/.local/bin/solaar-keyfix.sh"
LOG() { logger -t solaar-keyfix-listener "$1"; }

# MX Keys Mini'nin MAC'ini ogren; bulunamazsa filtresiz mod (her BT baglanisi tetikler)
MAC=$(bluetoothctl devices 2>/dev/null | grep -i 'MX Keys Mini' | awk '{print $2}' | head -n 1)
PAT=""
[ -n "$MAC" ] && PAT="dev_$(printf '%s' "$MAC" | tr ':' '_')"
LOG "dinleyici basladi (hedef: ${MAC:-filtresiz mod})"

stdbuf -oL "$GDBUS" monitor --system --dest org.bluez 2>/dev/null | while read -r line; do
    # ornek satir: /org/bluez/hci0/dev_XX: org.freedesktop.DBus.Properties.PropertiesChanged ('org.bluez.Device1', {'Connected': <true>}, @as [])
    echo "$line" | grep -q "org.bluez.Device1.*Connected.*<true>" || continue
    [ -n "$PAT" ] && ! echo "$line" | grep -q "$PAT" && continue
    LOG "baglanma algilandi, keyfix tetikleniyor"
    # hidraw node'unun olusmasini bekle (en fazla ~3 sn)
    for i in 1 2 3 4 5 6; do grep -qs 'MX Keys Mini' /sys/class/hidraw/hidraw*/device/uevent 2>/dev/null && break; sleep 0.5; done
    "$KEYFIX" </dev/null >/dev/null 2>&1 &
done
