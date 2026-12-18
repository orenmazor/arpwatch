"""Replay mDNS records without opening a socket."""
from ipaddress import IPv4Address
from unittest.mock import patch

from zeroconf import DNSAddress, DNSPointer

from mdns import SERVICES, resolve

ip = IPv4Address('192.0.2.3')
reverse = DNSPointer(ip.reverse_pointer + '.', 12, 1, 120, 'desktop.local.')
service = DNSPointer(SERVICES, 12, 1, 120, '_esphomelib._tcp.local.')
sensor = DNSAddress('sensor.local.', 1, 1, 120, ip.packed)
other = DNSAddress('other.local.', 1, 1, 120, IPv4Address('192.0.2.4').packed)

with patch('mdns.query', return_value=[reverse]):
    assert resolve(None, ip) == 'desktop.local.'
with patch('mdns.query', side_effect=[[service], [other, sensor]]):
    assert resolve(None, ip) == 'sensor.local.'
with patch('mdns.query', side_effect=[[service], [other]]):
    assert resolve(None, ip) is None
