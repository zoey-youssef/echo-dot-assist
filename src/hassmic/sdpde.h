/* SDP's data elements (Bluetooth Core, vol 3 part B, 3): the header alone, for a2dp.c's SDP server and client.  What
 * comes here is any device's in range, unpaired.  Header-only, so that tests/unit/sdpde_test.c can build it with the
 * Echos' 32-bit size_t on a 64-bit PC. */
#ifndef SDPDE_H
#define SDPDE_H
#include <stddef.h>

/* data element header: type, length of the data; returns the header's length, 0 if malformed.  What it takes lies in
 * the n bytes whole: header + *len <= n */
static inline size_t de(const unsigned char *p, size_t n, unsigned *type, size_t *len)
{
    if (!n) return 0;
    unsigned s = p[0] & 7; *type = p[0] >> 3;
    if (*type == 0) { *len = 0; return 1; }
    if (s < 5) { *len = 1u << s; return *len + 1 <= n ? 1 : 0; }
    size_t h = s == 5 ? 2 : s == 6 ? 3 : 5;
    if (n < h) return 0;
    *len = s == 5 ? p[1] : s == 6 ? (size_t)(p[1] << 8 | p[2]) : (size_t)p[1] << 24 | p[2] << 16 | p[3] << 8 | p[4];
    /* never h + *len <= n: a 4-byte length near 2^32 wraps the Echos' 32-bit size_t.  0xfffffffb made the element 0
     * bytes long, and the loops over a sequence stayed on it for good; others were read past the packet */
    return *len <= n - h ? h : 0;
}
#endif
