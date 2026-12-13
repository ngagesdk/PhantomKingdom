/* SPDX-License-Identifier: MIT */
/* Port: players online from PhantomLink's /pk/data.json (see
 * pk_presence.h). One request at a time over SDL_net, HTTP/1.0 so the
 * answer ends when the server closes the connection. */
#include "net/pk_presence.h"
#include "core/pk_log.h"
#include "net/pk_online.h"

#include <SDL3/SDL.h>
#include <SDL3_net/SDL_net.h>

#define PRESENCE_PORT      80
#define PRESENCE_PATH      "/pk/data.json"
#define PRESENCE_EVERY_MS  15000
#define PRESENCE_RETRY_MS  60000
#define PRESENCE_TIMEOUT   10000
#define PRESENCE_STALE_MS  60000
#define PRESENCE_LEFT_MS   1000  /* no call for this long: the screen was left */
#define PRESENCE_BUF       (72 * 1024) /* the server caps the JSON at 60,000 bytes */
#define MAX_USERS          256
#define NAME_CAP           64

enum
{
    MODE_NONE = 0,
    MODE_SCRIMMAGE = 1,
    MODE_RANKED = 2
};

typedef struct presence_user
{
    char name[NAME_CAP];
    int area; /* -1 unknown */
    int mode;
} presence_user;

static struct
{
    bool enabled;
    char host[128];
    presence_user users[MAX_USERS];
    int count;
    bool valid;
    Uint64 got; /* ticks of the last good answer */
    /* the request */
    int stage; /* 0 idle, 1 connecting, 2 reading */
    NET_Address *addr;
    NET_StreamSocket *sock;
    Uint64 started, next, last_want;
    char *buf;
    int len;
    bool failed_logged;
    /* --online-preview */
    bool preview;
    char preview_file[512];
} S;

void pk_presence_set_enabled(bool on) { S.enabled = on; }
bool pk_presence_enabled(void) { return S.enabled; }

void pk_presence_set_preview(bool on, const char *file)
{
    S.preview = on;
    SDL_strlcpy(S.preview_file, on && file ? file : "", sizeof(S.preview_file));
    if (on) {
        S.enabled = true;
    }
}

bool pk_presence_preview(void) { return S.preview; }

void pk_presence_reset(void)
{
    S.count = 0;
    S.valid = false;
    S.got = 0;
}

/* ---- JSON (only what onlineUsers needs) ------------------------- */

typedef struct cursor
{
    const char *p, *e;
} cursor;

static void skip_ws(cursor *c)
{
    while (c->p < c->e && (*c->p == ' ' || *c->p == '\t' || *c->p == '\r' || *c->p == '\n')) {
        c->p++;
    }
}

static bool take(cursor *c, char ch)
{
    skip_ws(c);
    if (c->p < c->e && *c->p == ch) {
        c->p++;
        return true;
    }
    return false;
}

static bool take_word(cursor *c, const char *w)
{
    size_t n = SDL_strlen(w);
    skip_ws(c);
    if ((size_t)(c->e - c->p) >= n && !SDL_memcmp(c->p, w, n)) {
        c->p += n;
        return true;
    }
    return false;
}

static int hex_value(char ch)
{
    if (ch >= '0' && ch <= '9') {
        return ch - '0';
    }
    if (ch >= 'a' && ch <= 'f') {
        return ch - 'a' + 10;
    }
    if (ch >= 'A' && ch <= 'F') {
        return ch - 'A' + 10;
    }
    return -1;
}

/* A string into out (may be NULL). Names are byte-based: the server
 * writes a non-ASCII byte as \u00XX, which becomes that byte again. */
