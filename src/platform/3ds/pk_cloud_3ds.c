/* SPDX-License-Identifier: MIT */
/* PhantomLink cloud save on the 3DS (net/pk_cloud.h): HTTPS through
 * libcurl and mbedTLS from devkitPro's portlibs. The system's HTTP service
 * (httpc) cannot be used: it knows neither ECDSA certificates nor the
 * Let's Encrypt roots the server's chain needs.
 *
 * Settings: cloud.cfg in the preference folder, "server=<https origin>";
 * an empty server turns cloud save off. The account is the Arena account
 * of arena.cfg, the same one the Android or iOS app must use. What was
 * last synced is kept in cloud.state.
 *
 * Every request runs on a worker thread with its own stack (the main
 * thread's 32 KB are too little for a TLS handshake) at a priority below
 * the game's, so an upload never holds up a frame. */

/* curl's headers need fd_set, which newlib hides under strict C99 */
#define _DEFAULT_SOURCE

#include "core/pk_fs.h"
#include "core/pk_log.h"
#include "game/pk_arena_game.h"
#include "net/pk_cloud.h"
#include "platform/3ds/pk_cloud_ca.h"

#include <3ds.h>
#include <SDL3/SDL.h>
#include <curl/curl.h>

#define CONFIG_FILE  "cloud.cfg"
#define STATE_FILE   "cloud.state"
#define BACKUP_FILE  "save-before-phantomlink.zip"
#define STACK_SIZE   (128 * 1024)
#define JOIN_TIMEOUT 40000000000ULL /* ns: longer than one request (30 s) */

static struct
{
    bool enabled, blocked, curl_ready;
    char url[256], user[32], pass[64], scope_user[32];
    pk_cloud_state state;
} s_cloud;

/* the upload worker */
static Thread s_worker;
static LightLock s_lock;
static LightEvent s_wake;
static bool s_quit, s_has_pending;
static pk_cloud_archive s_pending;

/* ---- settings and state --------------------------------------------- */
static void config_load(char *server, size_t cap)
{
    size_t n = 0;
    char *p = (char *)pk_fs_load_pref(CONFIG_FILE, &n), *line, *save = NULL;
    if (!p) {
        static const char k_default[] =
            "# PhantomLink cloud save: the save and N-Gage ID (identity.cfg) are synced\n"
            "# with this server under the Arena account of arena.cfg. Use the same\n"
            "# account in the Android or iOS app to continue the kingdom there.\n"
            "# At start-up the server's save wins if it changed since the last sync;\n"
            "# the replaced save is kept in " BACKUP_FILE ". Empty server = off.\n"
            "server=" PK_CLOUD_DEFAULT_SERVER "\n";
        SDL_strlcpy(server, PK_CLOUD_DEFAULT_SERVER, cap);
        pk_fs_save_pref(CONFIG_FILE, k_default, sizeof(k_default) - 1);
        return;
    }
    server[0] = '\0';
    p = (char *)SDL_realloc(p, n + 1);
    p[n] = '\0';
    for (line = SDL_strtok_r(p, "\r\n", &save); line; line = SDL_strtok_r(NULL, "\r\n", &save)) {
        if (!SDL_strncmp(line, "server=", 7)) {
            SDL_strlcpy(server, line + 7, cap);
        }
    }
    SDL_free(p);
}

static void state_load(void)
{
    size_t n = 0;
    char *p = (char *)pk_fs_load_pref(STATE_FILE, &n), *line, *save = NULL;
    bool server = false, user = false, etag = false, local = false, version = false, legacy = true;
    SDL_zero(s_cloud.state);
    if (!p) {
        return;
    }
    p = (char *)SDL_realloc(p, n + 1);
    p[n] = '\0';
    for (line = SDL_strtok_r(p, "\r\n", &save); line; line = SDL_strtok_r(NULL, "\r\n", &save)) {
        if (!SDL_strncmp(line, "server=", 7)) {
            server = !SDL_strcmp(line + 7, s_cloud.url);
        } else if (!SDL_strncmp(line, "user=", 5)) {
            user = !SDL_strcmp(line + 5, s_cloud.scope_user);
        } else if (!SDL_strncmp(line, "etag=", 5)) {
            SDL_strlcpy(s_cloud.state.etag, line + 5, sizeof(s_cloud.state.etag));
            etag = pk_cloud_etag_valid(s_cloud.state.etag);
        } else if (!SDL_strncmp(line, "local=", 6)) {
            s_cloud.state.local = (Uint32)SDL_strtoul(line + 6, NULL, 16);
            local = true;
        } else if (!SDL_strncmp(line, "fingerprint=", 12)) {
            version = true;
            legacy = SDL_strcmp(line + 12, "2") != 0;
        }
    }
    SDL_free(p);
    /* a state of another server or account does not count */
    s_cloud.state.valid = server && user && etag && local;
    s_cloud.state.legacy = !version || legacy;
}

