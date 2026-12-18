FROM docker.io/library/ubuntu:24.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      arpwatch ca-certificates msmtp python3-zeroconf tini \
 && chown root:root /var/lib/arpwatch \
 && rm -rf /var/lib/apt/lists/*

# Fetch the public registry at build time, never send device MACs to a lookup API.
RUN python3 -c 'from urllib.request import Request, urlopen; \
    req = Request("https://standards-oui.ieee.org/oui/oui.txt", headers={"User-Agent": "arpwatch OUI update (https://github.com/orenmazor/arpwatch)"}); \
    open("/usr/local/share/oui.txt", "wb").write(urlopen(req, timeout=30).read())' \
 && test "$(grep -c '(hex)' /usr/local/share/oui.txt)" -gt 30000

WORKDIR /var/lib/arpwatch
COPY --chmod=755 mdns.py /usr/local/bin/arpwatch-mdns
COPY --chmod=755 watch.sh /usr/local/bin/watch.sh
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/usr/local/bin/watch.sh"]