static bool take_string(cursor *c, char *out, int cap)
{
    int n = 0;
    skip_ws(c);
    if (c->p >= c->e || *c->p != '"') {
        return false;
    }
    c->p++;
    while (c->p < c->e) {
        char ch = *c->p++;
        if (ch == '"') {
            if (out && cap > 0) {
                out[n] = '\0';
            }
            return true;
        }
        if (ch == '\\') {
            if (c->p >= c->e) {
                return false;
            }
            ch = *c->p++;
            switch (ch) {
            case '"':
            case '\\':
            case '/':
                break;
            case 'b':
                ch = '\b';
                break;
            case 'f':
                ch = '\f';
                break;
            case 'n':
                ch = '\n';
                break;
            case 'r':
                ch = '\r';
                break;
            case 't':
                ch = '\t';
                break;
            case 'u':
            {
                unsigned v = 0;
                int i;
                if (c->e - c->p < 4) {
                    return false;
                }
                for (i = 0; i < 4; i++) {
                    int h = hex_value(c->p[i]);
                    if (h < 0) {
                        return false;
                    }
                    v = v * 16u + (unsigned)h;
                }
                c->p += 4;
                ch = v < 0x100u ? (char)v : '?';
                break;
            }
            default:
                return false;
            }
        }
        if (out && n < cap - 1) {
            out[n++] = ch;
        }
    }
    return false;
}

static bool take_int(cursor *c, int *out)
{
    long v = 0;
    bool neg = false, any = false;
    skip_ws(c);
    if (c->p < c->e && *c->p == '-') {
        neg = true;
        c->p++;
    }
    while (c->p < c->e && *c->p >= '0' && *c->p <= '9') {
        if (v < 100000000L) {
            v = v * 10 + (*c->p - '0');
        }
        any = true;
        c->p++;
    }
    if (!any) {
        return false;
    }
    /* a fraction or exponent is not an area number */
    if (c->p < c->e && (*c->p == '.' || *c->p == 'e' || *c->p == 'E')) {
        return false;
    }
    *out = (int)(neg ? -v : v);
    return true;
}

/* any value, nested ones included */
static bool skip_value(cursor *c, int depth)
{
    int dummy;
    skip_ws(c);
    if (c->p >= c->e || depth > 16) {
        return false;
    }
    switch (*c->p) {
    case '"':
        return take_string(c, NULL, 0);
    case '{':
        c->p++;
        if (take(c, '}')) {
            return true;
        }
        do {
            if (!take_string(c, NULL, 0) || !take(c, ':') || !skip_value(c, depth + 1)) {
                return false;
            }
        } while (take(c, ','));
        return take(c, '}');
    case '[':
        c->p++;
        if (take(c, ']')) {
            return true;
        }
        do {
            if (!skip_value(c, depth + 1)) {
                return false;
            }
        } while (take(c, ','));
        return take(c, ']');
    case 't':
        return take_word(c, "true");
    case 'f':
        return take_word(c, "false");
    case 'n':
        return take_word(c, "null");
    default:
        if (take_int(c, &dummy)) {
            return true;
        }
        /* a fraction or exponent: skip the rest of the number */
        while (c->p < c->e && SDL_strchr("+-.0123456789eE", *c->p)) {
            c->p++;
        }
        return true;
    }
}

static bool parse_user(cursor *c, presence_user *u)
{
    SDL_zerop(u);
    u->area = -1;
    if (!take(c, '{')) {
        return false;
    }
    if (take(c, '}')) {
        return true;
    }
    do {
        char key[16];
        if (!take_string(c, key, (int)sizeof(key)) || !take(c, ':')) {
            return false;
        }
        if (!SDL_strcmp(key, "name")) {
            if (!take_string(c, u->name, NAME_CAP)) {
                return false;
            }
        } else if (!SDL_strcmp(key, "areaId")) {
            int v;
            if (take_word(c, "null")) {
                u->area = -1;
            } else if (take_int(c, &v)) {
                u->area = v >= 0 ? v : -1;
            } else {
                return false;
            }
        } else if (!SDL_strcmp(key, "mode")) {
            char m[16];
            if (take_word(c, "null")) {
                u->mode = MODE_NONE;
            } else if (take_string(c, m, (int)sizeof(m))) {
                u->mode = !SDL_strcmp(m, "Ranked") ? MODE_RANKED : !SDL_strcmp(m, "Scrimmage") ? MODE_SCRIMMAGE : MODE_NONE;
            } else {
                return false;
            }
        } else if (!skip_value(c, 1)) {
            return false;
        }
    } while (take(c, ','));
    return take(c, '}');
}

