"""Test-only DSI proxy: cuts every FPReadExt reply to 256 KB, as a real Time Capsule does.

Usage: short-read-proxy.py <listen port> <AFP server host>
"""
import socket, struct, sys, threading

LIMIT = 262144
listen_port, target = int(sys.argv[1]), (sys.argv[2], 548)
reads = set()

def recv_exact(s, n):
    buf = b""
    while len(buf) < n:
        chunk = s.recv(n - len(buf))
        if not chunk:
            raise EOFError
        buf += chunk
    return buf

def pump(src, dst, from_client):
    try:
        while True:
            header = recv_exact(src, 16)
            flags, cmd, rid, code, length, res = struct.unpack(">BBHiII", header)
            payload = recv_exact(src, length)
            if from_client and flags == 0 and cmd == 2 and payload[:1] == b"\x3c":
                reads.add(rid)
            elif not from_client and flags == 1 and rid in reads:
                reads.discard(rid)
                if len(payload) > LIMIT:
                    payload = payload[:LIMIT]
                    code = 0
                    header = struct.pack(">BBHiII", flags, cmd, rid, code, len(payload), res)
            dst.sendall(header + payload)
    except (EOFError, OSError):
        pass
    finally:
        for s in (src, dst):
            try: s.shutdown(socket.SHUT_RDWR)
            except OSError: pass

server = socket.socket()
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("0.0.0.0", listen_port)); server.listen()
while True:
    client, _ = server.accept()
    upstream = socket.create_connection(target)
    threading.Thread(target=pump, args=(client, upstream, True), daemon=True).start()
    threading.Thread(target=pump, args=(upstream, client, False), daemon=True).start()
