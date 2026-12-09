/* alvault: AL-OS secrets vault. One encrypted file. Argon2id (master password) -> XChaCha20-Poly1305 (Monocypher 4.0.2).
 * The master password is the FIRST LINE of stdin, never an argument (arguments are visible to every process).
 * Secret values come from the rest of stdin. Nothing is ever printed except `get` (the value) and `list` (names only).
 * Plaintext exists only in this process's memory and is wiped before exit. Writes are atomic (temp file, fsync, rename).
 * Usage: alvault init|list FILE   alvault set|get|del FILE NAME   alvault passwd FILE (line1 old, line2 new master)
 * Exit codes: 0 ok, 2 usage, 3 wrong master password or damaged file, 4 no such name, 5 i/o or memory error, 6 file exists. */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/random.h>
#include "monocypher.h"

#define MAGIC "ALVT"
#define HDR 60          /* magic4 ver4 m_kib4 t4 salt16 nonce24 clen4 */
#define MKIB 65536      /* 64 MiB of Argon2 memory */
#define PASSES 3
#define MAXPLAIN 65536

static void die(int c, const char *m) { fprintf(stderr, "alvault: %s\n", m); exit(c); }
static void rnd(uint8_t *b, size_t n) { size_t o = 0; while (o < n) { ssize_t r = getrandom(b + o, n - o, 0); if (r <= 0) die(5, "no random source"); o += r; } }
static void p32(uint8_t *p, uint32_t v) { p[0]=v; p[1]=v>>8; p[2]=v>>16; p[3]=v>>24; }
static uint32_t g32(const uint8_t *p) { return p[0] | p[1]<<8 | p[2]<<16 | (uint32_t)p[3]<<24; }

static void kdf(uint8_t key[32], const char *pw, const uint8_t salt[16], uint32_t mkib, uint32_t t) {
    void *w = malloc((size_t)mkib * 1024); if (!w) die(5, "not enough memory for the key derivation");
    crypto_argon2_config cfg = { CRYPTO_ARGON2_ID, mkib, t, 1 };
    crypto_argon2_inputs in = { (const uint8_t *)pw, salt, (uint32_t)strlen(pw), 16 };
    crypto_argon2(key, 32, w, cfg, in, crypto_argon2_no_extras);
    crypto_wipe(w, (size_t)mkib * 1024); free(w);
}

static char *readline(void) {            /* one line from stdin, newline stripped */
    static char b[1024]; size_t n = 0; int c;
    while ((c = getchar()) != EOF && c != '\n') { if (n < sizeof b - 1) b[n++] = c; }
    b[n] = 0; if (n && b[n-1] == '\r') b[n-1] = 0; return b;
}
static size_t readrest(uint8_t *out, size_t max) {
    size_t n = 0; int c; while ((c = getchar()) != EOF) { if (n < max) out[n++] = c; else die(2, "value too long"); }
    if (n && out[n-1] == '\n') n--;
    return n;
}