bool pk_presence_parse_json(const char *json, int len)
{
    static presence_user users[MAX_USERS];
    const char *key = "\"onlineUsers\"";
    size_t klen = SDL_strlen(key);
    cursor c;
    int n = 0;
    if (!json || len <= 0) {
        return false;
    }
    c.p = json;
    c.e = json + len;
    /* the top-level key: the quoted word followed by a colon */
    for (;;) {
        const char *k = NULL, *p;
        for (p = c.p; (size_t)(c.e - p) >= klen; p++) {
            if (*p == '"' && !SDL_memcmp(p, key, klen)) {
                k = p;
                break;
            }
        }
        if (!k) {
            return false; /* an older server without online presence */
        }
        c.p = k + klen;
        if (take(&c, ':')) {
            break;
        }
    }
    if (!take(&c, '[')) {
        return false;
    }
    if (!take(&c, ']')) {
        do {
            presence_user u;
            if (!parse_user(&c, &u)) {
                return false;
            }
            if (n < MAX_USERS && u.name[0]) {
                users[n++] = u;
            }
        } while (take(&c, ','));
        if (!take(&c, ']')) {
            return false;
        }
    }
    SDL_memcpy(S.users, users, sizeof(users[0]) * (size_t)n);
    S.count = n;
    S.valid = true;
    S.got = SDL_GetTicks();
    return true;
}

/* ---- HTTP ------------------------------------------------------- */

static bool header_has(const char *head, const char *end, const char *name, const char *value)
{
    size_t nl = SDL_strlen(name);
    const char *p = head;
    while (p < end) {
        const char *eol = p;
        while (eol < end && *eol != '\r' && *eol != '\n') {
            eol++;
        }
        if ((size_t)(eol - p) > nl && !SDL_strncasecmp(p, name, nl) && p[nl] == ':') {
            const char *v;
            size_t vl = SDL_strlen(value);
            for (v = p + nl + 1; (size_t)(eol - v) >= vl; v++) {
                if (!SDL_strncasecmp(v, value, vl)) {
                    return true;
                }
            }
        }
        p = eol;
        while (p < end && (*p == '\r' || *p == '\n')) {
            p++;
        }
    }
    return false;
}

/* chunked transfer coding, decoded in place; the new length or -1 */
static int dechunk(char *body, int len)
{
    int in = 0, out = 0;
    for (;;) {
        int size = 0, digits = 0;
        while (in < len && hex_value(body[in]) >= 0) {
            if (size > 0x7ffffff) {
                return -1;
            }
            size = size * 16 + hex_value(body[in++]);
            digits++;
        }
        if (!digits) {
            return -1;
        }
        while (in < len && body[in] != '\n') { /* extensions, CR */
            in++;
        }
        if (in >= len) {
            return -1;
        }
        in++;
        if (size == 0) {
            return out;
        }
        if (size > len - in) {
            return -1;
        }
        SDL_memmove(body + out, body + in, (size_t)size);
        out += size;
        in += size;
        if (in < len && body[in] == '\r') {
            in++;
        }
        if (in < len && body[in] == '\n') {
            in++;
        }
    }
}

