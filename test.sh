#!/bin/bash
# No network access or real email required.
set -euo pipefail
script=$(realpath "$(dirname "$0")/watch.sh")
if [[ $PWD == /var/lib/arpwatch ]]; then
    test -w .
    command -v arpwatch msmtp tini arpwatch-mdns
    test -s /usr/local/share/oui.txt
    python3 -B "$(dirname "$0")/test_mdns.py"
    script=/usr/local/bin/watch.sh
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
unset MAIL_TO LEARN_MODE
export INTERFACE=test MAIL_CONFIG=valid
arpwatch() {
    cat events
    if [[ -n ${IDLE:-} ]]; then sleep "$IDLE"; fi
}
msmtp() {
    if [[ $1 == --pretend ]]; then [[ $MAIL_CONFIG == valid ]]; return; fi
    if [[ -f offline ]]; then rm offline; return 75; fi
    cat >> sent
}
printf '%s\n' '#!/bin/sh' '[ "$2" = 192.0.2.2 ] && echo 192.0.2.2 test-device' > getent
printf '%s\n' '#!/bin/sh' 'case "$1" in 192.0.2.3) echo test-sensor.local;; 192.0.2.5) echo "a<b.local";; esac' > arpwatch-mdns
chmod +x getent arpwatch-mdns
export PATH="$work:$PATH"
export -f arpwatch msmtp

printf 'arpwatch: new station 192.0.2.1 02:00:00:00:00:01 test\n' > events
if bash "$script"; then exit 1; fi
export MAIL_TO=test@example.invalid
if MAIL_CONFIG=invalid bash "$script"; then exit 1; fi
LEARN_MODE=true bash "$script"
[[ ! -e sent ]]

cat > events <<'EOF'
arpwatch: new station 192.0.2.2 02:00:00:00:00:01 test
arpwatch: changed ethernet address 192.0.2.2 00:00:0c:00:00:02 (02:00:00:00:00:01) test
arpwatch: flip flop 192.0.2.2 02:00:00:00:00:01 (00:00:0c:00:00:02) test
EOF
touch offline
bash "$script"
[[ ! -e sent ]]
cp pending/00:00:0c:00:00:02 original
bash "$script"
bash "$script"
cmp original sent
grep -Fx 'Hostname: test-device' sent
grep -Fx 'IP: 192.0.2.2' sent
grep -Fx 'MAC: 00:00:0c:00:00:02' sent
grep -E '^Detected: [0-9-]+T[0-9:]+Z$' sent
if [[ -f /usr/local/share/oui.txt ]]; then grep -i '^Vendor: Cisco' sent; fi

# A transient failure must recover even if there are no more ARP events.
printf 'arpwatch: new station 192.0.2.3 88:13:bf:00:00:03 test\n' > events
touch offline
RETRY_SECONDS=1 IDLE=3 bash "$script"
grep -Fx 'MAC: 88:13:bf:00:00:03' sent
grep -Fx 'Hostname: test-sensor.local' sent
if [[ -f /usr/local/share/oui.txt ]]; then grep -i '^Vendor: Espressif' sent; fi
[[ $(grep -c '^Subject:' sent) == 2 ]]
grep -Fx 'Subject: New LAN device: test-sensor.local' sent

printf 'arpwatch: new station 192.0.2.4 02:00:00:00:00:04 test\n' > events
printf 'arpwatch: new station 192.0.2.5 02:00:00:00:00:05 test\n' >> events
bash "$script"
grep -Fx 'Subject: New LAN device: 02:00:00:00:00:04' sent
grep -F 'Hostname: a&lt;b.local' sent
python3 - <<'PY'
from email import policy
from email.parser import BytesParser

with open("original", "rb") as source:
    mail = BytesParser(policy=policy.default).parse(source)
assert mail["Subject"] == "New LAN device: test-device"
url = "https://api.macvendors.com/00:00:0c"
assert url in mail.get_body(("plain",)).get_content()
assert f'<a href="{url}">00:00:0c:00:00:02</a>' in mail.get_body(("html",)).get_content()
PY
