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
printf '%s\n' '#!/bin/sh' 'echo test-sensor.local' > arpwatch-mdns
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