static void state_save(const char *etag, Uint32 local)
{
    char buf[512];
    SDL_strlcpy(s_cloud.state.etag, etag, sizeof(s_cloud.state.etag));
    s_cloud.state.local = local;
    s_cloud.state.valid = true;
    s_cloud.state.legacy = false;
    SDL_snprintf(buf, sizeof(buf), "server=%s\nuser=%s\netag=%s\nlocal=%08lx\nfingerprint=2\n", s_cloud.url,
                 s_cloud.scope_user, etag, (unsigned long)local);
    if (!pk_fs_save_pref(STATE_FILE, buf, SDL_strlen(buf))) {
        PK_WARN("cloud: could not write " STATE_FILE);
    }
}

/* save.dat and identity.cfg; false when there is no save */
static bool local_load(pk_cloud_archive *a)
{
    SDL_zerop(a);
    a->save = (Uint8 *)pk_fs_load_pref("save.dat", &a->save_len);
    a->identity = (Uint8 *)pk_fs_load_pref("identity.cfg", &a->identity_len);
    if (!a->save || !a->identity) {
        pk_cloud_archive_free(a);
        return false;
    }
    return true;
}

/* ---- HTTP ------------------------------------------------------------- */
typedef struct response
{
    Uint8 *body;
    size_t len;
    bool too_large;
    char etag[PK_CLOUD_ETAG_MAX + 1];
} response;

static size_t on_body(char *data, size_t size, size_t n, void *ud)
{
    response *r = (response *)ud;
    size_t count = size * n;
    Uint8 *grown;
    if (r->len + count > PK_CLOUD_LIMIT) {
        r->too_large = true;
        return 0;
    }
    grown = (Uint8 *)SDL_realloc(r->body, r->len + count + 1);
    if (!grown) {
        return 0;
    }
    r->body = grown;
    SDL_memcpy(r->body + r->len, data, count);
    r->len += count;
    return count;
}

static size_t on_header(char *data, size_t size, size_t n, void *ud)
{
    response *r = (response *)ud;
    size_t count = size * n, len;
    if (count > 5 && !SDL_strncasecmp(data, "etag:", 5)) {
        const char *v = data + 5;
        while (v < data + count && (*v == ' ' || *v == '\t')) {
            v++;
        }
        len = (size_t)(data + count - v);
        while (len && (v[len - 1] == '\r' || v[len - 1] == '\n' || v[len - 1] == ' ')) {
            len--;
        }
        if (len < sizeof(r->etag)) {
            SDL_memcpy(r->etag, v, len);
            r->etag[len] = '\0';
        }
    }
    return count;
}

/* The HTTP status, or 0 when the server could not be reached. data: the
 * body of a PUT (NULL: GET); cond: its If-Match / If-None-Match header. */
