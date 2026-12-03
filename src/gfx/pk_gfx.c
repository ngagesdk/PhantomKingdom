/* SPDX-License-Identifier: MIT */
#include "gfx/pk_gfx.h"
#include "core/pk_log.h"
#include "core/pk_reset.h"
#include "core/pk_text.h"
#include "gfx/pk_font.h"
#include "gfx/pk_mbm.h"

#include <SDL3/SDL.h>

#define PK_MAX_IMAGES 1024

typedef struct cached
{
    pk_image img;
    bool loaded;
    bool masked;
} cached;

static struct
{
    pk_mbm mbm[PK_BANK_COUNT];
    cached *cache[PK_BANK_COUNT];
    Uint32 fb[PK_SCREEN_W * PK_SCREEN_H];
    pk_rect clip;
} G;

static const char *const k_bank_files[PK_BANK_COUNT] = { "pokekin.mbm", "pokeport.mbm" };

bool pk_gfx_init(void)
{
    int b;
    SDL_zero(G);
    for (b = 0; b < PK_BANK_COUNT; b++) {
        if (!pk_mbm_open(&G.mbm[b], k_bank_files[b])) {
            pk_gfx_quit();
            return false;
        }
        G.cache[b] = (cached *)SDL_calloc((size_t)G.mbm[b].count, sizeof(cached));
        if (!G.cache[b]) {
            pk_gfx_quit();
            return false;
        }
    }
    pk_gfx_set_clip(NULL);
    PK_INFO("gfx: %d main bitmaps, %d portrait bitmaps", G.mbm[0].count, G.mbm[1].count);
    return true;
}

void pk_gfx_quit(void)
{
    int b;
    pk_gfx_release_all();
    for (b = 0; b < PK_BANK_COUNT; b++) {
        SDL_free(G.cache[b]);
        G.cache[b] = NULL;
        pk_mbm_close(&G.mbm[b]);
    }
}

int pk_gfx_bank_count(pk_bank bank)
{
    return bank < PK_BANK_COUNT ? G.mbm[bank].count : 0;
}

/* Port: marks margin strips inside a white area of a unit sheet (see
 * pk_gfx_image). wm holds 5 for the area's pixels (listed in pts), the
 * 4x4 cells of the 4 pixel grid that the area fills completely are
 * candidates. A run of at least 8 such cells in a row or column, each
 * of them at most 2 cells thick across the run, is set to 4 (margin). */
static void clear_strips(Uint8 *wm, int w, int h, const int *pts, int n)
{
    int cw = w / 4, ch = h / 4, q, x, y, dx, dy, pass;
    int x0 = cw, y0 = ch, x1 = -1, y1 = -1, bw, bh;
    Uint8 *cell, *thin;

    for (q = 0; q < n; q++) {
        x = (pts[q] % w) / 4;
        y = (pts[q] / w) / 4;
        if (x < cw && y < ch) {
            x0 = SDL_min(x0, x);
            y0 = SDL_min(y0, y);
            x1 = SDL_max(x1, x);
            y1 = SDL_max(y1, y);
        }
    }
    if (x1 < x0 || y1 < y0) {
        return;
    }
    bw = x1 - x0 + 1;
    bh = y1 - y0 + 1;
    cell = (Uint8 *)SDL_calloc((size_t)bw * (size_t)bh, 2);
    if (!cell) {
        return;
    }
    thin = cell + (size_t)bw * (size_t)bh;
    for (y = 0; y < bh; y++) {
        for (x = 0; x < bw; x++) {
            int full = 1;
            for (dy = 0; dy < 4 && full; dy++) {
                for (dx = 0; dx < 4; dx++) {
                    if (wm[((y0 + y) * 4 + dy) * w + (x0 + x) * 4 + dx] != 5) {
                        full = 0;
                        break;
                    }
                }
            }
            cell[y * bw + x] = (Uint8)full;
        }
    }
    /* pass 0: vertical strips (thin across x), pass 1: horizontal ones */
    for (pass = 0; pass < 2; pass++) {
        int na = pass ? bw : bh, nb = pass ? bh : bw, a, b, s, e;
#define CELL(a_, b_) (pass ? cell[(b_) * bw + (a_)] : cell[(a_) * bw + (b_)])
#define THIN(a_, b_) (pass ? thin[(b_) * bw + (a_)] : thin[(a_) * bw + (b_)])
        /* thickness: run of full cells across the strip direction */
        for (a = 0; a < na; a++) {
            for (b = 0; b < nb; b = e) {
                for (s = b; s < nb && !CELL(a, s); s++) {
                }
                for (e = s; e < nb && CELL(a, e); e++) {
                }
                for (q = s; q < e; q++) {
                    if (pass) {
                        thin[q * bw + a] = (Uint8)(e - s <= 2);
                    } else {
                        thin[a * bw + q] = (Uint8)(e - s <= 2);
                    }
                }
                if (e == s) {
                    e++;
                }
            }
        }
        /* runs of thin cells along the strip direction */
        for (b = 0; b < nb; b++) {
            for (a = 0; a < na; a = e) {
                for (s = a; s < na && !THIN(s, b); s++) {
                }
                for (e = s; e < na && THIN(e, b); e++) {
                }
                if (e - s >= 8) {
                    for (q = s; q < e; q++) {
                        int cx = x0 + (pass ? q : b), cy = y0 + (pass ? b : q);
                        for (dy = 0; dy < 4; dy++) {
                            for (dx = 0; dx < 4; dx++) {
                                wm[(cy * 4 + dy) * w + cx * 4 + dx] = 4;
                            }
                        }
                    }
                }
                if (e == s) {
                    e++;
                }
            }
        }
        SDL_memset(thin, 0, (size_t)bw * (size_t)bh);
#undef CELL
#undef THIN
    }
    SDL_free(cell);
}

