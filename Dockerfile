FROM docker.io/library/ubuntu:24.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      arpwatch ca-certificates ieee-data msmtp tini \
 && chown root:root /var/lib/arpwatch \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /var/lib/arpwatch
COPY --chmod=755 watch.sh /usr/local/bin/watch.sh
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/usr/local/bin/watch.sh"]