/* plaintext = records: u8 namelen, name, u16 vlen, value */
static uint8_t plain[MAXPLAIN]; static size_t plen;
static int find(const char *name, size_t *off, size_t *len) {
    size_t i = 0, nl = strlen(name);
    while (i < plen) { size_t n = plain[i], vl = plain[i+1+n] | plain[i+2+n] << 8, tot = 1 + n + 2 + vl;
        if (n == nl && !memcmp(plain + i + 1, name, n)) { *off = i; *len = tot; return 1; } i += tot; }
    return 0;
}
static void load(const char *file, const char *pw, uint8_t key[32], uint8_t hdr[HDR]) {
    FILE *f = fopen(file, "rb"); if (!f) die(5, "cannot open the vault file");
    static uint8_t buf[HDR + MAXPLAIN + 16 + 16]; size_t n = fread(buf, 1, sizeof buf, f); fclose(f);
    if (n < HDR + 16 || memcmp(buf, MAGIC, 4) || g32(buf + 4) != 1) die(3, "not a vault file, or damaged");
    uint32_t mk = g32(buf + 8), t = g32(buf + 12), cl = g32(buf + 56);
    if (mk < 8 || mk > 262144 || t < 1 || t > 20 || cl > MAXPLAIN || n != (size_t)HDR + cl + 16) die(3, "not a vault file, or damaged");
    kdf(key, pw, buf + 16, mk, t);
    if (crypto_aead_unlock(plain, buf + HDR + cl, key, buf + 32, buf, HDR, buf + HDR, cl)) { crypto_wipe(key, 32); die(3, "wrong master password, or the vault file is damaged"); }
    plen = cl; memcpy(hdr, buf, HDR); crypto_wipe(buf, sizeof buf);
}
static void save(const char *file, const char *pw, const uint8_t *salt_in) {
    static uint8_t out[HDR + MAXPLAIN + 16]; uint8_t key[32], salt[16], nonce[24];
    if (salt_in) memcpy(salt, salt_in, 16); else rnd(salt, 16);
    rnd(nonce, 24);                      /* fresh nonce every save */
    memcpy(out, MAGIC, 4); p32(out+4, 1); p32(out+8, MKIB); p32(out+12, PASSES); memcpy(out+16, salt, 16); memcpy(out+32, nonce, 24); p32(out+56, (uint32_t)plen);
    kdf(key, pw, salt, MKIB, PASSES);
    crypto_aead_lock(out + HDR, out + HDR + plen, key, nonce, out, HDR, plain, plen);
    crypto_wipe(key, 32);
    char tmp[512]; snprintf(tmp, sizeof tmp, "%s.new", file);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600); if (fd < 0) die(5, "cannot write the vault");
    size_t tot = HDR + plen + 16, o = 0; while (o < tot) { ssize_t w = write(fd, out + o, tot - o); if (w <= 0) die(5, "write failed"); o += w; }
    if (fsync(fd)) die(5, "fsync failed");
    close(fd);
    if (rename(tmp, file)) die(5, "rename failed");
}
static void checkname(const char *s) { size_t n = strlen(s); if (!n || n > 60) die(2, "bad name"); for (; *s; s++) if (!((*s>='a'&&*s<='z')||(*s>='0'&&*s<='9')||*s=='_'||*s=='.'||*s=='-')) die(2, "names use a-z 0-9 _ . -"); }

int main(int argc, char **argv) {
    if (argc < 3) die(2, "usage: alvault init|list|set|get|del|passwd FILE [NAME]");
    const char *cmd = argv[1], *file = argv[2], *name = argc > 3 ? argv[3] : NULL;
    char pw[1024]; uint8_t key[32], hdr[HDR]; size_t off, len;
    snprintf(pw, sizeof pw, "%s", readline());
    if (!*pw) die(2, "the master password is empty");
    if (!strcmp(cmd, "init")) {
        if (access(file, F_OK) == 0) die(6, "a vault already exists there; it is never overwritten");
        plen = 0; save(file, pw, NULL);
    } else if (!strcmp(cmd, "list")) {
        load(file, pw, key, hdr);
        for (size_t i = 0; i < plen;) { size_t n = plain[i], vl = plain[i+1+n] | plain[i+2+n] << 8; printf("%.*s\n", (int)n, plain + i + 1); i += 1 + n + 2 + vl; }
    } else if (!strcmp(cmd, "get")) {
        if (!name) die(2, "name needed"); load(file, pw, key, hdr);
        if (!find(name, &off, &len)) die(4, "no such secret");
        size_t n = plain[off], vl = plain[off+1+n] | plain[off+2+n] << 8; fwrite(plain + off + 3 + n, 1, vl, stdout);
    } else if (!strcmp(cmd, "set")) {
        if (!name) die(2, "name needed"); checkname(name); load(file, pw, key, hdr);
        static uint8_t val[4096]; size_t vl = readrest(val, sizeof val); if (!vl) die(2, "empty value");
        if (find(name, &off, &len)) { memmove(plain + off, plain + off + len, plen - off - len); plen -= len; }
        size_t n = strlen(name); if (plen + 3 + n + vl > MAXPLAIN) die(5, "vault is full");
        plain[plen++] = n; memcpy(plain + plen, name, n); plen += n; plain[plen++] = vl & 255; plain[plen++] = vl >> 8; memcpy(plain + plen, val, vl); plen += vl;
        crypto_wipe(val, sizeof val); save(file, pw, hdr + 16);
    } else if (!strcmp(cmd, "del")) {
        if (!name) die(2, "name needed"); load(file, pw, key, hdr);
        if (!find(name, &off, &len)) die(4, "no such secret");
        memmove(plain + off, plain + off + len, plen - off - len); plen -= len; save(file, pw, hdr + 16);
    } else if (!strcmp(cmd, "passwd")) {
        load(file, pw, key, hdr); char np[1024]; snprintf(np, sizeof np, "%s", readline()); if (!*np) die(2, "the new master password is empty");
        save(file, np, NULL); crypto_wipe(np, sizeof np);
    } else die(2, "unknown command");
    crypto_wipe(plain, sizeof plain); crypto_wipe(pw, sizeof pw); crypto_wipe(key, 32);
    return 0;
}
