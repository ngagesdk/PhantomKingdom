/* SPDX-License-Identifier: MIT */
#include "net/pk_cloud.h"
#include "core/pk_blowfish.h"
#include "net/pk_identity.h"

#include <SDL3/SDL.h>
#include <zlib.h>

static Uint16 rd16(const Uint8 *p) { return (Uint16)(p[0] | (p[1] << 8)); }
static Uint32 rd32(const Uint8 *p) { return (Uint32)p[0] | ((Uint32)p[1] << 8) | ((Uint32)p[2] << 16) | ((Uint32)p[3] << 24); }
static Uint8 *wr16(Uint8 *p, Uint32 v)
{
    p[0] = (Uint8)v;
    p[1] = (Uint8)(v >> 8);
    return p + 2;
}
static Uint8 *wr32(Uint8 *p, Uint32 v)
{
    p = wr16(p, v & 0xffff);
    return wr16(p, v >> 16);
}

static Uint32 crc(Uint32 c, const Uint8 *p, size_t n) { return (Uint32)crc32((uLong)c, p, (uInt)n); }

void pk_cloud_archive_free(pk_cloud_archive *a)
{
    SDL_free(a->save);
    SDL_free(a->identity);
    SDL_zerop(a);
}

/* ---- ZIP ------------------------------------------------------------ */
#define LOCAL_SIG   0x04034b50u
#define CENTRAL_SIG 0x02014b50u
#define END_SIG     0x06054b50u

Uint8 *pk_cloud_zip_encode(const pk_cloud_archive *a, size_t *out_len)
{
    static const char *const names[2] = { "save.dat", "identity.cfg" };
    const Uint8 *data[2];
    size_t lens[2], total = 22, i;
    Uint32 crcs[2], offsets[2];
    Uint8 *zip, *p;
    data[0] = a->save;
    lens[0] = a->save_len;
    data[1] = a->identity;
    lens[1] = a->identity_len;
    for (i = 0; i < 2; i++) {
        total += 30 + 46 + 2 * SDL_strlen(names[i]) + lens[i];
        crcs[i] = crc(0, data[i], lens[i]);
    }
    zip = (Uint8 *)SDL_malloc(total);
    if (!zip) {
        return NULL;
    }
    p = zip;
    for (i = 0; i < 2; i++) {
        size_t n = SDL_strlen(names[i]);
        offsets[i] = (Uint32)(p - zip);
        p = wr32(p, LOCAL_SIG);
        p = wr16(p, 20);   /* version needed */
        p = wr16(p, 0);    /* flags */
        p = wr16(p, 0);    /* stored */
        p = wr16(p, 0);    /* time */
        p = wr16(p, 0x21); /* date: 1980-01-01 */
        p = wr32(p, crcs[i]);
        p = wr32(p, (Uint32)lens[i]);
        p = wr32(p, (Uint32)lens[i]);
        p = wr16(p, (Uint32)n);
        p = wr16(p, 0);
        SDL_memcpy(p, names[i], n);
        p += n;
        SDL_memcpy(p, data[i], lens[i]);
        p += lens[i];
    }
    {
        Uint8 *cd = p;
        for (i = 0; i < 2; i++) {
            size_t n = SDL_strlen(names[i]);
            p = wr32(p, CENTRAL_SIG);
            p = wr16(p, 20); /* made by */
            p = wr16(p, 20); /* needed */
            p = wr16(p, 0);
            p = wr16(p, 0);
            p = wr16(p, 0);
            p = wr16(p, 0x21);
            p = wr32(p, crcs[i]);
            p = wr32(p, (Uint32)lens[i]);
            p = wr32(p, (Uint32)lens[i]);
            p = wr16(p, (Uint32)n);
            p = wr16(p, 0); /* extra */
            p = wr16(p, 0); /* comment */
            p = wr16(p, 0); /* disk */
            p = wr16(p, 0); /* internal attributes */
            p = wr32(p, 0); /* external attributes */
            p = wr32(p, offsets[i]);
            SDL_memcpy(p, names[i], n);
            p += n;
        }
        p = wr32(p, END_SIG);
        p = wr16(p, 0);
        p = wr16(p, 0);
        p = wr16(p, 2);
        p = wr16(p, 2);
        p = wr32(p, (Uint32)(p - cd - 12)); /* central directory size */
        p = wr32(p, (Uint32)(cd - zip));
        p = wr16(p, 0);
    }
    *out_len = (size_t)(p - zip);
    return zip;
}

