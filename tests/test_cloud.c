/* SPDX-License-Identifier: MIT */
/* The platform-independent part of console cloud save (net/pk_cloud.c). */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "net/pk_cloud.h"
#include "net/pk_identity.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

static Uint8 g_save[PK_CLOUD_SAVE_SIZE];
static char g_identity[64];

static void put32(Uint8 *p, Uint32 v)
{
    p[0] = (Uint8)v;
    p[1] = (Uint8)(v >> 8);
    p[2] = (Uint8)(v >> 16);
    p[3] = (Uint8)(v >> 24);
}
static void put16(Uint8 *p, Uint32 v)
{
    p[0] = (Uint8)v;
    p[1] = (Uint8)(v >> 8);
}

static void make_save(Uint8 seed)
{
    size_t i;
    char imei[16] = "00123456789012";
    for (i = 0; i < PK_CLOUD_SAVE_SIZE - 4; i++) {
        g_save[i] = (Uint8)(i * 7 + seed);
    }
    put32(g_save + PK_CLOUD_SAVE_SIZE - 4, (Uint32)crc32(0, g_save, PK_CLOUD_SAVE_SIZE - 4));
    imei[14] = pk_luhn_digit(imei);
    imei[15] = '\0';
    snprintf(g_identity, sizeof(g_identity), "# comment\nimei=%s\n", imei);
}

static pk_cloud_archive archive(void)
{
    pk_cloud_archive a;
    a.save = g_save;
    a.save_len = sizeof(g_save);
    a.identity = (Uint8 *)g_identity;
    a.identity_len = strlen(g_identity);
    return a;
}

/* A ZIP as java.util.zip.ZipOutputStream writes it: deflated entries with
 * a data descriptor (sizes 0 in the local header). */
static size_t java_zip(Uint8 *out, const pk_cloud_archive *a)
{
    const char *names[2] = { "save.dat", "identity.cfg" };
    const Uint8 *data[2];
    size_t lens[2], p = 0, cd, i;
    Uint32 crcs[2], csizes[2], offs[2];
    data[0] = a->save;
    lens[0] = a->save_len;
    data[1] = a->identity;
    lens[1] = a->identity_len;
    for (i = 0; i < 2; i++) {
        z_stream z;
        size_t n = strlen(names[i]);
        memset(&z, 0, sizeof(z));
        offs[i] = (Uint32)p;
        put32(out + p, 0x04034b50);
        put16(out + p + 4, 20);
        put16(out + p + 6, 8);
        put16(out + p + 8, 8);
        put16(out + p + 10, 0);
        put16(out + p + 12, 0x21);
        put32(out + p + 14, 0);
        put32(out + p + 18, 0);
        put32(out + p + 22, 0);
        put16(out + p + 26, (Uint32)n);
        put16(out + p + 28, 0);
        memcpy(out + p + 30, names[i], n);
        p += 30 + n;
        assert(deflateInit2(&z, 9, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) == Z_OK);
        z.next_in = (Bytef *)data[i];
        z.avail_in = (uInt)lens[i];
        z.next_out = out + p;
        z.avail_out = 65536;
        assert(deflate(&z, Z_FINISH) == Z_STREAM_END);
        csizes[i] = (Uint32)z.total_out;
        deflateEnd(&z);
        p += csizes[i];
        crcs[i] = (Uint32)crc32(0, data[i], (uInt)lens[i]);
        put32(out + p, 0x08074b50);
        put32(out + p + 4, crcs[i]);
        put32(out + p + 8, csizes[i]);
        put32(out + p + 12, (Uint32)lens[i]);
        p += 16;
    }
    cd = p;
    for (i = 0; i < 2; i++) {
        size_t n = strlen(names[i]);
        memset(out + p, 0, 46);
        put32(out + p, 0x02014b50);
        put16(out + p + 4, 20);
        put16(out + p + 6, 20);
        put16(out + p + 8, 8);
        put16(out + p + 10, 8);
        put16(out + p + 14, 0x21);
        put32(out + p + 16, crcs[i]);
        put32(out + p + 20, csizes[i]);
        put32(out + p + 24, (Uint32)lens[i]);
        put16(out + p + 28, (Uint32)n);
        put32(out + p + 42, offs[i]);
        memcpy(out + p + 46, names[i], n);
        p += 46 + n;
    }
    put32(out + p, 0x06054b50);
    put16(out + p + 4, 0);
    put16(out + p + 6, 0);
    put16(out + p + 8, 2);
    put16(out + p + 10, 2);
    put32(out + p + 12, (Uint32)(p - cd));
    put32(out + p + 16, (Uint32)cd);
    put16(out + p + 20, 0);
    return p + 22;
}

static void test_zip(void)
{
    static Uint8 buf[65536];
    pk_cloud_archive a = archive(), b;
    const char *err = NULL;
    size_t len = 0;
    Uint8 *zip = pk_cloud_zip_encode(&a, &len);
    assert(zip);
    assert(pk_cloud_zip_decode(zip, len, &b, &err));
    assert(b.save_len == a.save_len && !memcmp(b.save, a.save, a.save_len));
    assert(b.identity_len == a.identity_len && !memcmp(b.identity, a.identity, a.identity_len));
    pk_cloud_archive_free(&b);

    zip[len / 2] ^= 1; /* inside the save: checksum */
    assert(!pk_cloud_zip_decode(zip, len, &b, &err) && err);
    assert(!b.save && !b.identity);
    SDL_free(zip);

    len = java_zip(buf, &a);
    assert(pk_cloud_zip_decode(buf, len, &b, &err));
    assert(b.save_len == a.save_len && !memcmp(b.save, a.save, a.save_len));
    pk_cloud_archive_free(&b);
    assert(!pk_cloud_zip_decode(buf, 10, &b, &err));
}