const pk_image *pk_gfx_image(pk_bank bank, int id, bool with_mask)
{
    cached *c;
    int w, h, mw, mh, i;
    Uint32 *px, *mask;

    if (bank >= PK_BANK_COUNT || !G.cache[bank] || id < 0 || id >= G.mbm[bank].count) {
        return NULL;
    }
    c = &G.cache[bank][id];
    if (c->loaded && c->masked == with_mask) {
        return &c->img;
    }
    if (c->loaded) {
        SDL_free(c->img.px);
        c->loaded = false;
    }
    if (!pk_mbm_decode(&G.mbm[bank], id, &w, &h, &px)) {
        PK_WARN("gfx: cannot decode bitmap %d of bank %d", id, (int)bank);
        return NULL;
    }
    if (with_mask && pk_mbm_decode(&G.mbm[bank], id + 1, &mw, &mh, &mask)) {
        if (mw == w && mh == h) {
            for (i = 0; i < w * h; i++) {
                if (mask[i] & 0x00FFFFFFu) {
                    px[i] &= 0x00FFFFFFu;
                }
            }
        } else {
            PK_WARN("gfx: mask %d does not match bitmap %d", id + 1, id);
        }
        SDL_free(mask);
        /* Unit sprite sheets (images 0x102 + type * 2) keep their white
         * frame margins opaque in the mask; the original shows no such
         * margins. Port: the margins are white areas laid out on a 4 pixel
         * grid. A white area becomes transparent if it is connected to the
         * sheet border, or if it consists (85 % or more) of whole 4x4
         * cells of that grid, like the strips enclosed between frames.
         * In other white areas, straight runs of whole cells (at least 8
         * cells long and at most 2 cells thick) are margin strips touching
         * a sprite's white. White drawn as part of a sprite (the
         * Necromancer's skull, highlights, spell effects) is irregular
         * and stays. */
        if (bank == PK_BANK_MAIN && id >= 0x102 && id < 0x102 + 115 * 2) {
            Uint8 *wm = (Uint8 *)SDL_calloc((size_t)w * (size_t)h, 1);
            int *queue = (int *)SDL_malloc(sizeof(int) * (size_t)w * (size_t)h);
            int x, y;
            Uint32 key = 0x00FFFFFFu;
            { /* the margin colour: white, or the commonest light opaque
               * colour on the sheet border (some sheets use 0xEEEEFF,
               * 0xEEEEEE, ...) */
                Uint32 cand[8] = { 0 };
                int cnt[8] = { 0 }, n = 0, k, best = -1;
                for (i = 0; i < w * h; i++) {
                    Uint32 pc = px[i];
                    int r = (int)((pc >> 16) & 0xff), gg = (int)((pc >> 8) & 0xff), bb = (int)(pc & 0xff);
                    x = i % w;
                    y = i / w;
                    if ((x != 0 && x != w - 1 && y != 0 && y != h - 1) || !(pc & 0xFF000000u) ||
                        r + gg + bb <= 600) {
                        continue;
                    }
                    pc &= 0x00FFFFFFu;
                    for (k = 0; k < n && cand[k] != pc; k++) {
                    }
                    if (k == n) {
                        if (n == 8) {
                            continue;
                        }
                        cand[n] = pc;
                        n++;
                    }
                    cnt[k]++;
                }
                for (k = 0; k < n; k++) {
                    if (best < 0 || cnt[k] > cnt[best]) {
                        best = k;
                    }
                }
                if (best >= 0 && cnt[best] > 16) {
                    key = cand[best];
                }
            }
            if (wm && queue) {
                int head = 0, tail = 0;
                /* wm: 1 = margin colour, 2 = margin (reached from the border) */
                for (i = 0; i < w * h; i++) {
                    Uint32 pc = px[i] & 0x00FFFFFFu;
                    wm[i] = (Uint8)((px[i] & 0xFF000000u) && (pc == 0x00FFFFFFu || pc == key));
                }
                for (i = 0; i < w * h; i++) {
                    x = i % w;
                    y = i / w;
                    /* lone white pixels (highlights) stay */
                    if (wm[i] && (x == 0 || x == w - 1 || y == 0 || y == h - 1) &&
                        ((x > 0 && wm[i - 1]) || (x + 1 < w && wm[i + 1]) || (y > 0 && wm[i - w]) ||
                         (y + 1 < h && wm[i + w]))) {
                        wm[i] = 2;
                        queue[tail++] = i;
                    }
                }
                while (head < tail) {
                    int k = queue[head++], nb[4], j;
                    x = k % w;
                    y = k / w;
                    nb[0] = x > 0 ? k - 1 : -1;
                    nb[1] = x + 1 < w ? k + 1 : -1;
                    nb[2] = y > 0 ? k - w : -1;
                    nb[3] = y + 1 < h ? k + w : -1;
                    for (j = 0; j < 4; j++) {
                        if (nb[j] >= 0 && wm[nb[j]] == 1) {
                            wm[nb[j]] = 2;
                            queue[tail++] = nb[j];
                        }
                    }
                }
                /* enclosed areas: 3 = being measured, 4 = margin, 5 = kept */
                for (i = 0; i < w * h; i++) {
                    int n, cells, q, k;
                    if (wm[i] != 1) {
                        continue;
                    }
                    head = 0;
                    tail = 0;
                    wm[i] = 3;
                    queue[tail++] = i;
                    while (head < tail) {
                        int nb[4], j;
                        k = queue[head++];
                        x = k % w;
                        y = k / w;
                        nb[0] = x > 0 ? k - 1 : -1;
                        nb[1] = x + 1 < w ? k + 1 : -1;
                        nb[2] = y > 0 ? k - w : -1;
                        nb[3] = y + 1 < h ? k + w : -1;
                        for (j = 0; j < 4; j++) {
                            if (nb[j] >= 0 && wm[nb[j]] == 1) {
                                wm[nb[j]] = 3;
                                queue[tail++] = nb[j];
                            }
                        }
                    }
                    n = tail;
                    cells = 0;
                    for (q = 0; q < n; q++) {
                        int cx, cy, dx, dy, full = 1;
                        k = queue[q];
                        cx = (k % w) & ~3;
                        cy = (k / w) & ~3;
                        if (cx + 4 > w || cy + 4 > h) {
                            continue;
                        }
                        for (dy = 0; dy < 4 && full; dy++) {
                            for (dx = 0; dx < 4; dx++) {
                                if (wm[(cy + dy) * w + cx + dx] != 3) {
                                    full = 0;
                                    break;
                                }
                            }
                        }
                        cells += full;
                    }
                    for (q = 0; q < n; q++) {
                        wm[queue[q]] = (Uint8)(n >= 16 && cells * 100 >= n * 85 ? 4 : 5);
                    }
                    if (cells >= 8 * 16 && wm[i] == 5) {
                        clear_strips(wm, w, h, queue, n);
                    }
                }
                for (i = 0; i < w * h; i++) {
                    if (wm[i] == 2 || wm[i] == 4) {
                        px[i] &= 0x00FFFFFFu;
                    }
                }
            }
            SDL_free(queue);
            SDL_free(wm);
            /* Four sheets (types 0x11, 0x1e, 0x35, 0x54 in the known data)
             * were saved again with a size in twips, and saved mirrored:
             * their frame tables only fit the flipped bitmap. */
            {
                pk_mbm_info inf;
                if (pk_mbm_info_at(&G.mbm[bank], id, &inf) && inf.twips_w != 0) {
                    for (y = 0; y < h; y++) {
                        Uint32 *row = px + (size_t)y * (size_t)w;
                        for (x = 0; x < w / 2; x++) {
                            Uint32 t = row[x];
                            row[x] = row[w - 1 - x];
                            row[w - 1 - x] = t;
                        }
                    }
                }
            }
        }
    }
    c->img.w = w;
    c->img.h = h;
    c->img.px = px;
    c->loaded = true;
    c->masked = with_mask;
    return &c->img;
}

