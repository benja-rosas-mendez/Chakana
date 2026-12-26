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
        set +e; $C put $host Data /tmp/sample-$host.bin "" --user tester; status=$?; set -e
        [ $status -eq 2 ] || { echo "expected the existing file to be skipped"; exit 1; }
        # Renaming: a free name works, a taken name is refused and both files stay intact.
        head -c 1000 /dev/urandom > /tmp/other-$host.bin
        $C put $host Data /tmp/other-$host.bin "" --user tester
        $C rename $host Data sample-$host.bin "renamed $host ñ.bin" --user tester
        set +e; $C rename $host Data other-$host.bin "renamed $host ñ.bin" --user tester; status=$?; set -e
        [ $status -ne 0 ] || { echo "rename replaced an existing file"; exit 1; }
        $C get $host Data "renamed $host ñ.bin" /tmp/back.bin --user tester
        cmp /tmp/sample-$host.bin /tmp/back.bin && rm /tmp/back.bin
        $C get $host Data other-$host.bin /tmp/back.bin --user tester
        cmp /tmp/other-$host.bin /tmp/back.bin && rm /tmp/back.bin
        $C rename $host Data "renamed $host ñ.bin" "Renamed $host Ñ.bin" --user tester
        echo "rename ok"
        # Whole folders, with nested folders, accented names and an empty file.
        rm -rf /tmp/tree /tmp/back && mkdir -p "/tmp/tree/Fotos $host/Año 2026/vacía" /tmp/back
        head -c 600000 /dev/urandom > "/tmp/tree/Fotos $host/uno.jpg"
        head -c 1300000 /dev/urandom > "/tmp/tree/Fotos $host/Año 2026/dos ñandú.mov"
        : > "/tmp/tree/Fotos $host/Año 2026/vacío.txt"
        $C put $host Data "/tmp/tree/Fotos $host" "" --user tester
        set +e; $C put $host Data "/tmp/tree/Fotos $host" "" --user tester; status=$?; set -e
        [ $status -eq 2 ] || { echo "expected the second folder copy to skip everything"; exit 1; }
        $C get $host Data "Fotos $host" /tmp/back --user tester
        diff -r "/tmp/tree/Fotos $host" "/tmp/back/Fotos $host"
        test -d "/tmp/back/Fotos $host/Año 2026/vacía"
        echo "folder identical"
        # Deleting needs --yes, removes the whole folder, and leaves everything else alone.
        set +e; $C delete $host Data "Fotos $host" --user tester; status=$?; set -e
        [ $status -ne 0 ] || { echo "delete ran without --yes"; exit 1; }
        $C ls $host Data "Fotos $host/Año 2026" --user tester >/dev/null
        $C delete $host Data "Fotos $host" --user tester --yes
        set +e; $C ls $host Data "Fotos $host" --user tester; status=$?; set -e
        [ $status -ne 0 ] || { echo "the folder is still there"; exit 1; }
        $C ls $host Data --user tester | grep -q "other-$host.bin" || { echo "delete removed too much"; exit 1; }
        echo "delete ok"
        $C cleanup $host Data --user tester
        CHAKANA_PASSWORD=wrong $C volumes $host --user tester && exit 1 || echo "wrong password refused"
    done
'
docker exec chakana-afp sh -c 'test -e /mnt/afpshare/.chakana-keep.txt && ! test -e /mnt/afpshare/.chakana-test-old && ! test -e /mnt/afpshare/.chakana-1234.partial' \
    || { echo "cleanup removed the wrong files"; exit 1; }
echo "All integration checks passed."