static long request(const Uint8 *data, size_t len, const char *cond, response *r)
{
    CURL *c = curl_easy_init();
    struct curl_slist *headers = NULL;
    struct curl_blob ca;
    CURLcode rc;
    long status = 0;
    SDL_zerop(r);
    if (!c) {
        return 0;
    }
    ca.data = (void *)k_cloud_ca;
    ca.len = sizeof(k_cloud_ca) - 1;
    ca.flags = CURL_BLOB_NOCOPY;
    headers = curl_slist_append(headers, "Cache-Control: no-store");
    curl_easy_setopt(c, CURLOPT_URL, s_cloud.url);
    curl_easy_setopt(c, CURLOPT_PROTOCOLS_STR, "https");
    curl_easy_setopt(c, CURLOPT_CAINFO_BLOB, &ca);
    curl_easy_setopt(c, CURLOPT_HTTPAUTH, (long)CURLAUTH_BASIC);
    curl_easy_setopt(c, CURLOPT_USERNAME, s_cloud.user);
    curl_easy_setopt(c, CURLOPT_PASSWORD, s_cloud.pass);
    curl_easy_setopt(c, CURLOPT_USERAGENT, "PhantomKingdom-3DS");
    curl_easy_setopt(c, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(c, CURLOPT_CONNECTTIMEOUT, 10L);
    curl_easy_setopt(c, CURLOPT_TIMEOUT, 30L);
    curl_easy_setopt(c, CURLOPT_WRITEFUNCTION, on_body);
    curl_easy_setopt(c, CURLOPT_WRITEDATA, r);
    curl_easy_setopt(c, CURLOPT_HEADERFUNCTION, on_header);
    curl_easy_setopt(c, CURLOPT_HEADERDATA, r);
    if (data) {
        headers = curl_slist_append(headers, "Content-Type: application/octet-stream");
        headers = curl_slist_append(headers, "Expect:");
        headers = curl_slist_append(headers, cond);
        curl_easy_setopt(c, CURLOPT_CUSTOMREQUEST, "PUT");
        curl_easy_setopt(c, CURLOPT_POSTFIELDS, (const char *)data);
        curl_easy_setopt(c, CURLOPT_POSTFIELDSIZE, (long)len);
    }
    curl_easy_setopt(c, CURLOPT_HTTPHEADER, headers);
    rc = curl_easy_perform(c);
    if (rc == CURLE_OK) {
        curl_easy_getinfo(c, CURLINFO_RESPONSE_CODE, &status);
    } else if (r->too_large) {
        PK_WARN("cloud: the server's save archive is too large");
    } else {
        PK_WARN("cloud: %s", curl_easy_strerror(rc));
    }
    curl_slist_free_all(headers);
    curl_easy_cleanup(c);
    return status;
}

/* PUT; etag: the revision it replaces, NULL when the server has none.
 * The new revision on success. */
static long upload(const pk_cloud_archive *a, const char *etag, char *new_etag)
{
    char cond[64];
    response r;
    size_t len = 0;
    long status;
    Uint8 *zip = pk_cloud_zip_encode(a, &len);
    if (!zip) {
        return 0;
    }
    if (etag) {
        SDL_snprintf(cond, sizeof(cond), "If-Match: %s", etag);
    } else {
        SDL_strlcpy(cond, "If-None-Match: *", sizeof(cond));
    }
    status = request(zip, len, cond, &r);
    SDL_free(zip);
    SDL_free(r.body);
    if (status == (etag ? 200 : 201)) {
        if (!pk_cloud_etag_valid(r.etag)) {
            PK_WARN("cloud: the server returned no valid revision");
            return 0;
        }
        SDL_strlcpy(new_etag, r.etag, PK_CLOUD_ETAG_MAX + 1);
    }
    return status;
}

/* stops syncing for this session after an answer that will not change */
static void on_refused(long status)
{
    if (status == 412) {
        PK_WARN("cloud: the server's save changed on another device; it is loaded at the next start");
        s_cloud.blocked = true;
    } else if (status == 401) {
        PK_WARN("cloud: the server refused the Arena account");
        s_cloud.blocked = true;
    } else if (status) {
        PK_WARN("cloud: the server answered HTTP %ld", status);
    }
}

/* ---- start-up --------------------------------------------------------- */
static void backup_local(const pk_cloud_archive *local)
{
    size_t len = 0;
    Uint8 *zip = pk_cloud_zip_encode(local, &len);
    if (!zip || !pk_fs_save_pref(BACKUP_FILE, zip, len)) {
        PK_WARN("cloud: could not write " BACKUP_FILE);
    }
    SDL_free(zip);
}

static bool apply_remote(const pk_cloud_archive *local, const pk_cloud_archive *remote)
{
    if (local) {
        backup_local(local);
    }
    if (!pk_fs_save_pref("identity.cfg", remote->identity, remote->identity_len)) {
        PK_ERROR("cloud: could not write identity.cfg");
        return false;
    }
    if (!pk_fs_save_pref("save.dat", remote->save, remote->save_len)) {
        PK_ERROR("cloud: could not write save.dat");
        /* keep save and N-Gage ID together */
        if (local) {
            pk_fs_save_pref("identity.cfg", local->identity, local->identity_len);
        }
        return false;
    }
    return true;
}

static void startup_sync(void *arg)
{
    bool *replaced = (bool *)arg;
    pk_cloud_archive local, remote;
    bool has_local = local_load(&local), has_remote = false;
    const char *err = NULL;
    char etag[PK_CLOUD_ETAG_MAX + 1];
    response r;
    long status;

    SDL_zero(remote);
    status = request(NULL, 0, NULL, &r);
    if (status == 200) {
        if (!pk_cloud_etag_valid(r.etag)) {
            PK_WARN("cloud: the server returned no valid revision");
            s_cloud.blocked = true;
        } else if (!pk_cloud_zip_decode(r.body, r.len, &remote, &err)) {
            /* never overwrite a save this build cannot read */
            PK_WARN("cloud: the server's save is not usable (%s)", err);
            s_cloud.blocked = true;
        } else {
            has_remote = true;
        }
    } else if (status != 404) {
        on_refused(status);
        PK_WARN("cloud: sync skipped, playing the save on this console");
        SDL_free(r.body);
        pk_cloud_archive_free(&local);
        return;
    }
    SDL_free(r.body);

    if (!s_cloud.blocked) {
        switch (pk_cloud_decide(has_local ? &local : NULL, has_remote ? &remote : NULL, r.etag, &s_cloud.state)) {
        case PK_CLOUD_NONE:
            PK_INFO("cloud: no save on this console or the server");
            break;
        case PK_CLOUD_REMEMBER:
            PK_INFO("cloud: the save is in sync");
            state_save(r.etag, pk_cloud_fingerprint(&local));
            break;
        case PK_CLOUD_UPLOAD:
            status = upload(&local, has_remote ? r.etag : NULL, etag);
            if (status == 200 || status == 201) {
                PK_INFO("cloud: save uploaded");
                state_save(etag, pk_cloud_fingerprint(&local));
            } else {
                on_refused(status);
            }
            break;
        case PK_CLOUD_DOWNLOAD:
            if (apply_remote(has_local ? &local : NULL, &remote)) {
                PK_INFO("cloud: save restored from the server%s",
                        has_local ? " (the previous one is in " BACKUP_FILE ")" : "");
                state_save(r.etag, pk_cloud_fingerprint(&remote));
                *replaced = true;
            } else {
                s_cloud.blocked = true;
            }
            break;
        case PK_CLOUD_CONFLICT:
            PK_WARN("cloud: local and server saves differ and the server changed; sync stopped to preserve both saves");
            s_cloud.blocked = true;
            break;
        }
    }
    pk_cloud_archive_free(&local);
    pk_cloud_archive_free(&remote);
}

static Thread spawn(ThreadFunc fn, void *arg)
{
    s32 prio = 0x30;
    svcGetThreadPriority(&prio, CUR_THREAD_HANDLE);
    /* below the game's priority: runs while the game waits for a frame */
    return threadCreate(fn, arg, STACK_SIZE, prio < 0x3f ? prio + 1 : prio, -2, false);
}

bool pk_cloud_startup(void)
{
    char server[200];
    bool replaced = false;
    size_t i;
    Thread t;

    config_load(server, sizeof(server));
    if (!server[0]) {
        PK_INFO("cloud: off (no server in " CONFIG_FILE ")");
        return false;
    }
    if (!pk_cloud_endpoint(server, s_cloud.url, sizeof(s_cloud.url))) {
        PK_WARN("cloud: " CONFIG_FILE ": the server must be an HTTPS origin without a path");
        return false;
    }
    if (!pk_arena_get_account(s_cloud.user, sizeof(s_cloud.user), s_cloud.pass, sizeof(s_cloud.pass)) ||
        SDL_strchr(s_cloud.user, ':')) {
        PK_INFO("cloud: off (no Arena account in arena.cfg)");
        return false;
    }
    for (i = 0; s_cloud.user[i]; i++) {
        char ch = s_cloud.user[i];
        s_cloud.scope_user[i] = (ch >= 'A' && ch <= 'Z') ? (char)(ch + 32) : ch;
    }
    s_cloud.scope_user[i] = '\0';
    if (curl_global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK) {
        PK_WARN("cloud: curl_global_init failed");
        return false;
    }
    s_cloud.curl_ready = true;
    s_cloud.enabled = true;
    LightLock_Init(&s_lock);
    LightEvent_Init(&s_wake, RESET_STICKY);
    state_load();

    PK_INFO("cloud: syncing with %s as '%s'", server, s_cloud.user);
    t = spawn(startup_sync, &replaced);
    if (!t) {
        PK_WARN("cloud: could not start the sync thread");
        return false;
    }
    threadJoin(t, U64_MAX);
    threadFree(t);
    return replaced;
}

/* ---- uploads after saving ---------------------------------------------- */
static void upload_worker(void *arg)
{
    (void)arg;
    for (;;) {
        pk_cloud_archive a;
        char etag[PK_CLOUD_ETAG_MAX + 1];
        Uint32 fp;
        long status;

        LightLock_Lock(&s_lock);
        if (!s_has_pending) {
            bool quit = s_quit;
            LightLock_Unlock(&s_lock);
            if (quit) {
                break;
            }
            LightEvent_Wait(&s_wake);
            LightEvent_Clear(&s_wake);
            continue;
        }
        a = s_pending; /* only the newest save is uploaded */
        SDL_zero(s_pending);
        s_has_pending = false;
        LightLock_Unlock(&s_lock);

        fp = pk_cloud_fingerprint(&a);
        if (!s_cloud.blocked && !(s_cloud.state.valid && !s_cloud.state.legacy && s_cloud.state.local == fp)) {
            status = upload(&a, s_cloud.state.valid ? s_cloud.state.etag : NULL, etag);
            if (status == 200 || status == 201) {
                PK_INFO("cloud: save uploaded");
                state_save(etag, fp);
            } else {
                on_refused(status);
            }
        }
        pk_cloud_archive_free(&a);
    }
}

void pk_cloud_saved(const void *save, size_t len)
{
    pk_cloud_archive a;
    if (!s_cloud.enabled || s_cloud.blocked) {
        return;
    }
    SDL_zero(a);
    a.identity = (Uint8 *)pk_fs_load_pref("identity.cfg", &a.identity_len);
    a.save = (Uint8 *)SDL_malloc(len);
    if (!a.identity || !a.save) {
        pk_cloud_archive_free(&a);
        return;
    }
    SDL_memcpy(a.save, save, len);
    a.save_len = len;
    LightLock_Lock(&s_lock);
    pk_cloud_archive_free(&s_pending);
    s_pending = a;
    s_has_pending = true;
    LightLock_Unlock(&s_lock);
    if (!s_worker) {
        s_worker = spawn(upload_worker, NULL);
        if (!s_worker) {
            PK_WARN("cloud: could not start the upload thread");
            s_cloud.enabled = false;
            return;
        }
    }
    LightEvent_Signal(&s_wake);
}

void pk_cloud_shutdown(void)
{
    if (s_worker) {
        LightLock_Lock(&s_lock);
        s_quit = true;
        LightLock_Unlock(&s_lock);
        LightEvent_Signal(&s_wake);
        if (R_FAILED(threadJoin(s_worker, JOIN_TIMEOUT))) {
            /* still inside curl: leave it and curl alone */
            PK_WARN("cloud: the last upload did not finish");
            return;
        }
        threadFree(s_worker);
        s_worker = NULL;
    }
    if (s_cloud.curl_ready) {
        curl_global_cleanup();
    }
    pk_cloud_archive_free(&s_pending);
    SDL_zero(s_cloud);
    s_quit = s_has_pending = false;
}
