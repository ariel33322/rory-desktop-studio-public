#!/bin/sh
# Fixed six-line record consumed by the dock. MPRIS data remains local.
set -eu
player=$(playerctl -l 2>/dev/null | head -n 1)
if [ -z "$player" ]; then
    printf '0\n'
    exit 0
fi
metadata() {
    playerctl -p "$player" metadata "$1" 2>/dev/null | tr '\r\n' ' '
}
status=$(playerctl -p "$player" status 2>/dev/null || printf 'Stopped')
art=$(metadata mpris:artUrl)
# MPRIS art is optional. Do not cause an HTTP fetch from the dock.
case "$art" in file://*) ;; *) art=;; esac
printf '1\n%s\n%s\n%s\n%s\n%s\n' "$player" "$status" "$(metadata xesam:title)" "$(metadata xesam:artist)" "$art"
