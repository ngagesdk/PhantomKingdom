/* SPDX-License-Identifier: MIT */
/* Unit tests that need no game data. */
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include "core/pk_app.h"
#include "core/pk_fs.h"
#include "core/pk_text.h"
#include "engine/pk_game.h"
#include "game/pk_battle.h"
#include "game/pk_data.h"
#include "game/pk_help.h"
#include "game/pk_scenes.h"
#include "game/pk_world.h"
#include "game/ui_dialog.h"
#include "gfx/pk_font.h"
#include "gfx/pk_mbm.h"
#include "input/pk_input.h"
#include "net/pk_arena.h"
#include "net/pk_identity.h"
#include "net/pk_online.h"
#include "net/pk_presence.h"
#include "net/pk_snap.h"

static int g_fail, g_run;

#define CHECK(c)                                               \
    do {                                                       \
        g_run++;                                               \
        if (!(c)) {                                            \
            g_fail++;                                          \
            SDL_Log("FAIL %s:%d: %s", __FILE__, __LINE__, #c); \
        }                                                      \
    } while (0)

static void SDLCALL capture_log(void *userdata, int category, SDL_LogPriority priority, const char *message)
{
    char *log = (char *)userdata;
    (void)category;
    (void)priority;
    SDL_strlcat(log, message, 2048);
    SDL_strlcat(log, "\n", 2048);
}

static void test_ranked_server(void)
{
    CHECK(pk_online_is_ranked_server(true, "phantom-kingdom.de", "Ranked"));
    CHECK(pk_online_is_ranked_server(true, "phantom-kingdom.de", "ranked"));
    CHECK(!pk_online_is_ranked_server(false, "phantom-kingdom.de", "Ranked"));
    CHECK(!pk_online_is_ranked_server(true, "phantom-kingdom.de", "Scrimmage"));
    CHECK(!pk_online_is_ranked_server(true, "localhost", "Ranked"));
    CHECK(!pk_online_is_ranked_server(true, NULL, "Ranked"));
    CHECK(!pk_online_is_ranked_server(true, "phantom-kingdom.de", NULL));
}

static void test_network_unavailable(void)
{
    pk_online_set_network_available(false);
    CHECK(!pk_online_start("example.test", "user", "password", "000000000000000"));
    CHECK(pk_online_get_state() == PK_ONLINE_FAILED);
    CHECK(!SDL_strcmp(pk_online_status(), "network unavailable"));
    pk_online_set_network_available(true);
    CHECK(!pk_online_start(NULL, "user", "password", "000000000000000"));
    CHECK(pk_online_get_state() == PK_ONLINE_FAILED);
    CHECK(!SDL_strcmp(pk_online_status(), "missing login details"));
    pk_online_stop();
    pk_online_set_network_available(false);
}

static void test_luhn(void)
{
    /* 490154203237518 is the textbook IMEI example */
    CHECK(pk_luhn_digit("49015420323751") == '8');
    CHECK(pk_imei_is_valid("490154203237518"));
    CHECK(!pk_imei_is_valid("490154203237519"));
    CHECK(!pk_imei_is_valid("49015420323751"));
    CHECK(!pk_imei_is_valid("49015420323751a"));
}

static void put32(Uint8 *p, Uint32 v)
{
    p[0] = (Uint8)v;
    p[1] = (Uint8)(v >> 8);
    p[2] = (Uint8)(v >> 16);
    p[3] = (Uint8)(v >> 24);
}

static void test_mbm(void)
{
    /* One 3x2 12 bpp bitmap with 12-bit RLE: row stride is 8 bytes
     * (4 pixels incl. padding), so 8 pixels in total:
     * 3 x red (0xF00), 1 pad, 3 x blue (0x00F), 1 pad. */
    Uint8 *f = (Uint8 *)SDL_calloc(1, 256);
    Uint8 *bm = f + 20;
    Uint16 rle[] = { 0x2F00, 0x0000, 0x200F, 0x0000 };
    pk_mbm m;
    int w = 0, h = 0, i;
    Uint32 *px = NULL;
    size_t hdr = 40, data = sizeof(rle), total = 20 + hdr + data;

    put32(f, 0x10000037);
    put32(f + 4, 0x10000042);
    put32(f + 16, (Uint32)total);
    put32(bm, (Uint32)(hdr + data));
    put32(bm + 4, (Uint32)hdr);
    put32(bm + 8, 3);
    put32(bm + 12, 2);
    put32(bm + 24, 12);
    put32(bm + 28, 1);
    put32(bm + 36, 2);
    for (i = 0; i < 4; i++) {
        bm[hdr + 2 * i] = (Uint8)(rle[i] & 0xff);
        bm[hdr + 2 * i + 1] = (Uint8)(rle[i] >> 8);
    }
    put32(f + total, 1);
    put32(f + total + 4, 20);
    CHECK(pk_mbm_open_mem(&m, f, total + 8));
    CHECK(m.count == 1);
    CHECK(pk_mbm_decode(&m, 0, &w, &h, &px));
    CHECK(w == 3 && h == 2);
    if (px) {
        CHECK(px[0] == 0xFFFF0000u && px[2] == 0xFFFF0000u);
        CHECK(px[3] == 0xFF0000FFu && px[5] == 0xFF0000FFu);
        SDL_free(px);
    }
    pk_mbm_close(&m);
}

static void test_text(void)
{
    const Uint8 rec[] = { 'H', 0, 'i', 0, '\n', 0, 0xE9, 0, 0x1B, 0, 'X', 0 };
    Uint16 out[16];
    char u8[32];
    CHECK(pk_text_decode(rec, 6, out, 16) == 4);
    CHECK(out[0] == 'H' && out[2] == '\n' && out[3] == 0xE9);
    pk_text_to_utf8(out, u8, sizeof(u8));
    CHECK(SDL_strcmp(u8, "Hi\n\xC3\xA9") == 0);
}

static void test_snap(void)
{
    Uint8 buf[64], dg[68];
    const Uint8 payload[3] = { 1, 2, 3 };
    pk_snap_msg m, out[4];
    int n, k;
    SDL_zero(m);
    m.flags = PK_SNAP_F_RELIABLE | PK_SNAP_F_SINGLE;
    m.cmd_seq = 7;
    m.op = PK_SNAP_OP_DATA_SERVER;
    m.user_id = 0x01020304;
    m.seq = 5;
    m.ack = 9;
    m.payload = payload;
    m.len = 3;
    n = pk_snap_encode(buf, sizeof(buf), &m);
    CHECK(n == 19);
    CHECK(buf[0] == 0xA0 && buf[1] == 19 && buf[3] == 17 && buf[4] == 1 && buf[7] == 4);
    SDL_memcpy(dg, buf, (size_t)n);
    dg[n] = 0xBA;
    dg[n + 1] = 0x47;
    dg[n + 2] = 0x66;
    dg[n + 3] = 0x11;
    k = pk_snap_decode(dg, n + 4, out, 4);
    CHECK(k == 1);
    CHECK(out[0].op == 17 && out[0].seq == 5 && out[0].ack == 9 && out[0].len == 3 && out[0].payload[2] == 3);
    CHECK(out[0].flags == (PK_SNAP_F_RELIABLE | PK_SNAP_F_SINGLE));
    dg[n] = 0; /* bad trailer */
    CHECK(pk_snap_decode(dg, n + 4, out, 4) < 0);
}

static void test_arena(void)
{
    char req[2048];
    int n = pk_arena_build_request(req, sizeof(req), "arena.n-gage.com", "a<b", "pw", "001234567890128");
    CHECK(n > 0);
    CHECK(SDL_strstr(req, "POST /services/Community HTTP/1.1") == req);
    CHECK(SDL_strstr(req, "<username xsi:type=\"xsd:string\">a&lt;b</username>") != NULL);
    CHECK(SDL_strstr(req, "<imei xsi:type=\"xsd:string\">001234567890128</imei>") != NULL);
    CHECK(SDL_strstr(req, "SOAPAction: \"authenticateUser2\"") != NULL);
}

static void test_font(void)
{
    const Uint16 quit[] = { 'Q', 'u', 'i', 't', 0 };
    const pk_glyph *g;
    /* no data folder: the shipped font files are used */
    CHECK(pk_font_init());
    CHECK(pk_font_height(PK_FONT_LEGEND) == 12 && pk_font_ascent(PK_FONT_LEGEND) == 10);
    CHECK(pk_font_height(PK_FONT_DENSE) == 12 && pk_font_ascent(PK_FONT_DENSE) == 10);
    g = pk_font_glyph(PK_FONT_LEGEND, 'A');
    CHECK(g->cp == 'A' && g->width > 0 && g->height > 0 && g->height <= 12);
    CHECK(pk_font_glyph(PK_FONT_LEGEND, 0x2122)->cp == 0x2122); /* trade mark sign */
    CHECK(pk_font_glyph(PK_FONT_DENSE, 0xE9)->cp == 0xE9);      /* e acute */
    CHECK(pk_font_glyph(PK_FONT_DENSE, 0x4E00)->cp == '?');     /* fallback */
    CHECK(pk_font_text_width(PK_FONT_LEGEND, quit, -1) > pk_font_text_width(PK_FONT_DENSE, quit, -1) - 4);
    CHECK(!pk_font_load_gdr_mem((const Uint8 *)"not a font store", 16));
    pk_font_quit();
}

static void test_world(void)
{
    static pk_game a, b;
    static Uint8 buf[PK_SAVE_SIZE];
    CHECK(pk_crc32((const Uint8 *)"123456789", 9) == 0xCBF43926u);
    pk_game_init(&a);
    a.fame = 0x012345;
    a.loot = 9876;
    a.progress = 3;
    a.name_index = 0x123;
    a.field_bg = 9;
    a.world.units[7][19] = 0x1a2;
    a.world.areas[5][4] = 0x2b3c;
    a.world.areas[5][33] = 17;
    a.world.formations[2][43] = 0x4d5e;
    a.world.formations[2][39 + 3] = 77;
    a.world.equip[99][12] = 4;
    a.world.help_seen[57] = 1;
    pk_world_serialize(&a, buf);
    CHECK(buf[9] == 0x01 && buf[10] == 0x23 && buf[11] == 0x45);
    CHECK(buf[0] == 0 && buf[52 + 32 * 7 + 19] == 0xa2 && buf[52 + 32 * 7 + 23] == 0x01);
    SDL_memset(&b, 0, sizeof(b));
    CHECK(pk_world_deserialize(&b, buf, sizeof(buf)));
    CHECK(b.fame == a.fame && b.loot == a.loot && b.progress == 3 && b.name_index == 0x123 && b.field_bg == 9);
    CHECK(b.world.units[7][19] == 0x1a2 && b.world.areas[5][4] == 0x2b3c && b.world.areas[5][33] == 17);
    CHECK(b.world.formations[2][43] == 0x4d5e && b.world.formations[2][42] == 77);
    CHECK(b.world.equip[99][12] == 4 && b.world.help_seen[57] == 1);
    CHECK(b.world.player_name[0] == 'd' && b.world.player_name[8] == 'y' && b.world.player_name[9] == 0);
    buf[100] ^= 1;
    CHECK(!pk_world_deserialize(&b, buf, sizeof(buf)));
    pk_game_shutdown(&a);
}

static void test_touch(void)
{
    static pk_game g;
    int x = 0, y = 0, cur = 0, top = 0;
    pk_input_init();
    /* a short touch is a tap where it began */
    pk_input_test_touch(40, 50, 41, 51, 50);
    pk_input_frame();
    CHECK(pk_input_tap(&x, &y) && x == 40 && y == 50);
    CHECK(!pk_input_tap(NULL, NULL));
    /* a drag up by 3.5 rows: three steps on, no tap */
    pk_input_test_touch(80, 120, 80, 120 - PK_TOUCH_STEP_Y * 7 / 2, 100);
    pk_input_frame();
    CHECK(!pk_input_tap(NULL, NULL));
    CHECK(pk_input_scroll_y() == 3 && pk_input_scroll_x() == 0);
    /* sideways: one step back */
    pk_input_test_touch(100, 50, 100 + PK_TOUCH_STEP_X + 2, 52, 100);
    pk_input_frame();
    CHECK(pk_input_scroll_x() == -1 && pk_input_scroll_y() == 0);
    /* a long press is the right soft key */
    pk_input_test_touch(60, 60, 60, 60, 1000);
    pk_input_frame();
    CHECK(pk_input_pressed(PK_KEY_RSK) && !pk_input_tap(NULL, NULL));
    pk_input_frame();
    /* game side: targets take the tap, the list scrolls */
    g.tap = 1;
    g.tap_x = 20;
    g.tap_y = 0x30;
    CHECK(pk_tap_rows(&g, 8, 0x1e, 0xa0, 0x14, 5, &cur) && cur == 0 && g.key_code == PK_SC_5);
    g.tap = 1;
    g.tap_x = 20;
    g.tap_y = 0x60;
    CHECK(pk_tap_rows(&g, 8, 0x1e, 0xa0, 0x14, 5, &cur) && cur == 3);
    g.tap = 1;
    g.tap_x = 0xb0;
    g.tap_y = 0x60;
    CHECK(!pk_tap_rows(&g, 8, 0x1e, 0xa0, 0x14, 5, &cur) && g.tap);
    g.swipe_y = 4;
    CHECK(pk_swipe_list(&g, &top, &cur, 12, 5) && top == 4 && cur == 0);
    g.swipe_y = 9;
    CHECK(pk_swipe_list(&g, &top, &cur, 12, 5) && top == 7);
}

static void upgrade_test_tick(pk_game *g)
{
    pk_drawq_reset(&g->drawq);
    pk_objects_update(g);
    pk_objects_reap(g);
    g->key_code = PK_SC_NONE;
}

static int upgrade_test_count(pk_game *g, int state)
{
    int i, n = 0;
    for (i = 0; i < g->objects->count; i++) {
        if (g->objects->items[i]->state == state) {
            n++;
        }
    }
    return n;
}

static void test_upgrade_confirmation(void)
{
    static pk_game g;
    pk_object *root, *row;
    int i, price_found;
    pk_game_init(&g);
    root = pk_object_spawn(&g, pk_upgrade_update, 0xc2, 0xc, 0, 0, 0, 0);
    CHECK(root != NULL);
    if (!root) {
        pk_game_shutdown(&g);
        return;
    }
    g.curtain = PK_CURTAIN_HELD;
    root->counter = 3;
    upgrade_test_tick(&g);
    g.curtain = PK_CURTAIN_NONE;
    g.loot = 10000;
    g.world.h_4e4 = 0;
    upgrade_test_tick(&g);
    g.tap = 1;
    g.tap_x = 0x20;
    g.tap_y = 0x28 + 3 * 0x14;
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    CHECK(upgrade_test_count(&g, 0x26) == 5);
    CHECK(upgrade_test_count(&g, 0x2a) == 9);

    /* The bottom of the second displayed row must still select that row. */
    g.tap = 1;
    g.tap_x = 0x20;
    g.tap_y = 0x41 + 0x10 + 0xd;
    upgrade_test_tick(&g);
    CHECK(root->update == pk_dialog_update && g.loot == 10000);
    CHECK(upgrade_test_count(&g, 0x26) == 0 && upgrade_test_count(&g, 0x2a) == 0);
    root->state = 2;
    g.dlg_count = 2;
    upgrade_test_tick(&g);
    price_found = 0;
    for (i = 0; i < g.drawq.text_count; i++) {
        const Uint16 *text = g.drawq.text[i].text;
        if (text[0] == '2' && text[1] == '0' && text[2] == '0' && text[3] == '0' && text[4] == 0) {
            price_found = 1;
        }
    }
    CHECK(price_found);
    g.cursor = 1;
    g.key_code = PK_SC_5;
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    row = pk_object_find(&g, 0, 5, 1);
    CHECK(root->update == pk_upgrade_update && g.loot == 10000 && g.world.h_4e4 == 0);
    CHECK(upgrade_test_count(&g, 0x26) == 5 && upgrade_test_count(&g, 0x2a) == 9);
    CHECK(row && row->y == 0x51 && row->frame == 0x3d);
    CHECK(g.dlg_hint == NULL);

    /* Back also restores the menu; confirming buys the selected row once. */
    for (i = 0; i < 2; i++) {
        g.tap = 1;
        g.tap_x = 0x20;
        g.tap_y = 0x5e;
        upgrade_test_tick(&g);
        CHECK(root->update == pk_dialog_update && g.loot == 10000);
        root->state = 2;
        g.dlg_count = 2;
        g.cursor = 0;
        g.key_code = i == 0 ? PK_SC_BACK : PK_SC_5;
        upgrade_test_tick(&g);
        upgrade_test_tick(&g);
        upgrade_test_tick(&g);
        upgrade_test_tick(&g);
        CHECK(upgrade_test_count(&g, 0x26) == 5 && upgrade_test_count(&g, 0x2a) == 9);
        CHECK(g.loot == (i == 0 ? 10000 : 8000));
        CHECK(g.world.h_4e4 == (i == 0 ? 0 : 4));
    }
    g.key_code = PK_SC_DOWN;
    upgrade_test_tick(&g);
    g.key_code = PK_SC_5;
    upgrade_test_tick(&g);
    CHECK(root->update == pk_upgrade_update && g.loot == 6000 && g.world.h_4e4 == 8);
    pk_game_shutdown(&g);
}

/* Puts the first material of a kind in the marked Combine slot. */
static void combine_test_pick(pk_game *g, pk_object *root, int kind)
{
    root->state = 0x10;
    g->dlg_result = 0;
    g->dlg_type = kind;
    g->list_top = g->cursor = 0;
    upgrade_test_tick(g);
    g->key_code = PK_SC_DOWN;
    upgrade_test_tick(g);
}

/* The emblem dictionary learns a recipe when Combine makes the emblem. The
 * synthetic 6rah.app has recipe 1 = ore 1, jewel 2, other 3. */
static void test_combine_dictionary(const char *dir)
{
    static const struct
    {
        int kind, rate, ore, extra_a, extra_b, known;
    } k_case[] = {
        { 4, 100, 1, 2, 3, 1 }, /* made: known */
        { 4, 100, 1, 3, 2, 1 }, /* the extras in the other order */
        { 4, 0, 1, 2, 3, 0 },   /* failed */
        { 4, 100, 2, 2, 3, 0 }, /* another ore */
        { 4, 100, 1, 2, 0, 0 }, /* only one extra */
        { 6, 100, 1, 2, 3, 0 }, /* equipment, not a material */
    };
    static pk_game g;
    Uint8 block[0x40];
    char path[PK_PATH_MAX];
    int n, i;

    SDL_snprintf(path, sizeof(path), "%s/itemdata.dat", dir);
    for (n = 0; n < (int)SDL_arraysize(k_case); n++) {
        pk_object *root;
        /* the recipe block: one entry, any extras */
        SDL_zeroa(block);
        block[0] = 1;
        block[16 + 4] = (Uint8)k_case[n].kind;
        block[16 + 6] = (Uint8)k_case[n].rate;
        CHECK(SDL_SaveFile(path, block, sizeof(block)));
        pk_game_init(&g);
        pk_world_reset(&g);
        for (i = 0; i < 4; i++) {
            g.world.items[i][0] = i;
        }
        g.world.items[0][1] = 10;
        g.world.items[1][1] = k_case[n].ore;
        g.world.items[2][1] = 2;
        g.world.items[3][1] = 3;
        g.world.item_count = 4;
        g.loot = 1000000;
        root = pk_object_spawn(&g, pk_combine_update, 0xc2, 0xc, 0, 0, 0, 0);
        CHECK(root != NULL);
        if (!root) {
            pk_game_shutdown(&g);
            continue;
        }
        g.curtain = PK_CURTAIN_HELD;
        root->counter = 3;
        upgrade_test_tick(&g);
        g.curtain = PK_CURTAIN_NONE;
        combine_test_pick(&g, root, 0);
        combine_test_pick(&g, root, 1);
        combine_test_pick(&g, root, k_case[n].extra_a);
        if (k_case[n].extra_b) {
            combine_test_pick(&g, root, k_case[n].extra_b);
        } else {
            g.key_code = PK_SC_DOWN;
            upgrade_test_tick(&g);
        }
        g.key_code = PK_SC_5;
        upgrade_test_tick(&g);
        CHECK(root->update == pk_combine_confirm_update);
        for (i = 0; i < 8; i++) {
            upgrade_test_tick(&g);
        }
        CHECK(g.world.b5bc[0] == 0);
        g.key_code = PK_SC_5;
        upgrade_test_tick(&g);
        CHECK(g.world.items[0][0] != 0); /* the mold is used up */
        CHECK(g.world.b5bc[0] == (k_case[n].known ? 2 : 0));
        for (i = 1; i < 16; i++) {
            CHECK(g.world.b5bc[i] == 0);
        }
        pk_game_shutdown(&g);
    }
}

/* The dictionary's scroll arrows: shown while there is more above or
 * below, and usable by touch without closing the screen. */
static void test_dictionary_arrows(void)
{
    static pk_game g;
    pk_object *root, *up, *down;
    int i;
    pk_game_init(&g);
    root = pk_object_spawn(&g, pk_rankup_update, 0xc2, 0xd, 0, 0, 0, 0);
    CHECK(root != NULL);
    if (!root) {
        pk_game_shutdown(&g);
        return;
    }
    g.curtain = PK_CURTAIN_NONE;
    upgrade_test_tick(&g);
    g.tap = 1; /* the Dictionary button */
    g.tap_x = 0x50;
    g.tap_y = 0x7c;
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    CHECK(root->state == 0x30);
    up = pk_object_find(&g, 0, 0x30, 0);
    down = pk_object_find(&g, 0, 0x30, 1);
    CHECK(up != NULL && down != NULL);
    if (up && down) {
        CHECK(up->x == 0x58 && up->y == 0x19 && up->frame == 0x31 && !(up->flags & PK_OBJ_SPRITE));
        CHECK(down->x == 0x58 && down->y == 0x87 && down->frame == 0x32 && (down->flags & PK_OBJ_SPRITE));
        g.tap = 1; /* down arrow */
        g.tap_x = 0x58;
        g.tap_y = 0x8a;
        upgrade_test_tick(&g);
        upgrade_test_tick(&g);
        CHECK(root->state == 0x30);
        CHECK((up->flags & PK_OBJ_SPRITE) && (down->flags & PK_OBJ_SPRITE));
        g.tap = 1; /* up arrow */
        g.tap_x = 0x58;
        g.tap_y = 0x16;
        upgrade_test_tick(&g);
        upgrade_test_tick(&g);
        CHECK(!(up->flags & PK_OBJ_SPRITE));
        for (i = 0; i < 14; i++) { /* to the last page */
            g.key_code = PK_SC_RIGHT;
            upgrade_test_tick(&g);
        }
        upgrade_test_tick(&g);
        CHECK((up->flags & PK_OBJ_SPRITE) && !(down->flags & PK_OBJ_SPRITE));
    }
    g.key_code = PK_SC_BACK;
    upgrade_test_tick(&g);
    upgrade_test_tick(&g);
    CHECK(root->state == 0xd && pk_object_find(&g, 0, 0x30, 0) == NULL);
    /* leave the list at its top for the next test */
    g.tap = 1;
    g.tap_x = 0x50;
    g.tap_y = 0x7c;
    upgrade_test_tick(&g);
    CHECK(root->state == 0x30);
    pk_game_shutdown(&g);
}

static bool rankup_test_text(const pk_game *g, const char *want)
{
    int i, k;
    for (i = 0; i < g->drawq.text_count; i++) {
        const Uint16 *t = g->drawq.text[i].text;
        for (k = 0; want[k] && t[k] == (Uint8)want[k]; k++) {
        }
        if (!want[k] && t[k] == 0) {
            return true;
        }
    }
    return false;
}

/* The Rank Up preview: the new class's values and cost, "No Data" with
 * only Back when rankup.dat has no entry, too little loot, touch, and
 * the rank up itself. rankup.dat here: type 1 + emblem 7 = type 2 from
 * level 3 on. */
static void test_rankup_preview(const char *dir)
{
    enum
    {
        RP_NO_ENTRY,
        RP_LOW_LEVEL,
        RP_POOR,
        RP_BACK,
        RP_BACK_KEY,
        RP_OK,
        RP_OK_TOUCH,
        RP_CASES
    };
    static pk_game g;
    Uint8 rank[24] = { 0 }, unit[3 * 0xa0] = { 0 }, dummy = 0;
    char path[PK_PATH_MAX];
    int n, i;

    rank[0] = 1;
    rank[16] = 2;
    rank[17] = 1;
    rank[18] = 7;
    rank[19] = 3;
    unit[2 * 0xa0] = 'K';
    unit[2 * 0xa0 + 0x30] = 'R';
    for (i = 0; i < 15; i++) {
        unit[2 * 0xa0 + 0x90 + i] = (Uint8)(100 + i);
    }
    unit[2 * 0xa0 + 0x91] = 4; /* rank */
    SDL_snprintf(path, sizeof(path), "%s/rankup.dat", dir);
    CHECK(SDL_SaveFile(path, rank, sizeof(rank)));
    SDL_snprintf(path, sizeof(path), "%s/unit.dat", dir);
    CHECK(SDL_SaveFile(path, unit, sizeof(unit)));
    for (n = 0; n < RP_CASES; n++) {
        bool valid = n != RP_NO_ENTRY && n != RP_LOW_LEVEL, done = n == RP_OK || n == RP_OK_TOUCH;
        pk_object *root;
        pk_game_init(&g);
        pk_world_reset(&g);
        g.world.units[0][0] = 1;
        g.world.units[0][1] = n == RP_LOW_LEVEL ? 2 : 3;
        g.world.unit_count = 1;
        g.world.items[0][0] = 4;
        g.world.items[0][1] = n == RP_NO_ENTRY ? 8 : 7;
        g.world.item_count = 1;
        g.loot = n == RP_POOR ? 799 : 800;
        root = pk_object_spawn(&g, pk_rankup_update, 0xc2, 0xc, 0, 0, 0, 0);
        CHECK(root != NULL);
        if (!root) {
            pk_game_shutdown(&g);
            continue;
        }
        g.curtain = PK_CURTAIN_HELD;
        root->counter = 3;
        upgrade_test_tick(&g);
        g.curtain = PK_CURTAIN_NONE;
        g.tap = 1; /* RankUp without a unit and an emblem: nothing */
        g.tap_x = 0x50;
        g.tap_y = 0x68;
        upgrade_test_tick(&g);
        CHECK(root->update == pk_rankup_update && root->state == 0xd);
        g.dlg_result = 0;
        g.list_top = g.cursor = 0;
        root->state = 0x10; /* the unit is chosen */
        upgrade_test_tick(&g);
        g.list_top = g.cursor = 0;
        root->state = 0x11; /* the emblem */
        upgrade_test_tick(&g);
        g.tap = 1;
        g.tap_x = 0x50;
        g.tap_y = 0x68;
        upgrade_test_tick(&g);
        CHECK(root->update == pk_rankup_confirm_update);
        for (i = 0; i < 16; i++) {
            upgrade_test_tick(&g);
        }
        CHECK(root->state == 2);
        CHECK(g.world.units[0][0] == 1 && g.world.item_count == 1);
        CHECK(upgrade_test_count(&g, 0x10) == 24 && upgrade_test_count(&g, 0x20) == 2);
        CHECK(upgrade_test_count(&g, 0x30) == (valid ? 11 : 0));
        CHECK(rankup_test_text(&g, "K") == valid && rankup_test_text(&g, "R") == valid);
        CHECK(rankup_test_text(&g, " 800 loot") == valid);
        for (i = 103; i <= 110; i++) { /* Slot, HP, ATK, DEF, AGI, DEX, WIS, INT */
            char num[8];
            SDL_snprintf(num, sizeof(num), "%d", i);
            CHECK(rankup_test_text(&g, num) == valid);
        }
        if (n == RP_BACK || !valid) { /* without a new class the cursor stays on Back */
            g.key_code = PK_SC_RIGHT;
            upgrade_test_tick(&g);
        }
        if (!valid) { /* and its RankUp button takes no tap */
            g.tap = 1;
            g.tap_x = 0x10;
            g.tap_y = 0x80;
            upgrade_test_tick(&g);
            g.tap = 0;
            CHECK(root->update == pk_rankup_confirm_update && root->state == 2);
        }
        if (n == RP_OK_TOUCH) {
            g.tap = 1;
            g.tap_x = 0x10;
            g.tap_y = 0x80;
        } else {
            g.key_code = n == RP_BACK_KEY ? PK_SC_BACK : PK_SC_5;
        }
        for (i = 0; i < 10; i++) {
            upgrade_test_tick(&g);
        }
        CHECK(root->update == pk_rankup_update && root->state == 0xd);
        CHECK(g.world.units[0][0] == (done ? 2 : 1));
        CHECK(g.world.units[0][1] == (done ? 0 : n == RP_LOW_LEVEL ? 2 : 3));
        CHECK(g.world.item_count == (done ? 0 : 1));
        CHECK(g.loot == (done ? 0 : n == RP_POOR ? 799 : 800));
        pk_game_shutdown(&g);
    }
    SDL_snprintf(path, sizeof(path), "%s/rankup.dat", dir);
    CHECK(SDL_RemovePath(path));
    SDL_snprintf(path, sizeof(path), "%s/unit.dat", dir);
    CHECK(SDL_SaveFile(path, &dummy, 1));
}

static void test_rank_dictionary_languages(const char *dir)
{
    static const char *const names[] = { "english", "french", "german", "italian", "spanish" };
    static pk_game g;
    pk_object root;
    Uint8 record[0x40];
    char path[PK_PATH_MAX];
    int i;
    bool ok = true;

    SDL_zeroa(record);
    record[0] = 'R';
    SDL_snprintf(path, sizeof(path), "%s/itemdata.dat", dir);
    ok = SDL_SaveFile(path, record, sizeof(record));
    for (i = 0; i < (int)SDL_arraysize(names); i++) {
        SDL_snprintf(path, sizeof(path), "%s/%s", dir, names[i]);
        if (i != 0) {
            ok = SDL_CreateDirectory(path) && ok;
        }
        SDL_snprintf(path, sizeof(path), "%s/%s/itemdata.dat", dir, names[i]);
        record[0] = (Uint8)('A' + i);
        ok = SDL_SaveFile(path, record, sizeof(record)) && ok;
    }
    CHECK(ok);
    if (ok) {
        pk_game_init(&g);
        SDL_zero(root);
        root.state = 0x30;
        g.world.b5bc[0] = 0;
        pk_drawq_reset(&g.drawq);
        pk_rankup_update(&root, &g);
        CHECK(g.drawq.text_count == 5);
        /* the marked entry also lists its recipe: four labels and names, shadowed */
        g.world.b5bc[0] = 1;
        for (i = 0; i < (int)SDL_arraysize(names); i++) {
            pk_fs_set_language((pk_language)i);
            pk_drawq_reset(&g.drawq);
            pk_rankup_update(&root, &g);
            CHECK(g.drawq.text_count == 6 + 4 * 4);
            CHECK(g.drawq.text[1].text[0] == 'A' + i && g.drawq.text[1].text[1] == 0);
        }
        SDL_snprintf(path, sizeof(path), "%s/german/itemdata.dat", dir);
        CHECK(SDL_RemovePath(path));
        pk_fs_set_language(PK_LANG_GERMAN);
        pk_drawq_reset(&g.drawq);
        pk_rankup_update(&root, &g);
        CHECK(g.drawq.text_count == 6 + 4 * 4 && g.drawq.text[1].text[0] == 'R');
        pk_game_shutdown(&g);
    }
    pk_fs_set_language(PK_LANG_ENGLISH);
    for (i = 0; i < (int)SDL_arraysize(names); i++) {
        SDL_snprintf(path, sizeof(path), "%s/%s/itemdata.dat", dir, names[i]);
        SDL_RemovePath(path);
        if (i != 0) {
            SDL_snprintf(path, sizeof(path), "%s/%s", dir, names[i]);
            SDL_RemovePath(path);
        }
    }
}

static void test_card_root_layout(const char *source)
{
    static const char *const files[] = {
        "6rah.app", "pokekin.mbm", "pokeport.mbm", "mestext.dat", "unit.dat", "itemdata.dat",
        "mapinfo.dat", "partydata.dat", "unitcol.dat", "name.dat", "bgm01.pcm", "sys01.pcm",
        "english/mestext.dat"
    };
    char pref[PK_PATH_MAX], card[PK_PATH_MAX], data[PK_PATH_MAX], path[PK_PATH_MAX], from[PK_PATH_MAX];
    size_t i, len;
    void *contents;
    bool ok;

    SDL_snprintf(pref, sizeof(pref), "%s/cardpref", source);
    SDL_snprintf(card, sizeof(card), "%s/6rah", pref);
    SDL_snprintf(data, sizeof(data), "%s/System/Apps/6RAH", card);
    SDL_snprintf(path, sizeof(path), "%s/english", data);
    ok = SDL_CreateDirectory(path);
    for (i = 0; i < SDL_arraysize(files); i++) {
        SDL_snprintf(from, sizeof(from), "%s/%s", source, files[i]);
        SDL_snprintf(path, sizeof(path), "%s/%s", data, files[i]);
        ok = SDL_CopyFile(from, path) && ok;
    }
    CHECK(ok);
    if (ok) {
        bool higher_priority = (SDL_getenv("PK_DATA") && *SDL_getenv("PK_DATA")) ||
                               (SDL_GetBasePath() && pk_fs_init(SDL_GetBasePath())) || pk_fs_init(".");
        pk_fs_set_pref_dir(pref);
        CHECK(pk_fs_init(card));
        CHECK(SDL_strcasecmp(pk_fs_data_dir(), data) == 0);
        contents = pk_fs_load("6rah.app", &len);
        CHECK(contents != NULL && len > 0);
        SDL_free(contents);
        CHECK(pk_fs_init(pref));
        CHECK(SDL_strcasecmp(pk_fs_data_dir(), data) == 0);
        if (!higher_priority) {
            CHECK(pk_fs_init(NULL));
            CHECK(SDL_strcasecmp(pk_fs_data_dir(), data) == 0);
        }
        pk_fs_quit();
        pk_fs_set_pref_dir(NULL);
    }
    for (i = 0; i < SDL_arraysize(files); i++) {
        SDL_snprintf(path, sizeof(path), "%s/%s", data, files[i]);
        SDL_RemovePath(path);
    }
    SDL_snprintf(path, sizeof(path), "%s/english", data);
    SDL_RemovePath(path);
    SDL_RemovePath(data);
    SDL_snprintf(path, sizeof(path), "%s/System/Apps", card);
    SDL_RemovePath(path);
    SDL_snprintf(path, sizeof(path), "%s/System", card);
    SDL_RemovePath(path);
    SDL_RemovePath(card);
    SDL_RemovePath(pref);
}

static void test_floor_continuation(void)
{
    static const char *const files[] = {
        "6rah.app", "pokekin.mbm", "pokeport.mbm", "mestext.dat", "unit.dat", "itemdata.dat",
        "mapinfo.dat", "partydata.dat", "unitcol.dat", "name.dat", "bgm01.pcm", "sys01.pcm",
        "english/mestext.dat", "save.dat"
    };
    static pk_game g, saved;
    Uint8 *app, dummy = 0;
    const size_t code_size = 0xb1000, header_size = 0x80;
    char *pref = SDL_GetPrefPath("ngagesdk", "PhantomKingdomTests");
    char dir[PK_PATH_MAX], path[PK_PATH_MAX];
    SDL_PathInfo info;
    int i, scenario;
    bool ok = pref != NULL;
    CHECK(ok);
    if (!ok) {
        return;
    }
    SDL_snprintf(dir, sizeof(dir), "%sfloor-%llu", pref, (unsigned long long)SDL_GetTicksNS());
    SDL_free(pref);
    if (SDL_GetPathInfo(dir, &info) || !SDL_CreateDirectory(dir)) {
        CHECK(false);
        return;
    }
    SDL_snprintf(path, sizeof(path), "%s/english", dir);
    ok = SDL_CreateDirectory(path);
    app = (Uint8 *)SDL_calloc(1, header_size + code_size);
    if (!app) {
        ok = false;
    } else {
        put32(app + 8, 0x101fd3dd);
        put32(app + 0x10, 0x434f5045);
        put32(app + 0x18, 0x19024f41);
        put32(app + 0x30, (Uint32)code_size);
        put32(app + 0x4c, PK_APP_CODE_BASE);
        put32(app + 0x64, (Uint32)header_size);
        put32(app + header_size + 0xac7dc, 3);
        put32(app + header_size + 0xabecc + 6 * 4, 1);
        put32(app + header_size + 0x9dd4c + 16, 1); /* emblem recipe 1: ore, jewel, other */
        put32(app + header_size + 0x9dd4c + 20, 2);
        put32(app + header_size + 0x9dd4c + 24, 3);
        SDL_snprintf(path, sizeof(path), "%s/6rah.app", dir);
        ok = SDL_SaveFile(path, app, header_size + code_size) && ok;
        SDL_free(app);
    }
    for (i = 1; i < (int)SDL_arraysize(files) - 1; i++) {
        SDL_snprintf(path, sizeof(path), "%s/%s", dir, files[i]);
        ok = SDL_SaveFile(path, &dummy, 1) && ok;
    }
    if (ok) {
        char list[512], log[2048] = "";
        SDL_LogOutputFunction previous;
        void *previous_userdata;
        CHECK(pk_fs_check_dir(dir, list, sizeof(list)) == 0 && list[0] == '\0');
        SDL_GetLogOutputFunction(&previous, &previous_userdata);
        SDL_SetLogOutputFunction(capture_log, log);
        pk_fs_log_dir_status(dir);
        SDL_SetLogOutputFunction(previous, previous_userdata);
        CHECK(SDL_strstr(log, ": directory\n") != NULL);
        CHECK(SDL_strstr(log, "visible entry: '6rah.app'") != NULL);
        CHECK(SDL_strstr(log, "enumeration returned 13 entries") != NULL);
        CHECK(SDL_strstr(log, "cannot stat exact path") == NULL);
        SDL_snprintf(path, sizeof(path), "%s/not-present", dir);
        log[0] = '\0';
        SDL_SetLogOutputFunction(capture_log, log);
        pk_fs_log_dir_status(path);
        SDL_SetLogOutputFunction(previous, previous_userdata);
        CHECK(SDL_strstr(log, "cannot stat directory") != NULL);
        CHECK(SDL_strstr(log, "cannot enumerate directory") != NULL);
        CHECK(SDL_strstr(log, "cannot stat exact path") != NULL);
        SDL_snprintf(path, sizeof(path), "%s/english/mestext.dat", dir);
        ok = SDL_RemovePath(path);
        CHECK(ok);
        CHECK(pk_fs_check_dir(dir, list, sizeof(list)) == 1);
        CHECK(SDL_strcmp(list, "  english/mestext.dat\n") == 0);
        ok = SDL_SaveFile(path, &dummy, 1) && ok;
    }
    if (ok) {
        test_card_root_layout(dir);
    }
    pk_fs_set_pref_dir(dir);
    ok = pk_fs_init(dir) && ok;
    if (ok) {
        size_t app_len = 0;
        SDL_snprintf(path, sizeof(path), "%s/6rah.app", dir);
        app = (Uint8 *)SDL_LoadFile(path, &app_len);
        CHECK(app != NULL && app_len == header_size + code_size);
        if (app && app_len == header_size + code_size) {
            put32(app + 0x10, 0);
            ok = SDL_SaveFile(path, app, app_len);
            CHECK(ok && !pk_app_load());
            CHECK(SDL_strstr(SDL_GetError(), "uncompressed EPOC") != NULL);
            put32(app + 0x10, 0x434f5045);
            put32(app + 0x18, 0);
            ok = SDL_SaveFile(path, app, app_len) && ok;
            CHECK(ok && !pk_app_load());
            CHECK(SDL_strstr(SDL_GetError(), "Unsupported 6RAH.APP") != NULL);
            put32(app + 0x18, 0x19024f41);
            ok = SDL_SaveFile(path, app, app_len) && ok;
        } else {
            ok = false;
        }
        SDL_free(app);
    }
    ok = pk_app_load() && ok;
    CHECK(ok);
    if (ok) {
        test_combine_dictionary(dir);
        test_dictionary_arrows();
        test_rankup_preview(dir);
        test_rank_dictionary_languages(dir);
        /* Yes, No in modes 2/3, final floor, loss, touch, full queue,
         * ordinary battle and Back on the choice. */
        for (scenario = 0; scenario < 9; scenario++) {
            pk_object *root;
            int ev, ticks;
            pk_game_init(&g);
            pk_game_set_mode(&g, PK_MODE_KINGDOM);
            g.world.teams[0][0] = 0;
            g.world.teams[0][9] = 0;
            g.world.units[0][0] = 0;
            g.world.units[0][3] = 0;
            g.world.units[0][7] = 10;
            g.world.areas[0][30] = scenario == 3 ? 2 : 1;
            SDL_zero(pk_b);
            for (i = 0; i < 6; i++) {
                pk_b.rec[0][i][0] = pk_b.rec[1][i][0] = 0xff;
            }
            pk_b.rec[0][0][0] = 0;
            pk_b.rec[0][0][7] = 7;
            pk_b.team = 0;
            pk_b.formation = 0xd;
            pk_b.area = pk_b.spot = 0;
            pk_b.mode = scenario == 2 ? 2 : scenario == 7 ? 0
                                                          : 3;
            pk_b.won = scenario != 4;
            pk_mode_result(&g);
            CHECK(g.world.areas[0][30] == (scenario == 3 ? 3 : scenario == 4 || scenario == 7 ? 1
                                                                                              : 2));
            CHECK(g.world.units[0][7] == 7);
            g.curtain = PK_CURTAIN_NONE;
            g.timer = 10;
            g.key_code = PK_SC_5;
            pk_mode_result(&g);
            if (scenario != 3 && scenario != 4 && scenario != 7) {
                CHECK(g.phase == 3);
                g.key_code = PK_SC_NONE;
                pk_objects_update(&g);
                root = pk_ui_root(&g);
                CHECK(root != NULL);
                if (root) {
                    root->state = 2;
                    if (scenario == 6) {
                        for (i = 0; i < PK_EVENTS; i++) {
                            g.world.events[i][1] = 1;
                        }
                    }
                    if (scenario == 8) {
                        g.key_code = PK_SC_BACK;
                        pk_objects_update(&g);
                        CHECK(g.phase == 3);
                    }
                    g.cursor = scenario == 1 || scenario == 2 ? 1 : 0;
                    g.key_code = scenario == 5 ? PK_SC_NONE : PK_SC_5;
                    if (scenario == 5) {
                        g.tap = 1;
                        g.tap_x = 0x20;
                        g.tap_y = 0x32;
                    }
                    pk_objects_update(&g);
                    if (scenario == 6) {
                        CHECK(g.phase == 3 && g.world.teams[0][12] == 0);
                        g.cursor = 1;
                        g.key_code = PK_SC_5;
                        pk_objects_update(&g);
                    }
                }
                CHECK(g.phase == 2);
                if (scenario == 0 || scenario == 5 || scenario == 8) {
                    g.key_code = PK_SC_5;
                    pk_objects_update(&g);
                    CHECK(g.world.events[1][1] == 0);
                }
            } else {
                CHECK(g.phase == 2);
            }
            CHECK(g.world.areas[0][30] == (scenario == 2 || scenario == 3 ? 0 : scenario == 4 || scenario == 7 ? 1
                                                                                                               : 2));
            g.curtain = PK_CURTAIN_HELD;
            pk_mode_result(&g);
            CHECK(g.mode == PK_MODE_FIELD);
            CHECK(pk_world_load(&saved) && saved.world.areas[0][30] == g.world.areas[0][30]);
            if (scenario == 0 || scenario == 5 || scenario == 8) {
                ev = 0;
                CHECK(g.world.events[ev][1] == 1 && g.world.events[ev][2] == 2);
                CHECK(g.world.events[ev][3] == 0 && g.world.events[ev][6] == 0 && g.world.teams[0][12] == 1);
                CHECK(pk_world_load(&saved) && saved.world.events[ev][1] == 1 && saved.world.teams[0][12] == 1);
                ticks = g.world.events[ev][0];
                CHECK(ticks > 0);
                for (i = 0; i < ticks; i++) {
                    pk_events_tick(&g);
                }
                CHECK(pk_event_finished(&g) == ev);
            }
            pk_game_shutdown(&g);
        }
    }
    pk_app_unload();
    pk_fs_quit();
    pk_fs_set_pref_dir(NULL);
    for (i = 0; i < (int)SDL_arraysize(files); i++) {
        SDL_snprintf(path, sizeof(path), "%s/%s", dir, files[i]);
        SDL_RemovePath(path);
    }
    SDL_snprintf(path, sizeof(path), "%s/english", dir);
    SDL_RemovePath(path);
    SDL_RemovePath(dir);
}

static void test_floor_with_game_data(void)
{
    const char *data = SDL_getenv("PK_TEST_DATA"), *pref = SDL_getenv("PK_TEST_PREF");
    static pk_game g;
    pk_object *root;
    int i, ev;
    if (!data) {
        return;
    }
    CHECK(pref && *pref);
    if (!pref || !*pref) {
        return;
    }
    pk_fs_set_pref_dir(pref);
    if (!pk_fs_init(data) || !pk_app_load() || !pk_data_load()) {
        CHECK(false);
        pk_data_unload();
        pk_app_unload();
        pk_fs_quit();
        pk_fs_set_pref_dir(NULL);
        return;
    }
    CHECK(pk_app_i32(0x100ac7dcu + 2 * 0x28) == 3);
    pk_game_init(&g);
    g.world.current_area = 2;
    g.world.areas[2][30] = 1;
    g.world.teams[0][0] = 0;
    g.world.teams[0][9] = 0;
    g.world.units[0][0] = 0;
    g.world.units[0][3] = 0;
    g.world.units[0][7] = 10;
    SDL_zero(pk_b);
    for (i = 0; i < 6; i++) {
        pk_b.rec[0][i][0] = pk_b.rec[1][i][0] = 0xff;
    }
    pk_b.rec[0][0][0] = 0;
    pk_b.rec[0][0][7] = 7;
    pk_b.team = 0;
    pk_b.formation = 0xd;
    pk_b.area = 2;
    pk_b.spot = 0;
    pk_b.mode = 3;
    pk_b.won = 1;
    pk_game_set_mode(&g, PK_MODE_KINGDOM);
    pk_mode_result(&g);
    g.curtain = PK_CURTAIN_NONE;
    g.timer = 10;
    g.key_code = PK_SC_5;
    pk_mode_result(&g);
    CHECK(g.phase == 3);
    g.key_code = PK_SC_NONE;
    pk_objects_update(&g);
    root = pk_ui_root(&g);
    CHECK(root != NULL);
    if (root) {
        root->state = 2;
        g.key_code = PK_SC_5;
        pk_objects_update(&g);
    }
    CHECK(g.phase == 2 && g.world.teams[0][12] == 1);
    g.curtain = PK_CURTAIN_HELD;
    pk_mode_result(&g);
    for (i = 0; i < 100; i++) {
        pk_events_tick(&g);
    }
    ev = pk_event_finished(&g);
    CHECK(ev != 0xff);
    if (ev != 0xff) {
        pk_event_handle(&g, ev);
        for (i = 0; i < 200 && pk_help_active(); i++) {
            g.key_code = PK_SC_5;
            pk_help_input(&g);
        }
        if (g.mode != PK_MODE_BATTLE) {
            pk_event_handle(&g, ev);
        }
        CHECK(g.mode == PK_MODE_BATTLE && g.boss_battle == 1);
        CHECK(pk_b.team == 0 && pk_b.spot == 0 && pk_b.rec[0][0][7] == 7);
    }
    pk_game_shutdown(&g);
    pk_data_unload();
    pk_app_unload();
    pk_fs_quit();
    pk_fs_set_pref_dir(NULL);
}

static void test_object_lines(void)
{
    static pk_game g;
    Uint32 *fb = pk_gfx_framebuffer();
    pk_object *o;
    int sx, sy, steep, x, y;

    pk_game_init(&g);
    pk_gfx_set_clip(NULL);
    o = pk_object_spawn(&g, NULL, 0, 0, 0, 0, 10, 10);
    CHECK(o != NULL);
    if (!o) {
        pk_game_shutdown(&g);
        return;
    }
    o->image = 0;
    o->flags = PK_OBJ_LINE | PK_OBJ_SCREEN;
    o->work[0] = 255;
    for (steep = 0; steep < 2; steep++) {
        for (sx = -1; sx <= 1; sx += 2) {
            for (sy = -1; sy <= 1; sy += 2) {
                o->x2 = 10 + sx * (steep ? 1 : 2);
                o->y2 = 10 + sy * (steep ? 2 : 1);
                pk_gfx_clear(0xFF000000u);
                pk_objects_draw(&g, 0);
                for (y = 8; y <= 12; y++) {
                    for (x = 8; x <= 12; x++) {
                        bool expected = (x == 10 && y == 10) ||
                                        (x == 10 + sx && y == 10 + sy) ||
                                        (x == o->x2 && y == o->y2);
                        CHECK(fb[y * PK_SCREEN_W + x] == (expected ? 0xFFFF0000u : 0xFF000000u));
                    }
                }
            }
        }
    }
    o->x2 = o->x;
    o->y2 = o->y;
    pk_gfx_clear(0xFF000000u);
    pk_objects_draw(&g, 0);
    CHECK(fb[10 * PK_SCREEN_W + 10] == 0xFFFF0000u);
    CHECK(fb[10 * PK_SCREEN_W + 11] == 0xFF000000u);

    o->x2 = 12;
    pk_gfx_clear(0xFF000000u);
    pk_objects_draw(&g, 0);
    CHECK(fb[10 * PK_SCREEN_W + 10] == 0xFFFF0000u);
    CHECK(fb[10 * PK_SCREEN_W + 11] == 0xFFFF0000u);
    CHECK(fb[10 * PK_SCREEN_W + 12] == 0xFFFF0000u);
    CHECK(fb[11 * PK_SCREEN_W + 11] == 0xFF000000u);

    o->x2 = 10;
    o->y2 = 12;
    pk_gfx_clear(0xFF000000u);
    pk_objects_draw(&g, 0);
    CHECK(fb[10 * PK_SCREEN_W + 10] == 0xFFFF0000u);
    CHECK(fb[11 * PK_SCREEN_W + 10] == 0xFFFF0000u);
    CHECK(fb[12 * PK_SCREEN_W + 10] == 0xFFFF0000u);
    CHECK(fb[11 * PK_SCREEN_W + 11] == 0xFF000000u);

    o->flags = PK_OBJ_LINE;
    o->x2 = 12;
    o->y2 = 11;
    g.cam_x = 11;
    g.cam_y = 10;
    pk_gfx_clear(0xFF000000u);
    pk_objects_draw(&g, 0);
    CHECK(fb[0] == 0xFF000000u);
    CHECK(fb[PK_SCREEN_W] == 0xFFFF0000u);
    CHECK(fb[PK_SCREEN_W + 1] == 0xFFFF0000u);
    CHECK(fb[PK_SCREEN_W + 2] == 0xFF000000u);
    pk_game_shutdown(&g);
}

static void test_smooth(void)
{
    static pk_game g;
    static Uint32 frame[PK_SCREEN_W * PK_SCREEN_H];
    Uint32 green = 0xFF00FF00u;
    pk_image image = { 1, 1, &green };
    pk_object *o;
    Uint32 *fb = pk_gfx_framebuffer();
    pk_game_init(&g);
    pk_gfx_set_clip(NULL);
    pk_gfx_clear(0xFF000000u);
    g.bg_visible = 1;
    g.bg_id[0] = 0;
    o = pk_object_spawn(&g, NULL, 0, 0, 0, 0, 10, 10);
    CHECK(o != NULL);
    if (!o) {
        pk_game_shutdown(&g);
        return;
    }
    o->image = 0;
    o->flags = PK_OBJ_RECT | PK_OBJ_SCREEN;
    o->w = o->h = 1;
    o->work[0] = 255;
    pk_drawq_sprite(&g.drawq, &image, NULL, 10, 20, 0, 0);
    pk_game_smooth_begin(&g);
    o->x = 22;
    CHECK(pk_game_smooth_capture(&g));
    pk_game_smooth_render(&g, frame, 45000000ull);
    CHECK(frame[10 * PK_SCREEN_W + 16] == 0xFFFF0000u);
    CHECK(o->x == 22 && fb[10 * PK_SCREEN_W + 16] == 0xFF000000u);
    pk_game_smooth_render(&g, frame, 22500000ull);
    CHECK(frame[10 * PK_SCREEN_W + 13] == 0xFFFF0000u);
    pk_game_smooth_render(&g, frame, 90000000ull);
    CHECK(frame[10 * PK_SCREEN_W + 22] == 0xFFFF0000u && o->x == 22);

    pk_drawq_reset(&g.drawq);
    pk_game_smooth_begin(&g);
    o->x = 34;
    pk_drawq_sprite(&g.drawq, &image, NULL, 22, 20, 0, 0);
    g.curtain = PK_CURTAIN_CLOSE;
    g.curtain_w = 32;
    pk_gfx_clear(0xFFFFFFFFu);
    CHECK(pk_game_smooth_capture(&g));
    pk_game_smooth_render(&g, frame, 45000000ull);
    CHECK(frame[10 * PK_SCREEN_W + 28] == 0xFFFF0000u);
    CHECK(frame[20 * PK_SCREEN_W + 16] == 0xFF00FF00u);
    CHECK(frame[0 * PK_SCREEN_W + 15] == 0xFF000000u);
    CHECK(frame[0 * PK_SCREEN_W + 16] == 0xFFFFFFFFu);
    CHECK(o->x == 34 && g.drawq.sprite[0].x == 22 && fb[0] == 0xFFFFFFFFu);
    pk_drawq_reset(&g.drawq);
    pk_game_smooth_render(&g, frame, 45000000ull);
    CHECK(frame[20 * PK_SCREEN_W + 16] == 0xFF00FF00u && g.drawq.sprite_count == 0);

    pk_game_smooth_begin(&g);
    g.phase++;
    CHECK(!pk_game_smooth_capture(&g));
    pk_game_smooth_begin(&g);
    g.bg_visible = 0;
    CHECK(!pk_game_smooth_capture(&g));
    pk_game_shutdown(&g);
}

static void test_gamepad_buttons(void)
{
    SDL_Event event;
    pk_input_init();
    SDL_zero(event);
    event.type = SDL_EVENT_GAMEPAD_BUTTON_DOWN;
    event.gbutton.button = SDL_GAMEPAD_BUTTON_SOUTH;
    pk_input_event(&event);
    pk_input_frame();
#ifdef SDL_PLATFORM_3DS
    CHECK(pk_input_pressed(PK_KEY_RSK) && !pk_input_pressed(PK_KEY_SELECT));
#else
    CHECK(pk_input_pressed(PK_KEY_SELECT) && !pk_input_pressed(PK_KEY_RSK));
#endif
    event.type = SDL_EVENT_GAMEPAD_BUTTON_UP;
    pk_input_event(&event);
    pk_input_frame();
    event.type = SDL_EVENT_GAMEPAD_BUTTON_DOWN;
    event.gbutton.button = SDL_GAMEPAD_BUTTON_EAST;
    pk_input_event(&event);
    pk_input_frame();
#ifdef SDL_PLATFORM_3DS
    CHECK(pk_input_pressed(PK_KEY_SELECT) && !pk_input_pressed(PK_KEY_RSK));
#else
    CHECK(pk_input_pressed(PK_KEY_RSK) && !pk_input_pressed(PK_KEY_SELECT));
#endif
    event.type = SDL_EVENT_GAMEPAD_BUTTON_UP;
    pk_input_event(&event);
    pk_input_quit();
}

static bool parse_json(const char *s) { return pk_presence_parse_json(s, (int)SDL_strlen(s)); }

/* the player counts from PhantomLink's /pk/data.json (net/pk_presence.c) */
static void test_presence(void)
{
    static const char json[] =
        "{\"version\":1,\"description\":\"x \\\"onlineUsers\\\" y\",\"onlineUsers\":["
        "{\"name\":\"Captain\",\"location\":\"Area 17\",\"areaId\":17,\"mode\":\"Ranked\"},"
        "{\"name\":\"Me\",\"location\":null,\"areaId\":17,\"mode\":\"Scrimmage\"},"
        "{\"name\":\"Navigator\",\"location\":\"Area 17\",\"areaId\":17,\"mode\":\"Scrimmage\",\"extra\":[1,{\"a\":2.5}]},"
        "{\"name\":\"B\\u00e4r\",\"areaId\":3,\"mode\":\"Scrimmage\"},"
        "{\"name\":\"Lobby\",\"areaId\":5,\"mode\":null},"
        "{\"name\":\"Old\",\"location\":\"Area 0\"}"
        "],\"players\":[]}";
    char resp[2048];
    int n;
    pk_presence_reset();
    pk_presence_set_enabled(false);
    CHECK(pk_presence_parse_json(json, (int)SDL_strlen(json)));
    CHECK(pk_presence_room("Scrimmage", NULL) == PK_PRESENCE_UNKNOWN); /* off: nothing */
    pk_presence_set_enabled(true);
    CHECK(pk_presence_room("Scrimmage", NULL) == 3);
    CHECK(pk_presence_room("Scrimmage", "me") == 2); /* yourself left out, any case */
    CHECK(pk_presence_room("Ranked", "me") == 1);
    CHECK(pk_presence_room("Auction", NULL) == PK_PRESENCE_UNKNOWN);
    CHECK(pk_presence_area("Scrimmage", 17, "Me") == 1);
    CHECK(pk_presence_area("Ranked", 17, NULL) == 1);
    CHECK(pk_presence_area("Scrimmage", 3, "B\xe4r") == 0); /* \u00XX names */
    CHECK(pk_presence_area("Scrimmage", 5, NULL) == 0);
    CHECK(pk_presence_area("Scrimmage", -1, NULL) == PK_PRESENCE_UNKNOWN);
    /* an empty list is known; a snapshot without onlineUsers or broken
     * JSON keeps the last one */
    CHECK(parse_json("{\"onlineUsers\": [ ]}"));
    CHECK(pk_presence_room("Ranked", NULL) == 0);
    CHECK(!parse_json("{\"version\":1,\"players\":[]}"));
    CHECK(!parse_json("{\"onlineUsers\":[{\"name\":\"A\",}]}"));
    CHECK(pk_presence_room("Ranked", NULL) == 0);
    /* HTTP: status, plain and chunked bodies */
    n = SDL_snprintf(resp, sizeof(resp), "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n%s", json);
    CHECK(pk_presence_parse_response(resp, n));
    CHECK(pk_presence_room("Scrimmage", NULL) == 3);
    n = SDL_snprintf(resp, sizeof(resp), "HTTP/1.0 404 Not Found\r\n\r\n%s", json);
    CHECK(!pk_presence_parse_response(resp, n));
    n = SDL_snprintf(resp, sizeof(resp),
                     "HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n"
                     "5\r\n{\"onl\r\n1a;x=y\r\ninerUsers\":[{\"name\":\"A\",\"m\r\n"
                     "12\r\node\":\"Ranked\"}]}  \r\n0\r\n\r\n");
    CHECK(!pk_presence_parse_response(resp, n)); /* "onlinerUsers": not the key */
    n = SDL_snprintf(resp, sizeof(resp),
                     "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
                     "5\r\n{\"onl\r\n19;x=y\r\nineUsers\":[{\"name\":\"A\",\"m\r\n"
                     "14\r\node\":\"Ranked\"}]}    \r\n0\r\n\r\n");
    CHECK(pk_presence_parse_response(resp, n));
    CHECK(pk_presence_room("Ranked", NULL) == 1);
    /* --online-preview: built-in players, no server */
    pk_presence_reset();
    pk_presence_set_preview(true, NULL);
    CHECK(pk_presence_enabled() && pk_presence_preview());
    pk_presence_want(NULL);
    CHECK(pk_presence_area("Scrimmage", 0, NULL) == 3);
    CHECK(pk_presence_area("Scrimmage", 1, NULL) == 0);
    CHECK(pk_presence_area("Ranked", 0, NULL) == 1);
    CHECK(pk_presence_room("Scrimmage", NULL) > 0 && pk_presence_room("Ranked", NULL) > 0);
    pk_presence_set_preview(false, NULL);
    pk_presence_reset();
    pk_presence_set_enabled(false);
}

int main(int argc, char **argv)
{
    (void)argc;
    (void)argv;
    test_gamepad_buttons();
    test_ranked_server();
    test_network_unavailable();
    test_luhn();
    test_mbm();
    test_text();
    test_snap();
    test_arena();
    test_font();
    test_world();
    test_touch();
    test_upgrade_confirmation();
    test_floor_continuation();
    test_floor_with_game_data();
    test_object_lines();
    test_smooth();
    test_presence();
    SDL_Log("%d checks, %d failed", g_run, g_fail);
    return g_fail ? 1 : 0;
}