bool pk_presence_parse_response(const char *resp, int len)
{
    const char *body = NULL, *p;
    static char copy[PRESENCE_BUF];
    int blen;
    if (!resp || len < 12 || SDL_strncmp(resp, "HTTP/1.", 7) != 0 || SDL_strncmp(resp + 8, " 200", 4) != 0) {
        return false;
    }
    for (p = resp; p + 3 < resp + len; p++) {
        if (p[0] == '\r' && p[1] == '\n' && p[2] == '\r' && p[3] == '\n') {
            body = p + 4;
            break;
        }
    }
    if (!body) {
        return false;
    }
    blen = (int)(resp + len - body);
    if (header_has(resp, body, "Transfer-Encoding", "chunked")) {
        if (blen > (int)sizeof(copy)) {
            return false;
        }
        SDL_memcpy(copy, body, (size_t)blen);
        blen = dechunk(copy, blen);
        return blen >= 0 && pk_presence_parse_json(copy, blen);
    }
    return pk_presence_parse_json(body, blen);
}

static void request_close(void)
{
    if (S.sock) {
        NET_DestroyStreamSocket(S.sock);
    }
    if (S.addr) {
        NET_UnrefAddress(S.addr);
    }
    S.sock = NULL;
    S.addr = NULL;
    S.stage = 0;
}

static void request_done(bool ok, const char *why)
{
    Uint64 now = SDL_GetTicks();
    request_close();
    if (ok) {
        S.next = now + PRESENCE_EVERY_MS;
        S.failed_logged = false;
    } else {
        S.next = now + PRESENCE_RETRY_MS;
        if (!S.failed_logged) { /* once until it works again */
            PK_INFO("presence: no player count from %s: %s", S.host, why);
            S.failed_logged = true;
        }
    }
}

static void request_start(Uint64 now)
{
    if (!S.buf) {
        S.buf = (char *)SDL_malloc(PRESENCE_BUF);
        if (!S.buf) {
            S.next = now + PRESENCE_RETRY_MS;
            return;
        }
    }
    S.len = 0;
    S.started = now;
    S.addr = NET_ResolveHostname(S.host);
    if (!S.addr) {
        request_done(false, "host lookup failed");
        return;
    }
    S.stage = 1;
}

static void request_step(Uint64 now)
{
    if (S.stage && now - S.started > PRESENCE_TIMEOUT) {
        request_done(false, "timed out");
        return;
    }
    if (S.stage == 1) {
        if (!S.sock) {
            NET_Status st = NET_GetAddressStatus(S.addr);
            if (st == NET_FAILURE) {
                request_done(false, "host lookup failed");
                return;
            }
            if (st != NET_SUCCESS) {
                return;
            }
            S.sock = NET_CreateClient(S.addr, PRESENCE_PORT, 0);
            if (!S.sock) {
                request_done(false, "no connection");
                return;
            }
        }
        switch (NET_GetConnectionStatus(S.sock)) {
        case NET_SUCCESS:
        {
            char req[320];
            int n = SDL_snprintf(req, sizeof(req),
                                 "GET " PRESENCE_PATH " HTTP/1.0\r\n"
                                 "Host: %s\r\n"
                                 "Accept: application/json\r\n"
                                 "Cache-Control: no-cache\r\n"
                                 "Connection: close\r\n\r\n",
                                 S.host);
            if (n <= 0 || n >= (int)sizeof(req) || !NET_WriteToStreamSocket(S.sock, req, n)) {
                request_done(false, "could not send");
                return;
            }
            S.stage = 2;
            break;
        }
        case NET_FAILURE:
            request_done(false, "connection failed");
            return;
        default:
            return;
        }
    }
    if (S.stage == 2) {
        for (;;) {
            int n = NET_ReadFromStreamSocket(S.sock, S.buf + S.len, PRESENCE_BUF - S.len);
            if (n > 0) {
                S.len += n;
                if (S.len >= PRESENCE_BUF) {
                    request_done(false, "answer too large");
                    return;
                }
            } else if (n < 0) { /* closed: the answer is complete */
                bool ok = pk_presence_parse_response(S.buf, S.len);
                request_done(ok, "no online users in the answer");
                return;
            } else {
                return;
            }
        }
    }
}