void pk_gfx_release(pk_bank bank, int id)
{
    if (bank < PK_BANK_COUNT && G.cache[bank] && id >= 0 && id < G.mbm[bank].count && G.cache[bank][id].loaded) {
        SDL_free(G.cache[bank][id].img.px);
        SDL_zero(G.cache[bank][id]);
    }
}

void pk_gfx_release_all(void)
{
    int b, i;
    for (b = 0; b < PK_BANK_COUNT; b++) {
        for (i = 0; G.cache[b] && i < G.mbm[b].count; i++) {
            pk_gfx_release((pk_bank)b, i);
        }
    }
}

Uint32 *pk_gfx_framebuffer(void) { return G.fb; }

void pk_gfx_set_clip(const pk_rect *r)
{
    pk_rect s = { 0, 0, PK_SCREEN_W, PK_SCREEN_H };
    if (r) {
        int x0 = SDL_max(r->x, 0), y0 = SDL_max(r->y, 0);
        int x1 = SDL_min(r->x + r->w, PK_SCREEN_W), y1 = SDL_min(r->y + r->h, PK_SCREEN_H);
        s.x = x0;
        s.y = y0;
        s.w = SDL_max(x1 - x0, 0);
        s.h = SDL_max(y1 - y0, 0);
    }
    G.clip = s;
}

