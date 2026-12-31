/* Online updates on an Echo without a release key (a fork that has none of its own yet, keys/release.conf): ota.c's
 * ota_handoff installs nothing, says why, and leaves nothing for root to take; with a key it goes by the signature.
 * ota.c itself, its neighbours stubbed */
#include "../../src/hassmic/ota.c"
#include <sys/stat.h>

void adbwifi_ask(int on) { (void)on; }
int adbwifi_granted(void) { return 0; }
int web_plugin_push(const uint8_t *p, size_t n, char *res, size_t cap) { (void)p; (void)n; (void)res; (void)cap; return -1; }
static int stored;
int statefile_write(const char *path, mode_t mode, const void *b, size_t n) { (void)path; (void)mode; (void)b; (void)n; stored++; return -1; }

static int fail;
static void ok_(int c, const char *what, const char *res) { printf("%s %s: %s\n", c ? "ok  " : "FAIL", what, res); fail |= !c; }

int main(void)
{
    char d[200], pub[256], res[400]; uint8_t seed[32] = { 7 }, sk[64], pk[32], sig[64], b[100] = { 1 }; FILE *f;
    snprintf(d, sizeof d, "%s/hm-nokey.XXXXXX", getenv("TMPDIR") ? getenv("TMPDIR") : "/tmp");
    if (!mkdtemp(d)) { perror(d); return 1; }
    setenv("HASSMIC_STATE", d, 1);
    snprintf(pub, sizeof pub, "%s/release.pub", d);
    crypto_eddsa_key_pair(sk, pk, seed); crypto_eddsa_sign(sig, sk, b, sizeof b);

    const char *none[] = { "", pub };                   /* main.sh found none; a path with nothing there */
    for (int i = 0; i < 2; i++) {
        setenv("HASSMIC_RELEASE_PUB", none[i], 1);
        ok_(ota_handoff(b, sizeof b, sig, NULL, res, sizeof res) == -1 && !stored && strstr(res, "no release key") && strstr(res, "from your PC"),
            i ? "no key at its path: not installed" : "no key: not installed", res);
    }
    if ((f = fopen(pub, "wb"))) { fwrite(pk, 1, 32, f); fclose(f); }
    ota_handoff(b, sizeof b, sig, NULL, res, sizeof res);
    ok_(stored > 0, "a key, and its signature: goes on to root (no state folder here)", res);
    stored = 0; sig[0] ^= 1;
    ok_(ota_handoff(b, sizeof b, sig, NULL, res, sizeof res) == -1 && !stored && strstr(res, "does not verify"), "a key, another's signature: not installed", res);
    unlink(pub); snprintf(res, sizeof res, "%s/ota", d); rmdir(res); rmdir(d);
    return fail;
}