static bool inflate_raw(const Uint8 *in, size_t in_len, Uint8 *out, size_t out_len)
{
    z_stream z;
    int rc;
    SDL_zero(z);
    if (inflateInit2(&z, -MAX_WBITS) != Z_OK) {
        return false;
    }
    z.next_in = (Bytef *)in;
    z.avail_in = (uInt)in_len;
    z.next_out = out;
    z.avail_out = (uInt)out_len;
    rc = inflate(&z, Z_FINISH);
    inflateEnd(&z);
    return rc == Z_STREAM_END && z.total_out == out_len;
}

#define FAIL(msg)     \
    do {              \
        *err = (msg); \
        goto fail;    \
    } while (0)

bool pk_cloud_zip_decode(const Uint8 *zip, size_t len, pk_cloud_archive *out, const char **err)
{
    const Uint8 *end = NULL;
    size_t i, cd_off, cd_size, count, pos;
    const char *dummy;
    if (!err) {
        err = &dummy;
    }
    SDL_zerop(out);
    if (len < 22 || len > PK_CLOUD_LIMIT) {
        FAIL("archive size");
    }
    for (i = len - 22;; i--) { /* the end record, behind an optional comment */
        if (rd32(zip + i) == END_SIG && i + 22 + rd16(zip + i + 20) == len) {
            end = zip + i;
            break;
        }
        if (i == 0 || len - i > 22 + 0xffff) {
            break;
        }
    }
    if (!end) {
        FAIL("not a ZIP archive");
    }
    count = rd16(end + 10);
    cd_size = rd32(end + 12);
    cd_off = rd32(end + 16);
    if (rd16(end + 4) || rd16(end + 6) || count != rd16(end + 8) || cd_off > (size_t)(end - zip) ||
        cd_size > (size_t)(end - zip) - cd_off) {
        FAIL("unsupported ZIP archive");
    }
    pos = cd_off;
    for (i = 0; i < count; i++) {
        const Uint8 *c = zip + pos, *l;
        Uint32 method, ecrc, csize, usize, loff;
        size_t nlen, limit, data_off;
        Uint8 **dst;
        size_t *dst_len;
        if (pos + 46 > cd_off + cd_size || rd32(c) != CENTRAL_SIG) {
            FAIL("damaged ZIP directory");
        }
        method = rd16(c + 10);
        ecrc = rd32(c + 16);
        csize = rd32(c + 20);
        usize = rd32(c + 24);
        nlen = rd16(c + 28);
        loff = rd32(c + 42);
        if (pos + 46 + nlen + rd16(c + 30) + rd16(c + 32) > cd_off + cd_size) {
            FAIL("damaged ZIP directory");
        }
        if (nlen == 8 && !SDL_memcmp(c + 46, "save.dat", 8)) {
            dst = &out->save;
            dst_len = &out->save_len;
            limit = PK_CLOUD_PHONE_SIZE;
        } else if (nlen == 12 && !SDL_memcmp(c + 46, "identity.cfg", 12)) {
            dst = &out->identity;
            dst_len = &out->identity_len;
            limit = PK_CLOUD_IDENTITY_MAX;
        } else {
            FAIL("unexpected archive entry");
        }
        if (*dst) {
            FAIL("duplicate archive entry");
        }
        if ((rd16(c + 8) & 1) || (method != 0 && method != 8) || usize > limit) {
            FAIL("unsupported archive entry");
        }
        if ((size_t)loff + 30 > cd_off || rd32(zip + loff) != LOCAL_SIG) {
            FAIL("damaged archive entry");
        }
        l = zip + loff;
        data_off = (size_t)loff + 30 + rd16(l + 26) + rd16(l + 28);
        if (data_off > cd_off || csize > cd_off - data_off || (method == 0 && csize != usize)) {
            FAIL("damaged archive entry");
        }
        *dst = (Uint8 *)SDL_malloc(usize ? usize : 1);
        if (!*dst) {
            FAIL("out of memory");
        }
        *dst_len = usize;
        if (method == 0) {
            SDL_memcpy(*dst, zip + data_off, usize);
        } else if (!inflate_raw(zip + data_off, csize, *dst, usize)) {
            FAIL("damaged archive entry");
        }
        if (crc(0, *dst, usize) != ecrc) {
            FAIL("archive checksum");
        }
        pos += 46 + nlen + rd16(c + 30) + rd16(c + 32);
    }
    if (!out->save) {
        FAIL("archive has no save");
    }
    if (!out->identity) {
        FAIL("archive has no N-Gage ID");
    }
    if (!pk_cloud_validate(out, err)) {
        goto fail;
    }
    return true;
fail:
    pk_cloud_archive_free(out);
    return false;
}

