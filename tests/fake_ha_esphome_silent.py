#!/usr/bin/env python3
"""The ESPHome API's four places (proto_esphome.c clients) against build/hassmic-host: connections that send nothing, or
a byte now and then, give them up by themselves, and Home Assistant gets in; a link that was made may be silent for as
long as it likes.  Plain sockets, no aioesphomeapi: what it would never send is the point."""
import os, socket, subprocess, sys, tempfile, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API, API2, PLACES = 16971, 16975, 4         # a second Echo for what takes its time, meanwhile
LATE = 45                                   # the Echo gives them 20 s; on a loaded CI runner it may notice late, never not at all
HELLO, HELLO_ANSWER, PING, PONG = 1, 2, 7, 8


def check(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond: check.failed = True
check.failed = False


def said(d, what, secs=15):
    """whether the Echo of state folder D logs WHAT within SECS"""
    end = time.monotonic() + secs
    while time.monotonic() < end:
        with open(os.path.join(d, "log")) as f:
            if what in f.read(): return True
        time.sleep(0.05)
    return False


def held(s):
    """whether the Echo still keeps S, which has sent nothing: a connection refused is closed at once"""
    s.settimeout(0.05)
    try: return s.recv(1) != b""
    except TimeoutError: return True
    except OSError: return False


def dial(port): return socket.create_connection(("127.0.0.1", port), 5)


def start(port, d):
    env = dict(os.environ, HASSMIC_LOG_TOPICS="all", HASSMIC_STATE=d, HASSMIC_CAP=f"{ROOT}/testdata/alexa_espeak.raw", HASSMIC_PLAY=os.path.join(d, "play.raw"),
               HASSMIC_MDNS_FILE=os.path.join(d, "none"), HASSMIC_ARB_ADDR="127.255.255.255")
    p = subprocess.Popen([os.environ.get("HASSMIC_HOST", f"{ROOT}/build/hassmic-host"), "-P", "esphome", "-p", str(port), "-n", "Echo Silent", "-L", "-z", "0", "-o", "0",
                          "-a", str(port + 1000), "-W", str(port + 1)], env=env, stderr=open(os.path.join(d, "log"), "w"))
    end = time.monotonic() + 20
    while time.monotonic() < end:
        try: dial(port).close(); break
        except OSError: time.sleep(0.05)
    check(said(d, "client disconnected (0 left)"), "started, its first connection gone again")
    return p


def ask(s, kind, secs=3):
    """an empty message of KIND in plaintext: the types answered with, up to the first one that is KIND's answer"""
    s.settimeout(secs)
    try:
        s.sendall(bytes([0, 0, kind])); f = s.makefile("rb"); got = []
        while kind + 1 not in got:
            v = []
            if f.read(1) != b"\0": break
            for _ in range(2):
                n = sh = 0
                while True:
                    c = f.read(1)[0]; n |= (c & 0x7f) << sh; sh += 7
                    if not c & 0x80: break
                v.append(n)
            f.read(v[0]); got.append(v[1])
        return got
    except (OSError, IndexError): return []


def kept(s, t, drip=b"", most=LATE + 5):
    """how long after T the Echo keeps S, which sends DRIP every second"""
    s.settimeout(1)
    while time.monotonic() - t < most:
        try:
            if drip: s.sendall(drip)
            if not s.recv(64): break
        except TimeoutError: continue
        except OSError: break
    return time.monotonic() - t


def main():
    d, d2 = tempfile.mkdtemp(), tempfile.mkdtemp(); a, b = start(API, d), start(API2, d2)
    try:
        t = time.monotonic(); out = {}
        # one more than there are places: once one of them is refused, whichever, the others have theirs
        silent = [dial(API) for _ in range(PLACES + 1)]
        check(said(d, "client refused"), f"{PLACES + 1} silent connections: one is refused")
        end = time.monotonic() + 5
        while sum(map(held, silent)) > PLACES and time.monotonic() < end: pass
        silent = [s for s in silent if held(s)]
        check(len(silent) == PLACES and ask(dial(API), HELLO) == [], f"...{PLACES} have the places: Home Assistant is refused")

        made = dial(API2); check(HELLO_ANSWER in ask(made, HELLO), "a link is made")
        t2 = time.monotonic()
        # a frame of Noise announced (0x01) and 0x4141 bytes long, a byte a second; plaintext begun and left there
        slow = {"noise": (dial(API2), b"A"), "plain": (dial(API2), b"")}
        slow["noise"][0].sendall(b"\x01"); slow["plain"][0].sendall(b"\x00")
        def run(k): out[k] = kept(slow[k][0], t2, slow[k][1])
        threads = [threading.Thread(target=run, args=(k,)) for k in slow]
        for x in threads: x.start()

        ends = [kept(s, t) for s in silent]
        check(18 < max(ends) < LATE, f"the silent ones are let go: the last after {max(ends):.1f} s")
        s = dial(API); check(HELLO_ANSWER in ask(s, HELLO), "...and Home Assistant gets in")
        for x in threads: x.join()
        check(18 < out["noise"] < LATE, f"a handshake that comes a byte a second: ended after {out['noise']:.1f} s")
        check(18 < out["plain"] < LATE, f"a first message begun and never sent: after {out['plain']:.1f} s")
        time.sleep(max(0, 23 - (time.monotonic() - t2)))
        check(PONG in ask(made, PING), f"the link that was made, silent for {time.monotonic() - t2:.0f} s, is still there")
    finally:
        for p in (a, b): p.terminate(); p.wait()
    if check.failed:
        for x in (d, d2): print(open(os.path.join(x, "log")).read()[-1500:])
        print("FAILED"); raise SystemExit(1)
    print("PASS")


main()
