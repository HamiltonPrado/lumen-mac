#!/usr/bin/env python3
"""Android TV simulada (Google Cast), só visível neste Mac. Junta-se à fake-tv.py, que faz de YouTube:

  python3 Tests/fake-tv.py 8899 & python3 Tests/fake-cast.py 8010
  TL_TEST_GCAST=1 TL_TEST_CASTSIM=1 TL_TEST_LOUNGE=http://127.0.0.1:8899/api/lounge  (na app de testes)

Começa com o YouTube fechado; responde sem screenId à primeira pergunta, como uma TV ainda a abrir a app.
"""
import json, signal, socket, ssl, struct, subprocess, sys, tempfile, threading, time

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8010
state = dict(open=False, asked=0)


def varint(n):
    out = b""
    while n > 127: out += bytes([n & 127 | 128]); n >>= 7
    return out + bytes([n])


def pack(src, dst, ns, obj):
    body = b"\x08\x00"
    for f, t in ((2, src), (3, dst), (4, ns)): body += bytes([f << 3 | 2]) + varint(len(t)) + t.encode()
    p = json.dumps(obj).encode()
    body += b"\x28\x00\x32" + varint(len(p)) + p
    return struct.pack(">I", len(body)) + body


def unpack(b):
    i, out = 0, {}
    def num():
        nonlocal i
        v = s = 0
        while True:
            c = b[i]; i += 1; v |= (c & 127) << s; s += 7
            if c < 128: return v
    while i < len(b):
        k = num()
        if k & 7 == 0: num()
        else: n = num(); out[k >> 3] = b[i:i + n].decode(); i += n
    return out


def exactly(c, n):
    d = b""
    while len(d) < n:
        x = c.recv(n - len(d))
        if not x: raise EOFError
        d += x
    return d


def serve(c):
    def status(rid=0):
        apps = [dict(appId="233637DE", transportId="web-7", displayName="YouTube")] if state["open"] else []
        send("receiver-0", "urn:x-cast:com.google.cast.receiver", dict(type="RECEIVER_STATUS", requestId=rid, status=dict(applications=apps)))
    def send(src, ns, o): c.sendall(pack(src, "sender-0", ns, o))
    connected = set()
    try:
        send("receiver-0", "urn:x-cast:com.google.cast.tp.heartbeat", dict(type="PING"))
        while True:
            m = unpack(exactly(c, struct.unpack(">I", exactly(c, 4))[0])); o = json.loads(m[6])
            print("CAST", m[3], o["type"], flush=True)
            if o["type"] == "CONNECT": connected.add(m[3])
            elif m[3] not in connected and o["type"] != "PONG": print("CAST ERRO: sem CONNECT antes", flush=True)
            elif o["type"] == "GET_STATUS": status(o["requestId"])
            elif o["type"] == "LAUNCH": status(o["requestId"]); time.sleep(1); state["open"] = True; status()
            elif o["type"] == "getMdxSessionStatus":
                state["asked"] += 1
                send("web-7", m[4], dict(type="mdxSessionStatus", data=dict(screenId="sim") if state["asked"] > 1 else {}))
    except (EOFError, OSError): print("CAST fechou", flush=True)


tmp = tempfile.mkdtemp()
subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=teste",
                "-keyout", tmp + "/k.pem", "-out", tmp + "/c.pem"], check=True, stderr=subprocess.DEVNULL)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(tmp + "/c.pem", tmp + "/k.pem")
ads = [subprocess.Popen(["dns-sd", "-i", "lo0", "-P", name, "_googlecast._tcp", "local", str(port), "lumen-teste.local", "127.0.0.1",
                         "fn=" + fn, "ca=" + ca], stdout=subprocess.DEVNULL)
       for name, fn, ca in (("lumen-teste", "Android de teste", "264709"), ("lumen-coluna", "Coluna", "199172"))]
signal.signal(signal.SIGTERM, lambda *_: sys.exit())   # para tirar os anúncios da rede ao fechar
s = socket.create_server(("127.0.0.1", port))
try:
    while True:
        try: c = ctx.wrap_socket(s.accept()[0], server_side=True)
        except (ssl.SSLError, OSError) as e: print("CAST tls", e, flush=True); continue
        threading.Thread(target=serve, args=(c,), daemon=True).start()
finally:
    for a in ads: a.terminate()