void pk_gfx_clear(pk_color c)
{
    int i;
    for (i = 0; i < PK_SCREEN_W * PK_SCREEN_H; i++) {
        G.fb[i] = c | 0xFF000000u;
    }
}

void pk_gfx_fill(int x, int y, int w, int h, pk_color c)
{
    pk_gfx_fill_blend(x, y, w, h, c, 256);
}

static Uint32 mix(Uint32 a, Uint32 b, int t) /* t of 256 towards b */
{
    Uint32 rb = (((a & 0xFF00FF) * (Uint32)(256 - t) + (b & 0xFF00FF) * (Uint32)t) >> 8) & 0xFF00FF;
    Uint32 g = (((a & 0x00FF00) * (Uint32)(256 - t) + (b & 0x00FF00) * (Uint32)t) >> 8) & 0x00FF00;
    return 0xFF000000u | rb | g;
}

void pk_gfx_fill_blend(int x, int y, int w, int h, pk_color c, int alpha)
{
    int x0 = SDL_max(x, G.clip.x), y0 = SDL_max(y, G.clip.y);
    int x1 = SDL_min(x + w, G.clip.x + G.clip.w), y1 = SDL_min(y + h, G.clip.y + G.clip.h);
    int i, j;
    for (j = y0; j < y1; j++) {
        Uint32 *d = G.fb + j * PK_SCREEN_W;
        for (i = x0; i < x1; i++) {
            d[i] = alpha >= 256 ? (c | 0xFF000000u) : mix(d[i], c, alpha);
        }
    }
}

void pk_gfx_blit(const pk_image *img, int sx, int sy, int sw, int sh, int dx, int dy, int flags)
{
    int i, j;
    if (!img || !img->px) {
        return;
    }
    /* clip the source rectangle to the image */
    if (sx < 0) {
        sw += sx;
        dx -= (flags & PK_BLIT_FLIP_X) ? 0 : sx;
        sx = 0;
    }
    if (sy < 0) {
        sh += sy;
        dy -= sy;
        sy = 0;
    }
    if (sx + sw > img->w) {
        sw = img->w - sx;
    }
    if (sy + sh > img->h) {
        sh = img->h - sy;
    }
    for (j = 0; j < sh; j++) {
        int y = dy + j;
        const Uint32 *s;
        Uint32 *d;
        if (y < G.clip.y || y >= G.clip.y + G.clip.h) {
            continue;
        }
        s = img->px + (size_t)(sy + j) * (size_t)img->w + sx;
        d = G.fb + y * PK_SCREEN_W;
        for (i = 0; i < sw; i++) {
            int x = dx + i;
            Uint32 p = (flags & PK_BLIT_FLIP_X) ? s[sw - 1 - i] : s[i];
            if (x < G.clip.x || x >= G.clip.x + G.clip.w) {
                continue;
            }
            if ((flags & PK_BLIT_OPAQUE) || (p >> 24)) {
                d[x] = p | 0xFF000000u;
            }
        }
    }
}

