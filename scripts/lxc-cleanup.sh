#!/usr/bin/env bash
set -o pipefail

readonly SCRIPT_VERSION="1.3.1"

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: Run as root."
    exit 1
fi

# Measure the net change on / before rounding for display.
root_used_bytes() {
    LC_ALL=C df -B1 --output=used / | awk 'NR == 2 {print $1}'
}

format_bytes() {
    LC_ALL=C awk -v size="$1" 'BEGIN {
        split("B KiB MiB GiB TiB PiB EiB", unit)
        i = 1
        while (size >= 1024 && i < 7) {
            size /= 1024
            i++
        }
        printf "%.4g %s", size, unit[i]
    }'
}

used_before=$(root_used_bytes) || used_before=""
DISK_BEFORE=$(df -h / | awk 'NR==2 {print $3 " / " $2 " (" $5 " used)"}')
CACHE_BEFORE="N/A"
CACHE_AFTER="N/A"
IMAGE_RECLAIMED="N/A"
CACHE_RECLAIMED="N/A"

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    CACHE_BEFORE=$(docker system df --format '{{.Type}}|{{.Size}}' | awk -F'|' '$1=="Build Cache" {print $2}')
fi

apt-get clean >/dev/null
apt-get autoclean -y >/dev/null

# Keep successful package hooks quiet and report failures.
apt_status=0
apt_output=$(LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y 2>&1) || {
    apt_status=$?
    printf 'APT autoremove failed (exit %s)\n%s\n' "$apt_status" "$apt_output" >&2
}
# Use APT's own estimate so other filesystem activity is excluded.
APT_RECLAIMED="N/A"
if [ "$apt_status" -eq 0 ]; then
    APT_RECLAIMED=$(awk '
        /^After this operation, .* of disk space will be freed[.]/ {
            sub(/^After this operation, /, "")
            sub(/ of disk space will be freed.*/, "")
            amount=$0
        }
        /^[[:space:]]*Freed space:/ {
            sub(/^[[:space:]]*Freed space:[[:space:]]*/, "")
            amount=$0
        }
        /(^|[ ,])0 to remove([, ]|$)|Removing: 0([, ]|$)/ { none=1 }
        END {
            if (amount != "") print amount
            else if (none) print "0 B"
            else print "N/A"
        }
    ' <<< "$apt_output")
fi
unset apt_output

if command -v dpkg >/dev/null 2>&1; then
    dpkg -l | awk '/^rc/ {print $2}' | while read -r pkg; do
        dpkg --purge "$pkg" >/dev/null
    done
fi

if command -v journalctl >/dev/null 2>&1; then
    journalctl --quiet --rotate
    journalctl --quiet --vacuum-time=7d
fi

if command -v systemd-tmpfiles >/dev/null 2>&1; then
    # Hide only the known duplicate lock-directory entry on Debian.
    systemd-tmpfiles --clean 2>&1 >/dev/null |
        sed -E '/^.*legacy[.]conf:[0-9]+: Duplicate line for path "\/run\/lock", ignoring[.]$/d' >&2
fi

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    IMAGE_OUTPUT=$(docker image prune -a -f)
    IMAGE_RECLAIMED=$(echo "$IMAGE_OUTPUT" | sed -n 's/^Total reclaimed space: //p' | tail -1)
fi

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    CACHE_OUTPUT=$(docker builder prune -a -f)
    CACHE_RECLAIMED=$(echo "$CACHE_OUTPUT" | sed -n -e 's/^Total reclaimed space: //p' -e 's/^Total:[[:space:]]*//p' | tail -1)
fi

used_after=$(root_used_bytes) || used_after=""
total_reclaimed="N/A"
if [[ $used_before =~ ^[0-9]+$ && $used_after =~ ^[0-9]+$ ]]; then
    delta=$((used_before - used_after))
    if (( delta < 0 )); then
        growth=$(format_bytes "$((-delta))")
        total_reclaimed="0 B (usage increased by $growth)"
    else
        total_reclaimed=$(format_bytes "$delta")
    fi
fi

DISK_AFTER=$(df -h / | awk 'NR==2 {print $3 " / " $2 " (" $5 " used)"}')

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    CACHE_AFTER=$(docker system df --format '{{.Type}}|{{.Size}}' | awk -F'|' '$1=="Build Cache" {print $2}')
fi

echo "========= LXC CLEANUP v${SCRIPT_VERSION} ========="
echo "APT autoremove reclaimed: $APT_RECLAIMED"
echo "Docker reclaimed space: ${IMAGE_RECLAIMED:-N/A} (images) + ${CACHE_RECLAIMED:-N/A} (cache)"
echo "Disk space before: ${DISK_BEFORE}"
echo "Disk space after:  ${DISK_AFTER}"
echo "Docker build cache before: ${CACHE_BEFORE:-N/A}"
echo "Docker build cache after:  ${CACHE_AFTER:-N/A}"
echo "Total disk space reclaimed: $total_reclaimed"
echo "====================================="
exit "$apt_status"
