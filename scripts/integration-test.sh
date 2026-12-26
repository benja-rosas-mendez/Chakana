#!/bin/sh
# Runs Chakana against a local Netatalk AFP server with SRP sign-in, directly and through
# a proxy that cuts read replies to 256 KB as a real Time Capsule does. Needs Docker.
set -eu
cd "$(dirname "$0")/.."
PASS='test-Ñandú 2026'
docker network create chakana-net >/dev/null 2>&1 || true
docker rm -f chakana-afp chakana-proxy >/dev/null 2>&1 || true
docker run -d --name chakana-afp --network chakana-net -e AFP_USER=tester -e AFP_GROUP=afpusers \
    -e AFP_PASS="$PASS" -e SHARE_NAME=Data netatalk/netatalk >/dev/null
docker run -d --name chakana-proxy --network chakana-net -v "$PWD/scripts:/p:ro" python:3.13-slim \
    python -I /p/short-read-proxy.py 548 chakana-afp >/dev/null
trap 'docker rm -f chakana-afp chakana-proxy >/dev/null 2>&1' EXIT
sleep 10
# Leftovers from an interrupted copy and test, plus a file that merely looks similar.
docker exec chakana-afp sh -c 'cd /mnt/afpshare && touch .chakana-test-old .chakana-1234.partial .chakana-keep.txt'
docker run --rm --network chakana-net -v "$PWD:/w" -w /w -e CHAKANA_PASSWORD="$PASS" swift:6.0-noble sh -ec '
    swift build --scratch-path .build-linux
    C=.build-linux/debug/chakana
    for host in chakana-afp chakana-proxy; do
        echo "== $host"
        $C info $host
        $C test $host Data --user tester --mb 20
        head -c 3000001 /dev/urandom > /tmp/sample-$host.bin
        $C put $host Data /tmp/sample-$host.bin "" --user tester
        $C get $host Data sample-$host.bin /tmp/back.bin --user tester
        cmp /tmp/sample-$host.bin /tmp/back.bin && echo "identical"
        rm /tmp/back.bin
        if $C put $host Data /tmp/sample-$host.bin "" --user tester; then echo "overwrote!"; exit 1; fi
        $C cleanup $host Data --user tester
        CHAKANA_PASSWORD=wrong $C volumes $host --user tester && exit 1 || echo "wrong password refused"
    done
'
docker exec chakana-afp sh -c 'test -e /mnt/afpshare/.chakana-keep.txt && ! test -e /mnt/afpshare/.chakana-test-old && ! test -e /mnt/afpshare/.chakana-1234.partial' \
    || { echo "cleanup removed the wrong files"; exit 1; }
echo "All integration checks passed."
