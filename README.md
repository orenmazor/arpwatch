# arpwatch: first-seen MAC notifications

Run one instance on a Linux host on the LAN. It observes IPv4 ARP on one interface, not Wi-Fi associations or other VLANs. Private MAC rotation can look like a new device. This does not block network access.

```sh
bash test.sh
podman build -t arpwatch:local .
podman run --rm --network none --cap-drop ALL -v "$PWD:/tests:ro" \
  --entrypoint bash arpwatch:local /tests/test.sh
```

GitHub Actions tests pull requests and publishes `ghcr.io/orenmazor/arpwatch:<full-commit-sha>` from `main`.

Rootless Podman works for builds and isolated tests. Live capture on a host interface requires `NET_RAW` in the host network namespace; a rootless container cannot grant itself that permission. The example below assumes a rootful runtime with the image already built or pulled.

Start with `LEARN_MODE=true` to learn existing devices without sending mail. Replace `eth0` with the host's LAN interface. Keep the same named volume across restarts.

```sh
docker run --rm --network host --cap-drop ALL --cap-add NET_RAW \
  --security-opt no-new-privileges --read-only \
  -v arpwatch-data:/var/lib/arpwatch -e INTERFACE=eth0 \
  -e LEARN_MODE=true arpwatch:local
```

Once the baseline is representative, stop that instance and **replace** `-e LEARN_MODE=true` with:

```sh
-e MAIL_TO=you@example.org -v /absolute/path/to/msmtprc:/etc/msmtprc:ro
```

Mount a private, root-readable msmtp config with a default account, sender, SMTP host, port, TLS and credentials. Keep it outside the repository. Without explicit learning mode, startup requires `MAIL_TO` and checks the local account with `msmtp --pretend`. This does not authenticate to the server or test delivery.

The subject uses the hostname when available, otherwise the MAC. Each alert includes the MAC, IPv4 address, UTC detection time, hostname and vendor. The HTML email links the MAC to a MACVendors lookup; plain text includes the URL. Only the first three bytes are in the URL, so smaller vendor assignments may not resolve. The notifier does not call MACVendors, but mail scanners may follow the link. A device asleep during baseline can still trigger a first-seen alert.

If reverse DNS fails, the container sends a unicast mDNS query to the new device on UDP 5353. It asks for the reverse name and advertised service types, then checks service replies for a matching IPv4 address. Some devices only answer multicast or don't advertise names. Missing names and vendors show as `unknown`.

Vendor lookup uses the IEEE MA-L registry downloaded over HTTPS when building the image. No device addresses are sent to IEEE. Use `podman build --no-cache` to refresh a cached copy. Updating the image does not resend alerts for known devices.

Messages are saved under `pending/` on the data volume before delivery. Failed submissions are retried on startup and every `RETRY_SECONDS` (default 60), even on a quiet LAN. Learning mode pauses retries. A crash after SMTP acceptance but before the file is removed can cause a duplicate.

`arp.dat` tracks IP/MAC pairs. `known-macs` suppresses duplicate email when a device changes IP. The process needs a raw socket, not privileged mode. Host networking plus NET_RAW also permits packet injection if the container is compromised.