/* ---- validation ----------------------------------------------------- */
bool pk_cloud_identity_imei(const Uint8 *identity, size_t len, char out[16])
{
    const char *p = (const char *)identity, *end = p + len;
    int found = 0;
    if (len > PK_CLOUD_IDENTITY_MAX) {
        return false;
    }
    while (p < end) {
        const char *eol = p;
        while (eol < end && *eol != '\n' && *eol != '\r') {
            eol++;
        }
        if (eol - p >= 5 && !SDL_strncmp(p, "imei=", 5)) {
            if (++found > 1 || eol - p != 5 + PK_IMEI_LEN) {
                return false;
            }
            SDL_memcpy(out, p + 5, PK_IMEI_LEN);
            out[PK_IMEI_LEN] = '\0';
        }
        p = eol + 1;
    }
    return found == 1 && pk_imei_is_valid(out);
}

static bool plain_save_ok(const Uint8 *s)
{
    return crc(0, s, PK_CLOUD_SAVE_SIZE - 4) == rd32(s + PK_CLOUD_SAVE_SIZE - 4);
}

bool pk_cloud_validate(const pk_cloud_archive *a, const char **err)
{
    char imei[16];
    const char *dummy;
    if (!err) {
        err = &dummy;
    }
    if (!pk_cloud_identity_imei(a->identity, a->identity_len, imei)) {
        *err = "invalid N-Gage ID";
        return false;
    }
    if (a->save_len == PK_CLOUD_SAVE_SIZE) {
        if (!plain_save_ok(a->save)) {
            *err = "the save checksum is invalid";
            return false;
        }
        return true;
    }
    if (a->save_len == PK_CLOUD_PHONE_SIZE) {
        /* as load_phone_save (pk_world.c): key = IMEI text + salt */
        Uint8 key[PK_IMEI_LEN + 4];
        pk_blowfish *bf = (pk_blowfish *)SDL_malloc(sizeof(*bf));
        Uint8 *plain = (Uint8 *)SDL_malloc(PK_CLOUD_SAVE_SIZE);
        bool ok = false;
        SDL_memcpy(key, imei, PK_IMEI_LEN);
        SDL_memcpy(key + PK_IMEI_LEN, a->save + PK_CLOUD_SAVE_SIZE, 4);
        if (bf && plain && pk_blowfish_init(bf, key, (int)sizeof(key))) {
            SDL_memcpy(plain, a->save, PK_CLOUD_SAVE_SIZE);
            pk_blowfish_ecb(bf, plain, PK_CLOUD_SAVE_SIZE, true);
            ok = plain_save_ok(plain);
        }
        SDL_free(bf);
        SDL_free(plain);
        if (!ok) {
            *err = "the IMEI does not match the save, or the save is damaged";
        }
        return ok;
    }
    *err = "invalid save size";
    return false;
}

