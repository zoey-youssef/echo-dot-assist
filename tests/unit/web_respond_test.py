#!/usr/bin/env python3
"""web.c respond_to: an answer whose headers do not fit its buffer.  snprintf returns the length they would have had, and
sending that many bytes gave away what lies behind the buffer on the stack.  No caller gets there today, so the function
is taken out of web.c as it stands and called with headers of every length around the buffer's."""
import os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = open(os.path.join(ROOT, "src/hassmic/web.c"), encoding="utf-8").read()


def function(name):
    m = re.search(r"^static \w+ %s\(.*?^}\n" % name, SRC, re.S | re.M)
    if not m: sys.exit(f"FAIL web.c has no {name}() as this test looks for it")
    return m.group(0)


MAIN = r"""
/* argv[1]: how long `extra` is.  The answer goes to stdout, a socket */
int main(int c, char **v)
{
    size_t n = c > 1 ? (size_t)atoi(v[1]) : 0; char *x = malloc(n + 1);
    memset(x, 'x', n); x[n] = 0;
    if (n >= 5) { memcpy(x, "X: ", 3); memcpy(x + n - 2, "\r\n", 2); }
    respond_to(1, 200, "text/plain", "", x, "body", 4);
    free(x); return 0;
}
"""

with tempfile.TemporaryDirectory() as d:
    c, exe = os.path.join(d, "t.c"), os.path.join(d, "t")
    with open(c, "w", encoding="utf-8") as f:
        f.write("#define _GNU_SOURCE\n#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <sys/types.h>\n#include <sys/socket.h>\n"
                + function("send_all") + function("respond_to") + MAIN)
    subprocess.run(["cc", "-O1", "-g", "-Wall", "-Wextra", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", c, "-o", exe], check=True)
    import socket

    def answer(n):
        a, b = socket.socketpair()
        with a, b:
            p = subprocess.run([exe, str(n)], stdout=b.fileno(), stderr=subprocess.PIPE, env=dict(os.environ, ASAN_OPTIONS="detect_leaks=0"))
            b.close(); got = b""
            while chunk := a.recv(65536): got += chunk
        return p.returncode, got, p.stderr.decode(errors="replace")

    bad, sent, refused = [], 0, 0
    for n in [0, 5, 600, *range(850, 1100), 5000]:
        rc, got, err = answer(n)
        if got:
            head, _, body = got.partition(b"\r\n\r\n"); sent += 1
            ok = rc == 0 and body == b"body" and len(head) + 4 < 1024 and (n < 5 or head.endswith(b"x" * (n - 5)))
        else: ok = rc == 0 and n > 850 and "do not fit" in err; refused += 1
        if not ok: bad.append((n, rc, len(got)))
    print(("FAIL " if bad else "ok   ") + f"headers that fit are sent whole ({sent}), others not at all ({refused})" + (f": {bad[:5]}" if bad else ""))
    sys.exit(1 if bad or not sent or not refused else 0)
