/* Online updates of a fork (keys/release.conf UPSTREAM_REPO): its upstream's repository is no server to name, however it
 * is written, nor one an older build left in state/sources; any other still is.  sources.c itself, its neighbours stubbed */
#include "../../src/hassmic/sources.c"

const char *pi_base_builtin(void) { return "https://index.example/"; }
void pi_source(const char *base, const uint8_t *key, int any) { (void)base; (void)key; (void)any; }
const char *ps_dir(void) { return "/nonexistent"; }
int statefile_write(const char *path, mode_t mode, const void *b, size_t n) { (void)path; (void)mode; (void)b; (void)n; return 0; }

static int fail;
static void ok_(int c, const char *what, const char *url) { printf("%s %s: %s\n", c ? "ok  " : "FAIL", what, url); fail |= !c; }

int main(void)
{
    static const char *const no[] = { "https://github.com/" UPSTREAM, "https://github.com/" UPSTREAM "/", "http://www.github.com/" UPSTREAM,
        "https://GitHub.com/gamer92000/ECHO-dot-assist", "https://github.com/" UPSTREAM ".git", " https://github.com/" UPSTREAM " " };
    static const char *const yes[] = { "https://github.com/someone/echo-dot-assist", "https://github.com/Gamer92000/echo-dot-assist2",
        "https://git.example/Gamer92000/echo-dot-assist" };
    char out[SRC_URL_MAX + 2], err[300], api[600], dl[600];
    for (size_t i = 0; i < sizeof no / sizeof *no; i++) {
        err[0] = 0;
        ok_(url_take(SRC_UPDATES, no[i], out, sizeof out, err, sizeof err) == -1 && strstr(err, "fork"), "refused, and why", no[i]);
    }
    for (size_t i = 0; i < sizeof yes / sizeof *yes; i++)
        ok_(url_take(SRC_UPDATES, yes[i], out, sizeof out, err, sizeof err) == 0 && !strcmp(out, yes[i]), "taken", yes[i]);
    ok_(!url_take(SRC_UPDATES, "https://github.com/" REPO, out, sizeof out, err, sizeof err) && !out[0], "the default", REPO);
    ok_(strcasecmp(REPO, UPSTREAM), "the default is not upstream's", REPO);
    snprintf(cur.s[SRC_UPDATES].url, sizeof cur.s[0].url, "%s", no[0]);
    ok_(!sources_update_urls(api, sizeof api, dl, sizeof dl), "left in state/sources: not used", no[0]);
    snprintf(cur.s[SRC_UPDATES].url, sizeof cur.s[0].url, "%s", yes[0]);
    ok_(sources_update_urls(api, sizeof api, dl, sizeof dl) && strstr(api, "/repos/someone/"), "another's in state/sources: used", yes[0]);
    return fail;
}
