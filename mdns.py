#!/usr/bin/python3
"""Resolve one LAN peer via unicast mDNS (RFC 6762 section 5.5)."""
import socket
import sys
from ipaddress import IPv4Address

from zeroconf import DNSAddress, DNSIncoming, DNSOutgoing, DNSPointer, DNSQuestion

SERVICES = "_services._dns-sd._udp.local."
PTR, IN = 12, 1


def query(peer, names):
    request = DNSOutgoing(0, multicast=False)
    for name in names:
        request.add_question(DNSQuestion(name, PTR, IN))
    peer.send(request.packets()[0])
    return DNSIncoming(peer.recv(9000)).answers()


def resolve(peer, ip):
    reverse = ip.reverse_pointer + "."
    records = query(peer, [reverse, SERVICES])
    services = []
    for record in records:
        if not isinstance(record, DNSPointer):
            continue
        if record.name == reverse:
            return record.alias
        if record.name == SERVICES and record.alias.endswith(("._tcp.local.", "._udp.local.")):
            services.append(record.alias)

    # ESPHome and similar devices advertise A records with their service replies
    # but may not publish a reverse PTR. Only accept an address matching this peer.
    if services:
        for record in query(peer, services[:8]):
            if isinstance(record, DNSAddress) and record.address == ip.packed:
                return record.name
    return None


if __name__ == "__main__":
    ip = IPv4Address(sys.argv[1])
    if ip.is_unspecified or ip.is_multicast or ip.is_loopback or ip.is_reserved:
        sys.exit(0)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
        peer.settimeout(1)
        try:
            peer.connect((str(ip), 5353))
            name = resolve(peer, ip)
        except OSError:
            sys.exit(0)
        if name and name.isprintable() and name.lower().endswith(".local."):
            print(name.rstrip("."))
