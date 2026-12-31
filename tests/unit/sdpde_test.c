/* SDP's data element header (sdpde.h).  With -DSIZE32 its size_t is the Echos' (armv7): header + length wraps there, and
 * no 64-bit PC shows it.  Any device in range sends these, unpaired. */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef SIZE32
#define size_t uint32_t
#endif
#include "sdpde.h"

static int fails;
static void check(int ok, const char *what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) fails++; }

/* the elements of a sequence's content, as a2dp.c's loops go over them; -1 malformed, -2 it did not move on */
static int walk(const unsigned char *p, size_t n)
{
    int k = 0;
    for (size_t i = 0; i < n; k++) {
        unsigned t; size_t len, h = de(p + i, n - i, &t, &len);
        if (!h) return -1;
        if ((size_t)(i + h + len) <= i) return -2;
        i += h + len;
    }
    return k;
}

int main(void)
{
    unsigned t; size_t len;
    static const unsigned char uuids[] = { 0x19, 0x11, 0x0b, 0x1a, 0, 0, 0x11, 0x0c, 0x00, 0x25, 2, 'h', 'i', 0x36, 0, 1, 7, 0x37, 0, 0, 0, 1, 7 };
    check(walk(uuids, sizeof uuids) == 6, "every length form, one after the other");
    for (size_t cut = 1; cut < sizeof uuids; cut++) {
        int k = walk(uuids, cut); size_t ends[] = { 3, 8, 9, 13, 17 }; int at_end = 0;
        for (int i = 0; i < 5; i++) at_end |= cut == ends[i];
        if ((k >= 0) != at_end) { printf("cut at %u: %d\n", (unsigned)cut, k); check(0, "cut short: refused but between two elements"); }
    }
    static const unsigned char exact[] = { 0x37, 0, 0, 0, 2, 1, 2 };
    check(de(exact, 7, &t, &len) == 5 && t == 6 && len == 2, "a 4-byte length that ends with the packet");
    check(de(exact, 6, &t, &len) == 0, "...and one byte past it");

    static const unsigned char still[] = { 0x1f, 0xff, 0xff, 0xff, 0xfb, 0, 0, 0 };
    check(walk(still, sizeof still) == -1, "a UUID of 0xfffffffb bytes: refused, not an element of no length");
    static const unsigned char most[] = { 0x37, 0xff, 0xff, 0xff, 0xff, 0x19, 0x11, 0x0b };
    check(de(most, sizeof most, &t, &len) == 0, "a sequence of 0xffffffff bytes in a packet of 8");

    /* whatever is taken lies in the packet, counted in 64 bits; each packet a block of its own for ASan */
    int bad = 0, taken = 0; srand(1);
    for (int i = 0; i < 300000; i++) {
        size_t n = rand() % 24; unsigned char *p = malloc(n ? n : 1);
        for (size_t k = 0; k < n; k++) p[k] = rand() % 3 ? 0xff - rand() % 8 : rand();
        if (n && rand() % 2) p[0] = (p[0] & 0xf8) | 7;
        size_t h = de(p, n, &t, &len);
        if (h) { taken++; bad += (uint64_t)h + len > n; }
        bad += walk(p, n) == -2;
        free(p);
    }
    check(!bad && taken > 1000, "300000 random packets: nothing taken reaches past its packet, and each walk ends");
    return fails != 0;
}
