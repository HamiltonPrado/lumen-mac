#!/usr/bin/env python3
"""TV simulada para testar "Ver na TV" sem televisão: imita a parte do YouTube que a app usa.

  python3 Tests/fake-tv.py 8899
  TL_TEST_LOUNGE=http://127.0.0.1:8899/api/lounge  (na app de testes)

/tv?cmd=pause|play|video&id=a,b|ad|close|expire|alone|quiet|late  faz o que alguém faria na própria TV; /tv?cmd=state mostra o estado.
"""
import json, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

lock = threading.Condition()
DURATION = 60.0
tv = dict(ids=[], index=0, pos=0.0, at=time.time(), state=-1, volume=40, ad=False)
events, log = [], []
session = dict(n=0, sid=None, quiet=False, late=False)


def now():
    return min(DURATION, tv["pos"] + (time.time() - tv["at"] if tv["state"] == 1 else 0))


def emit(name, data):
    events.append((len(events) + 10, name, data))
    lock.notify_all()


def video():
    return tv["ids"][tv["index"]] if tv["ids"] else ""


def info(state=None):
    return dict(currentTime=str(round(now(), 2)), duration=str(DURATION), state=str(tv["state"] if state is None else state))


def set_state(state, pos=None):
    tv["pos"] = now() if pos is None else pos
    tv["at"], tv["state"] = time.time(), state
    emit("onStateChange", info())


def around():
    return dict(hasPrevious=str(tv["index"] > 0).lower(), hasNext=str(tv["index"] + 1 < len(tv["ids"])).lower())


def start(pos=0.0):
    tv.update(pos=pos, at=time.time(), state=3)
    emit("onHasPreviousNextChanged", around())
    emit("nowPlaying", dict(info(), videoId=video()))
    threading.Timer(0.4, lambda: locked(lambda: set_state(1))).start()


def locked(f):
    with lock:
        f()


def clock():
    while True:
        time.sleep(0.2)
        with lock:
            if tv["state"] == 1 and now() >= DURATION:
                set_state(0, DURATION)
                if tv["index"] + 1 < len(tv["ids"]):
                    tv["index"] += 1
                    start()


def command(name, a):
    log.append(name)
    if name == "setPlaylist":
        emit("nowPlaying", dict(info(), videoId=video()))   # atraso real: ainda anuncia o vídeo anterior
        tv.update(ids=a["videoIds"].split(","), index=int(a["currentIndex"]))
        start(float(a["currentTime"]))
    elif name == "getNowPlaying": emit("nowPlaying", dict(info(), videoId=video()))
    elif name in ("pause", "play") and session["late"]:   # um aviso antigo chega depois do comando
        emit("onStateChange", info()); set_state(2 if name == "pause" else 1)
    elif name == "pause": set_state(2)
    elif name == "play": set_state(1)
    elif name == "seekTo": set_state(tv["state"], float(a["newTime"]))
    elif name == "skipAd": set_state(1)
    elif name in ("next", "previous"):
        tv["index"] = max(0, min(len(tv["ids"]) - 1, tv["index"] + (1 if name == "next" else -1)))
        start()
    elif name == "setPlaybackSpeed":
        emit("onPlaybackSpeedChanged", dict(playbackSpeed=a["playbackSpeed"]))
    elif name == "setSubtitlesTrack":
        emit("onSubtitlesTrackChanged", {k: a.get(k, "") for k in ("videoId", "languageCode", "kind")})
    elif name in ("dpadCommand", "setAudioTrack"): log[-1] = f"{name}:{a.get('key') or a.get('audioTrackId')}"
    elif name == "setVolume":
        tv["volume"] = int(a["volume"])
        emit("onVolumeChanged", dict(volume=str(tv["volume"]), muted="false"))


def frame(items):
    text = json.dumps([[i, [n] + ([d] if d is not None else [])] for i, n, d in items], ensure_ascii=False)
    return f"{len(text)}\n{text}\n".encode()


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass

    def reply(self, code, body, kind="application/json"):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_POST(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        f = {k: v[0] for k, v in parse_qs(self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()).items()}
        if u.path.endswith("get_lounge_token_batch"): return self.reply(200, dict(screens=[dict(screenId=f["screen_ids"], loungeToken="tok")]))
        if u.path.endswith("get_screen_availability"): return self.reply(200, dict(screens=[dict(loungeToken="tok", status="online")]))
        with lock:
            if "SID" not in q:
                session["rid"] = int(q["RID"]); session["n"] += 1; session["sid"] = f"sid{session['n']}"; log.append("connect")
                base = [(0, "c", session["sid"]), (1, "S", "g1"), (2, "loungeStatus", dict(devices="[]"))]
                base.append((3, "nowPlaying", dict(info(), videoId=video()) if tv["ids"] and not session["quiet"] else {}))
                base.append((5, "onHasPreviousNextChanged", around()))
                base.append((4, "onVolumeChanged", dict(volume=str(tv["volume"]), muted="false")))
                del events[:]
                return self.reply(200, frame(base), "text/plain")
            if q["SID"] != session["sid"]: return self.reply(400, b"Unknown SID", "text/plain")
            if int(q["RID"]) != session["rid"] + 1:   # como o YouTube: os números não podem ter saltos
                session["sid"] = None; lock.notify_all(); log.append("RID_OUTSIDE_WINDOW")
                return self.reply(401, b"RID_OUTSIDE_WINDOW", "text/plain")
            session["rid"] += 1
            if q.get("TYPE") == "terminate": log.append("terminate")
            for i in range(int(f.get("count", 0))):
                p = f"req{i}_"
                command(f[p + "_sc"], {k[len(p):]: v for k, v in f.items() if k.startswith(p)})
            return self.reply(200, b"[]", "text/plain")

    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path == "/tv":
            with lock:
                c = q.get("cmd")
                if c == "pause": set_state(2)
                elif c == "play": set_state(1)
                elif c == "video": tv.update(ids=q["id"].split(","), index=0); start()
                elif c == "ad": set_state(1081); emit("adPlaying", dict(isSkipEnabled="true", currentTime="1", duration="15"))
                elif c in ("quiet", "late"): session[c] = True
                elif c == "alone": tv.update(ids=tv["ids"][tv["index"]:][:1], index=0); emit("onHasPreviousNextChanged", around())   # sem lista
                elif c == "close": emit("loungeScreenDisconnected", dict(reason="disconnectedByUserScreenInitiated"))
                elif c == "expire": session["sid"] = None; lock.notify_all()
                return self.reply(200, dict(state=tv["state"], pos=round(now(), 1), video=video(), list=tv["ids"], volume=tv["volume"], log=log))
        sid, last = q.get("SID"), int(q.get("AID", 0))
        if sid != session["sid"]: return self.reply(400, b"Unknown SID", "text/plain")
        self.send_response(200); self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("X-Content-Type-Options", "nosniff")   # como o YouTube; sem isto o macOS segura os primeiros 512 bytes
        self.send_header("Transfer-Encoding", "chunked"); self.end_headers()
        while True:
            with lock:
                lock.wait_for(lambda: sid != session["sid"] or any(e[0] > last for e in events), timeout=20)
                if sid != session["sid"]: break
                news = [e for e in events if e[0] > last]
            data = frame(news) if news else frame([(last, "noop", None)])
            if news: last = news[-1][0]
            try:   # partido ao meio, como na rede
                for part in (data[:9], data[9:]):
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(part), part)); self.wfile.flush(); time.sleep(0.02)
            except OSError: return
        self.wfile.write(b"0\r\n\r\n")


threading.Thread(target=clock, daemon=True).start()
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8899), H).serve_forever()
