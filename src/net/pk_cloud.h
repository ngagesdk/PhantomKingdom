/* SPDX-License-Identifier: MIT */
#ifndef PK_CLOUD_H
#define PK_CLOUD_H

/* PhantomLink cloud save, the server-side save the Android and iOS apps
 * sync (PhantomLinkSync.kt, CloudSave.swift): one save archive per Arena
 * account at <origin>/v1/phantom-kingdom/save, a ZIP with save.dat and
 * identity.cfg, authenticated with the Arena user name and password (HTTP
 * Basic), versioned by a numeric ETag ("<revision>").
 *
 * The 3DS build syncs it itself (platform/3ds/pk_cloud_3ds.c): at start-up,
 * before the save is read, the server's save wins whenever it changed since
 * the last sync from this console (or the console never synced); the save
 * it replaces is kept in save-before-phantomlink.zip. After each save the
 * new save is uploaded in the background, guarded by If-Match, so a save
 * made meanwhile on another device is never overwritten.
 *
 * This file: the parts without networking (archive format, validation,
 * sync decision), shared with the unit tests. */

#include <SDL3/SDL_stdinc.h>
#include <stdbool.h>
#include <stddef.h>

#define PK_CLOUD_PATH           "/v1/phantom-kingdom/save"
#define PK_CLOUD_DEFAULT_SERVER "https://phantom-kingdom.de"
#define PK_CLOUD_LIMIT          (1024 * 1024)
#define PK_CLOUD_SAVE_SIZE      0x2958 /* plain save.dat */
#define PK_CLOUD_PHONE_SIZE     0x295c /* encrypted phone save + 4-byte salt */
#define PK_CLOUD_IDENTITY_MAX   4096
#define PK_CLOUD_ETAG_MAX       24 /* "18446744073709551615" + quotes */

typedef struct pk_cloud_archive
{
    Uint8 *save;
    size_t save_len;
    Uint8 *identity;
    size_t identity_len;
} pk_cloud_archive;

void pk_cloud_archive_free(pk_cloud_archive *a);

/* A stored (uncompressed) ZIP with save.dat and identity.cfg; free with
 * SDL_free. NULL when out of memory. */
Uint8 *pk_cloud_zip_encode(const pk_cloud_archive *a, size_t *out_len);

/* Reads such a ZIP (stored or deflated entries, as Java's ZipOutputStream
 * writes them) and validates it like the apps do (pk_cloud_validate).
 * false with *err set to a short reason on failure. */
bool pk_cloud_zip_decode(const Uint8 *zip, size_t len, pk_cloud_archive *out, const char **err);

/* save: a plain save with a valid CRC, or a phone save that decrypts with
 * the identity's IMEI; identity: exactly one valid "imei=" line. */
bool pk_cloud_validate(const pk_cloud_archive *a, const char **err);

/* The IMEI of an identity.cfg, false when it has none or several. */
bool pk_cloud_identity_imei(const Uint8 *identity, size_t len, char out[16]);

/* Content checksum of save + identity (the "local" fingerprint). */
Uint32 pk_cloud_fingerprint(const pk_cloud_archive *a);

bool pk_cloud_etag_valid(const char *etag);

/* "https://host[:port]" with an optional trailing slash, nothing else;
 * writes origin + PK_CLOUD_PATH to url. */
bool pk_cloud_endpoint(const char *origin, char *url, size_t cap);

/* What this console last synced: the server revision and the content of
 * the local save at that moment. */
typedef struct pk_cloud_state
{
    bool valid;
    bool legacy; /* fingerprint from before plain-save CRC fix */
    char etag[PK_CLOUD_ETAG_MAX + 1];
    Uint32 local;
} pk_cloud_state;

typedef enum pk_cloud_action
{
    PK_CLOUD_NONE,
    PK_CLOUD_UPLOAD,
    PK_CLOUD_DOWNLOAD,
    PK_CLOUD_REMEMBER, /* both sides are equal: only record the state */
    PK_CLOUD_CONFLICT  /* legacy state cannot safely determine which side changed */
} pk_cloud_action;

/* The start-up decision. local / remote: NULL when that side has no save;
 * remote_etag: the server's revision of remote. The server wins unless it
 * is unchanged since base, except ambiguous legacy states are left intact. */
pk_cloud_action pk_cloud_decide(const pk_cloud_archive *local, const pk_cloud_archive *remote,
                                const char *remote_etag, const pk_cloud_state *base);

/* The platform side (pk_cloud_3ds.c); no-ops where cloud save is not
 * built in. */
#ifdef PK_CLOUD_SAVE
/* Blocking: brings save.dat and identity.cfg up to date with the server.
 * Call after pk_identity_init and before the save is read; true when it
 * replaced identity.cfg (call pk_identity_init again). */
bool pk_cloud_startup(void);
/* After save.dat was written: uploads it in the background. */
void pk_cloud_saved(const void *save, size_t len);
/* Waits for a running upload, then stops the worker. */
void pk_cloud_shutdown(void);
#else
#define pk_cloud_startup()        false
#define pk_cloud_saved(save, len) ((void)(save), (void)(len))
#define pk_cloud_shutdown()       ((void)0)
#endif

#endif