void pk_gfx_blit_or(const pk_image *img, int sx, int sy, int sw, int sh, int dx, int dy)
{
    int i, j;
    if (!img || !img->px || sx < 0 || sy < 0) {
        return;
    }
    if (sx + sw > img->w) {
        sw = img->w - sx;
    }
    if (sy + sh > img->h) {
        sh = img->h - sy;
    }
    for (j = 0; j < sh; j++) {
        int y = dy + j;
        if (y < G.clip.y || y >= G.clip.y + G.clip.h) {
            continue;
        }
        for (i = 0; i < sw; i++) {
            int x = dx + i;
            if (x >= G.clip.x && x < G.clip.x + G.clip.w) {
                G.fb[y * PK_SCREEN_W + x] |= img->px[(size_t)(sy + j) * (size_t)img->w + sx + i] | 0xFF000000u;
            }
        }
    }
}

void pk_gfx_draw(const pk_image *img, int dx, int dy)
{
    if (img) {
        pk_gfx_blit(img, 0, 0, img->w, img->h, dx, dy, 0);
    }
}

void pk_gfx_fade(int level)
{
    int i, t;
    Uint32 to;
    if (level == 0) {
        return;
    }
    to = level > 0 ? 0xFF000000u : 0xFFFFFFFFu;
    t = SDL_min(SDL_abs(level), 16) * 16;
    for (i = 0; i < PK_SCREEN_W * PK_SCREEN_H; i++) {
        G.fb[i] = mix(G.fb[i], to, t);
    }
}

int pk_gfx_line_height(int font)
{
    return pk_font_height((pk_font_id)font);
}

int pk_gfx_text_width(int font, const Uint16 *s)
{
    int w = 0, best = 0;
    for (; *s; s++) {
        if (*s == '\n') {
            best = SDL_max(best, w);
            w = 0;
        } else {
            w += pk_font_glyph((pk_font_id)font, *s)->move;
        }
    }
    return SDL_max(best, w);
}

static void draw_glyph(const pk_glyph *g, int pen, int baseline, const pk_rect *box, pk_color c)
{
    int r, x, bpr = (g->width + 7) / 8;
    for (r = 0; r < g->height; r++) {
        int y = baseline - g->ascent + r;
        if (y < box->y || y >= box->y + box->h || y < G.clip.y || y >= G.clip.y + G.clip.h) {
            continue;
        }
        for (x = 0; x < g->width; x++) {
            int px = pen + g->left + x;
            if ((g->rows[r * bpr + (x >> 3)] & (0x80 >> (x & 7))) && px >= box->x && px < box->x + box->w &&
                px >= G.clip.x && px < G.clip.x + G.clip.w) {
                G.fb[y * PK_SCREEN_W + px] = c | 0xFF000000u;
            }
        }
    }
}

void pk_gfx_text(int font, int x, int y, const Uint16 *s, pk_color c, pk_align align)
{
    pk_font_id f = (pk_font_id)font;
    while (*s) {
        const Uint16 *e = s;
        int n = 0, tw, bw, pen;
        pk_rect box;
        while (*e && *e != '\n') {
            e++;
            n++;
        }
        tw = pk_font_text_width(f, s, n);
        bw = tw + 5;
        box.y = y - pk_font_height(f) + 2;
        box.h = pk_font_height(f);
        if (align == PK_ALIGN_CENTER) {
            box.x = x - bw / 2;
            box.w = 2 * (bw / 2);
            pen = box.x + (box.w - tw) / 2;
        } else if (align == PK_ALIGN_RIGHT) {
            box.x = x - bw;
            box.w = bw;
            pen = x - tw - 2;
        } else {
            box.x = x;
            box.w = bw;
            pen = x + 2;
        }
        for (; s < e; s++) {
            const pk_glyph *g = pk_font_glyph(f, *s);
            draw_glyph(g, pen, y, &box, c);
            pen += g->move;
        }
        if (*s == '\n') {
            s++;
            y += pk_font_height(f);
        }
    }
}

void pk_gfx_text_utf8(int font, int x, int y, const char *s, pk_color c, pk_align align)
{
    Uint16 buf[PK_TEXT_MAX];
    pk_text_from_utf8(s, buf, PK_TEXT_MAX);
    pk_gfx_text(font, x, y, buf, c, align);
}

/* port: static state back to program start (core/pk_reset.h) */
void pk_reset_gfx(void)
{
    SDL_zero(G);
}