static void test_validate(void)
{
    pk_cloud_archive a = archive();
    Uint8 phone[PK_CLOUD_PHONE_SIZE];
    char imei[16];
    const char *err;
    assert(pk_cloud_validate(&a, &err));
    assert(pk_cloud_identity_imei(a.identity, a.identity_len, imei));

    g_save[100] ^= 1;
    assert(!pk_cloud_validate(&a, &err));
    g_save[100] ^= 1;

    /* a phone save needs the Blowfish tables of the game data (6rah.app),
     * which the tests do not have: it is refused, never accepted unchecked */
    memcpy(phone, g_save, PK_CLOUD_SAVE_SIZE);
    memcpy(phone + PK_CLOUD_SAVE_SIZE, "salt", 4);
    a.save = phone;
    a.save_len = sizeof(phone);
    assert(!pk_cloud_validate(&a, &err));
    a.save_len = 1000;
    assert(!pk_cloud_validate(&a, &err));

    a = archive();
    a.identity = (Uint8 *)"imei=001234567890120\nimei=001234567890120\n";
    a.identity_len = strlen((const char *)a.identity);
    assert(!pk_cloud_validate(&a, &err));
}

static void test_etag_endpoint(void)
{
    char url[256];
    assert(pk_cloud_etag_valid("\"1\""));
    assert(pk_cloud_etag_valid("\"18446744073709551615\""));
    assert(!pk_cloud_etag_valid("\"18446744073709551616\""));
    assert(!pk_cloud_etag_valid("\"0\""));
    assert(!pk_cloud_etag_valid("W/\"1\""));
    assert(!pk_cloud_etag_valid("\"\""));
    assert(!pk_cloud_etag_valid(NULL));

    assert(pk_cloud_endpoint("https://phantom-kingdom.de", url, sizeof(url)));
    assert(!strcmp(url, "https://phantom-kingdom.de/v1/phantom-kingdom/save"));
    assert(pk_cloud_endpoint("https://phantom-kingdom.de:8443/", url, sizeof(url)));
    assert(!strcmp(url, "https://phantom-kingdom.de:8443/v1/phantom-kingdom/save"));
    assert(!pk_cloud_endpoint("http://phantom-kingdom.de", url, sizeof(url)));
    assert(!pk_cloud_endpoint("https://phantom-kingdom.de/x", url, sizeof(url)));
    assert(!pk_cloud_endpoint("https://u@phantom-kingdom.de", url, sizeof(url)));
    assert(!pk_cloud_endpoint("https://phantom-kingdom.de?x", url, sizeof(url)));
    assert(!pk_cloud_endpoint("https://", url, sizeof(url)));
    assert(!pk_cloud_endpoint("https://host:", url, sizeof(url)));
}

static void test_decide(void)
{
    static Uint8 other[PK_CLOUD_SAVE_SIZE];
    pk_cloud_archive local = archive(), remote = archive();
    pk_cloud_state base;
    memset(&base, 0, sizeof(base));
    memcpy(other, g_save, sizeof(other));
    other[0] ^= 1;
    put32(other + PK_CLOUD_SAVE_SIZE - 4, (Uint32)crc32(0, other, PK_CLOUD_SAVE_SIZE - 4));
    remote.save = other;
    assert(pk_cloud_validate(&local, NULL));
    assert(pk_cloud_validate(&remote, NULL));
    assert(pk_cloud_fingerprint(&local) != pk_cloud_fingerprint(&remote));

    assert(pk_cloud_decide(NULL, NULL, NULL, &base) == PK_CLOUD_NONE);
    assert(pk_cloud_decide(&local, NULL, NULL, &base) == PK_CLOUD_UPLOAD);
    assert(pk_cloud_decide(NULL, &remote, "\"3\"", &base) == PK_CLOUD_DOWNLOAD);
    assert(pk_cloud_decide(&local, &local, "\"3\"", &base) == PK_CLOUD_REMEMBER);
    /* never synced, both differ: the server wins */
    assert(pk_cloud_decide(&local, &remote, "\"3\"", &base) == PK_CLOUD_DOWNLOAD);

    /* synced at revision 3; only this console played since */
    base.valid = true;
    strcpy(base.etag, "\"3\"");
    base.local = pk_cloud_fingerprint(&remote);
    assert(pk_cloud_decide(&local, &remote, "\"3\"", &base) == PK_CLOUD_UPLOAD);
    /* another device uploaded revision 4 meanwhile: the server wins */
    assert(pk_cloud_decide(&local, &remote, "\"4\"", &base) == PK_CLOUD_DOWNLOAD);

    base.legacy = true;
    base.local = pk_cloud_fingerprint(&local);
    assert(pk_cloud_decide(&local, &local, "\"3\"", &base) == PK_CLOUD_REMEMBER);
    assert(pk_cloud_decide(&local, &remote, "\"3\"", &base) == PK_CLOUD_UPLOAD);
    assert(pk_cloud_decide(&local, &remote, "\"4\"", &base) == PK_CLOUD_CONFLICT);
}

int main(void)
{
    make_save(3);
    test_zip();
    test_validate();
    test_etag_endpoint();
    test_decide();
    puts("cloud tests passed");
    return 0;
}
