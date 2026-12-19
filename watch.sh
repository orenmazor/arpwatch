#!/bin/bash
set -euo pipefail
umask 077

: "${INTERFACE:?Set INTERFACE to the LAN interface}"
LEARN_MODE=${LEARN_MODE:-false}
RETRY_SECONDS=${RETRY_SECONDS:-60}
case $LEARN_MODE in
    true) echo 'Learning MACs; email and retries are paused' ;;
    false)
        : "${MAIL_TO:?Set MAIL_TO or explicitly set LEARN_MODE=true}"
        msmtp --pretend -- "$MAIL_TO" >/dev/null
        ;;
    *) echo 'LEARN_MODE must be true or false' >&2; exit 1 ;;
esac
[[ $RETRY_SECONDS =~ ^[1-9][0-9]*$ ]] || { echo 'Invalid RETRY_SECONDS' >&2; exit 1; }
touch arp.dat known-macs
mkdir -p pending
shopt -s nullglob

report() {
    local mac=$1 ip=$2 detected host vendor prefix
    detected=$(date -u +%FT%TZ)
    host=$(timeout 3 getent hosts "$ip" | awk 'NR == 1 {print $2}') || host=''
    if [[ -z $host ]]; then
        host=$(timeout 3 arpwatch-mdns "$ip") || host=''
    fi
    prefix=${mac:0:8}
    vendor=''
    if [[ -r /usr/local/share/oui.txt ]]; then
        vendor=$(awk -v prefix="${prefix//:/-}" '
            $1 == toupper(prefix) && $2 == "(hex)" {
                sub(/^.*\(hex\)[[:space:]]+/, ""); sub(/\r$/, ""); print; exit
            }' /usr/local/share/oui.txt)
    fi
    python3 - "$host" "$ip" "$mac" "$vendor" "$detected" <<'PY'
import sys
from email.message import EmailMessage
from html import escape

host, ip, mac, vendor, detected = sys.argv[1:]
if not host.isprintable():
    host = ""
# Only the vendor prefix leaves the network if a client follows the link.
url = f"https://api.macvendors.com/{mac[:8]}"
message = EmailMessage()
message["Subject"] = f"New LAN device: {host or mac}"
fields = {"Hostname": host or "unknown", "IP": ip, "MAC": mac,
          "Vendor": vendor or "unknown", "Detected": detected}
message.set_content("\n".join(f"{k}: {v}" for k, v in fields.items()) + f"\nVendor lookup: {url}")
html = {k: escape(v) for k, v in fields.items()}
html["MAC"] = f'<a href="{url}">{mac}</a>'
message.add_alternative("<br>\n".join(f"{k}: {v}" for k, v in html.items()), subtype="html")
sys.stdout.buffer.write(message.as_bytes())
PY
}

deliver() {
    local mac=$1
    if msmtp --timeout=15 -- "$MAIL_TO" < "pending/$mac"; then
        echo "$mac" >> known-macs
        rm "pending/$mac"
    else
        echo "Mail failed for $mac; queued for retry" >&2
    fi
}

# A new station is a new IP, not necessarily a new MAC. Include reused IPs.
event='^arpwatch: (new station|changed ethernet address|flip flop|new activity) ([0-9.]+) (([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}) '
next_retry=0
arpwatch -dd -p -i "$INTERFACE" 2>&1 |
while true; do
    # Check the deadline even on busy networks; wake up on quiet ones too.
    if (( SECONDS >= next_retry )); then
        if [[ $LEARN_MODE == false ]]; then
            for file in pending/*; do deliver "${file##*/}"; done
        fi
        next_retry=$((SECONDS + RETRY_SECONDS))
    fi
    if IFS= read -r -t "$((next_retry - SECONDS))" line; then
        echo "$line"
    elif (( $? > 128 )); then
        continue
    else
        break
    fi
    [[ $line =~ $event ]] || continue
    ip=${BASH_REMATCH[2]}
    mac=${BASH_REMATCH[3],,}
    if [[ -f pending/$mac ]] || grep -Fxq "$mac" known-macs; then
        continue
    fi
    if [[ $LEARN_MODE == true ]]; then
        echo "$mac" >> known-macs
    else
        report "$mac" "$ip" > pending/.tmp
        mv pending/.tmp "pending/$mac"
        deliver "$mac"
    fi
done