Uint32 pk_cloud_fingerprint(const pk_cloud_archive *a)
{
    static const Uint8 zero = 0;
    size_t len = a->save_len;
    Uint32 c;
    /* A valid plain save includes its CRC, making the CRC of the whole
     * file constant regardless of its contents. */
    if (len == PK_CLOUD_SAVE_SIZE) {
        len -= 4;
    }
    c = crc(0, a->save, len);
    c = crc(c, &zero, 1);
    return crc(c, a->identity, a->identity_len);
}

bool pk_cloud_etag_valid(const char *t)
{
    static const char max[] = "18446744073709551615";
    size_t n = t ? SDL_strlen(t) : 0, i;
    if (n < 3 || n > PK_CLOUD_ETAG_MAX || t[0] != '"' || t[n - 1] != '"' || t[1] == '0') {
        return false;
    }
    for (i = 1; i < n - 1; i++) {
        if (t[i] < '0' || t[i] > '9') {
            return false;
        }
    }
    return n - 2 < sizeof(max) - 1 || SDL_strncmp(t + 1, max, n - 2) <= 0;
}

bool pk_cloud_endpoint(const char *origin, char *url, size_t cap)
{
    size_t n, i;
    const char *host;
    int colons = 0;
    if (!origin || SDL_strncasecmp(origin, "https://", 8)) {
        return false;
    }
    host = origin + 8;
    n = SDL_strlen(host);
    if (n && host[n - 1] == '/') {
        n--;
    }
    if (!n || host[0] == ':') {
        return false;
    }
    for (i = 0; i < n; i++) {
        char c = host[i];
        if (c == ':') {
            colons++;
        } else if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '-')) {
            return false; /* no path, query, user name or IPv6 literal */
        }
    }
    if (colons > 1 || (colons && host[n - 1] == ':')) {
        return false;
    }
    if (8 + n + sizeof(PK_CLOUD_PATH) > cap) {
        return false;
    }
    SDL_memcpy(url, origin, 8 + n);
    SDL_memcpy(url + 8 + n, PK_CLOUD_PATH, sizeof(PK_CLOUD_PATH));
    return true;
}

/* ---- decision ------------------------------------------------------- */
static bool same(const pk_cloud_archive *a, const pk_cloud_archive *b)
{
    return a->save_len == b->save_len && a->identity_len == b->identity_len &&
           !SDL_memcmp(a->save, b->save, a->save_len) && !SDL_memcmp(a->identity, b->identity, a->identity_len);
}

pk_cloud_action pk_cloud_decide(const pk_cloud_archive *local, const pk_cloud_archive *remote,
                                const char *remote_etag, const pk_cloud_state *base)
{
    if (!remote) {
        return local ? PK_CLOUD_UPLOAD : PK_CLOUD_NONE;
    }
    if (!local) {
        return PK_CLOUD_DOWNLOAD;
    }
    if (same(local, remote)) {
        return PK_CLOUD_REMEMBER;
    }
    /* Legacy fingerprints could not detect changes in valid plain saves. */
    if (base && base->valid && base->legacy) {
        return remote_etag && !SDL_strcmp(base->etag, remote_etag) ? PK_CLOUD_UPLOAD : PK_CLOUD_CONFLICT;
    }
    /* the server is unchanged since this console's last sync and only
     * this console played since: upload; otherwise the server's save has
     * priority */
    if (base && base->valid && remote_etag && !SDL_strcmp(base->etag, remote_etag) &&
        pk_cloud_fingerprint(local) != base->local) {
        return PK_CLOUD_UPLOAD;
    }
    return PK_CLOUD_DOWNLOAD;
}