/* --online-preview: fictional players, 0 to 3 in Scrimmage and 0 or 1
 * in Ranked per area, so every area shows a number at some point */
static void preview_sample(void)
{
    int a, n = 0;
    for (a = 0; a < 42 && n < MAX_USERS - 4; a++) {
        int scrimmage = (a * 5 + 3) % 4, ranked = (a * 3) % 7 < 2, k;
        for (k = 0; k < scrimmage + ranked; k++) {
            presence_user *u = &S.users[n++];
            SDL_snprintf(u->name, sizeof(u->name), "Preview %d", n);
            u->area = a;
            u->mode = k < scrimmage ? MODE_SCRIMMAGE : MODE_RANKED;
        }
    }
    S.count = n;
    S.valid = true;
    S.got = SDL_GetTicks();
}

static void preview_load(void)
{
    size_t size = 0;
    char *json;
    if (!S.preview_file[0]) {
        preview_sample();
        return;
    }
    json = (char *)SDL_LoadFile(S.preview_file, &size);
    if (!json || size > PRESENCE_BUF || !pk_presence_parse_json(json, (int)size)) {
        if (!S.failed_logged) {
            PK_INFO("presence: no online users in %s", S.preview_file);
            S.failed_logged = true;
        }
        S.got = SDL_GetTicks(); /* keeps the last good data, tries again later */
    } else {
        S.failed_logged = false;
    }
    SDL_free(json);
}

void pk_presence_want(const char *host)
{
    Uint64 now = SDL_GetTicks();
    if (S.preview) {
        if (!S.got || now - S.got >= PRESENCE_EVERY_MS) {
            preview_load();
        }
        return;
    }
    if (!S.enabled || !host || !*host || !pk_online_network_available()) {
        return;
    }
    if (SDL_strcmp(host, S.host) != 0) {
        request_close();
        pk_presence_reset();
        SDL_strlcpy(S.host, host, sizeof(S.host));
        S.next = 0;
        S.failed_logged = false;
    }
    if (S.stage && now - S.last_want > PRESENCE_LEFT_MS) {
        request_close(); /* left mid-request: start again */
        S.next = 0;
    }
    S.last_want = now;
    if (!S.stage) {
        if (now < S.next) {
            return;
        }
        request_start(now);
    }
    request_step(now);
}

/* the server's player IDs are ASCII-case-insensitive names; other bytes
 * compare as they are */
static bool same_name(const char *a, const char *b)
{
    for (;; a++, b++) {
        char x = *a, y = *b;
        if (x >= 'A' && x <= 'Z') {
            x = (char)(x - 'A' + 'a');
        }
        if (y >= 'A' && y <= 'Z') {
            y = (char)(y - 'A' + 'a');
        }
        if (x != y) {
            return false;
        }
        if (!x) {
            return true;
        }
    }
}

static int mode_of(const char *room)
{
    if (room && !SDL_strcasecmp(room, "Ranked")) {
        return MODE_RANKED;
    }
    if (room && !SDL_strcasecmp(room, "Scrimmage")) {
        return MODE_SCRIMMAGE;
    }
    return MODE_NONE;
}

static int count(const char *room, int area, const char *self)
{
    int mode = mode_of(room), i, n = 0;
    if (!S.enabled || !S.valid || mode == MODE_NONE || SDL_GetTicks() - S.got > PRESENCE_STALE_MS) {
        return PK_PRESENCE_UNKNOWN;
    }
    for (i = 0; i < S.count; i++) {
        const presence_user *u = &S.users[i];
        if (u->mode != mode || (area >= 0 && u->area != area)) {
            continue;
        }
        if (self && *self && same_name(u->name, self)) {
            continue;
        }
        n++;
    }
    return n;
}

int pk_presence_room(const char *room, const char *self) { return count(room, -1, self); }

int pk_presence_area(const char *room, int area, const char *self)
{
    return area < 0 ? PK_PRESENCE_UNKNOWN : count(room, area, self);
}
