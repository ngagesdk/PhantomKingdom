#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Renders the App Store screenshots: HTML copies of the SwiftUI screens
(same texts, colours and layout as ios/PhantomKingdom/UI), in the sizes App
Store Connect asks for. Like the Android store screenshots, they show the
start screen; replace or add real captures (including the game itself)
before publishing: in the simulator, File > Save Screen.

    pip install playwright && playwright install chromium
    python3 ios/scripts/make-screens.py [--no-game-center] [output folder]

--no-game-center leaves out the Game Center buttons, for builds with
PK_GAME_CENTER = NO (the buttons are only shown when Game Center is on).

Output: ios/fastlane/screenshots/en-US/ (fastlane deliver picks the device
from the image size):
    iPhone with Dynamic Island, large display    1320 x 2868
    iPhone with Dynamic Island, medium display   1206 x 2622 (required)
    iPad 13-inch                                 2064 x 2752 (required, the app runs on iPad)
"""
import pathlib
import shutil
import sys
import tempfile

from playwright.sync_api import sync_playwright

IOS = pathlib.Path(__file__).resolve().parent.parent
ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
GAME_CENTER = "--no-game-center" not in sys.argv[1:]
OUT = pathlib.Path(ARGS[0]) if ARGS else IOS / "fastlane" / "screenshots" / "en-US"
OUT.mkdir(parents=True, exist_ok=True)
HERE = pathlib.Path(tempfile.mkdtemp())
shutil.copy(IOS / "PhantomKingdom" / "Assets.xcassets" / "Logo.imageset" / "logo.png", HERE / "logo.png")

# ios/PhantomKingdom/UI/Theme.swift
LIGHT = dict(bg="#FAF8FD", on="#1C1A1F", onv="#5D5866", card="#FFFFFF", outv="#E2DCE8", prim="#8A12D6", onprim="#FFFFFF",
             pc="#F1E3FF", onpc="#2E0050", outline="#8E8796", ok="#5E9900", busy="#E09A00", off="#B9B2C1", bad="#D32F2F",
             form="#F2F1F6", tab="rgba(249,249,251,0.94)", sep="#C6C6C8", dis="rgba(28,26,31,0.38)", disbg="rgba(28,26,31,0.12)")
DARK = dict(bg="#131016", on="#ECE6F0", onv="#CBC3D3", card="#1C1820", outv="#3A3540", prim="#D7A6FF", onprim="#3D0068",
            pc="#5A1194", onpc="#F1E3FF", outline="#958E9D", ok="#B9EE3A", busy="#FFC94A", off="#5D5866", bad="#FF8A80",
            form="#131016", tab="rgba(22,20,25,0.94)", sep="#38383A", dis="rgba(236,230,240,0.38)", disbg="rgba(236,230,240,0.12)")

ICON = {
    "house": "M12 3.2 2.6 11.3c-.4.4-.1 1 .4 1H5v7.4c0 .6.4 1 1 1h4.2v-5.6h3.6v5.6H18c.6 0 1-.4 1-1v-7.4h2c.5 0 .8-.6.4-1z",
    "list": "M4.5 5.5a1.3 1.3 0 1 1 0 2.6 1.3 1.3 0 0 1 0-2.6zm0 5.2a1.3 1.3 0 1 1 0 2.6 1.3 1.3 0 0 1 0-2.6zm0 5.2a1.3 1.3 0 1 1 0 2.6 1.3 1.3 0 0 1 0-2.6zM8 6h12.5v1.6H8zm0 5.2h12.5v1.6H8zm0 5.2h12.5V18H8z",
    "gear": "M19.14 12.94c.04-.3.06-.61.06-.94 0-.32-.02-.64-.07-.94l2.03-1.58a.49.49 0 0 0 .12-.61l-1.92-3.32a.488.488 0 0 0-.59-.22l-2.39.96c-.5-.38-1.03-.7-1.62-.94l-.36-2.54a.484.484 0 0 0-.48-.41h-3.84c-.24 0-.43.17-.47.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96c-.22-.08-.47 0-.59.22L2.74 8.87c-.12.21-.08.47.12.61l2.03 1.58c-.05.3-.09.63-.09.94s.02.64.07.94l-2.03 1.58a.49.49 0 0 0-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.47-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32c.12-.22.07-.47-.12-.61l-2.01-1.58zM12 15.6c-1.98 0-3.6-1.62-3.6-3.6s1.62-3.6 3.6-3.6 3.6 1.62 3.6 3.6-1.62 3.6-3.6 3.6z",
    "play": "M7 4.6v14.8c0 .8.9 1.3 1.6.9l11.6-7.4c.6-.4.6-1.3 0-1.7L8.6 3.7C7.9 3.3 7 3.8 7 4.6z",
    "share": "M12 2.5 7.8 6.7l1.1 1.1 2.3-2.3V15h1.6V5.5l2.3 2.3 1.1-1.1zM5 10v10.5c0 .8.7 1.5 1.5 1.5h11c.8 0 1.5-.7 1.5-1.5V10h-3.5v1.6h1.9v8.8H6.6v-8.8h1.9V10z",
    "trash": "M9 3h6l1 1.5h4V6H4V4.5h4zM5.5 7.5h13l-1 12.6c-.1.8-.7 1.4-1.5 1.4H8c-.8 0-1.4-.6-1.5-1.4zm3.7 2v9.5h1.5V9.5zm4.1 0v9.5h1.5V9.5z",
}


def svg(name, size=24, color="currentColor"):
    return f'<svg width="{size}" height="{size}" viewBox="0 0 24 24"><path fill="{color}" d="{ICON[name]}"/></svg>'


CSS = """
*{box-sizing:border-box;margin:0;padding:0}
body{width:var(--w);height:var(--h);background:var(--bg);color:var(--on);font-family:Inter,sans-serif;overflow:hidden;position:relative;-webkit-font-smoothing:antialiased}
.status{height:var(--sb);display:flex;align-items:center;justify-content:space-between;padding:0 34px 0 40px;font-size:17px;font-weight:600;position:relative}
.island{position:absolute;left:50%;top:11px;width:125px;height:37px;margin-left:-62px;border-radius:20px;background:#000}
.ipad .island{display:none}
.bars{display:flex;gap:6px;align-items:center}
.wrap{max-width:640px;margin:0 auto;padding:0 20px}
.logo{display:flex;justify-content:center;padding:12px 0 4px}.logo img{height:60px}
.card{border-radius:24px;background:var(--card);border:1px solid var(--outv);padding:6px 0}
.play{border-radius:24px;padding:20px;display:flex;align-items:center;gap:16px;margin-top:12px}
.play h2{font-size:22px;font-weight:600;line-height:28px}.play p{font-size:15px;color:var(--onv);line-height:20px;margin-top:4px}
.fab{width:68px;height:68px;border-radius:50%;display:flex;align-items:center;justify-content:center;flex:none}
.title{font-size:15px;font-weight:600;color:var(--onv);padding:20px 4px 8px}
.row{display:flex;align-items:center;padding:12px 18px}
.dot{width:10px;height:10px;border-radius:50%;flex:none;margin-right:14px}
.lbl{font-size:12px;color:var(--onv)}.val{font-size:17px;line-height:22px}
.div{height:1px;background:var(--outv);margin:0 18px}
.link{color:var(--prim);font-size:17px;white-space:nowrap}
.btns{display:flex;gap:10px}
.tonal{flex:1;background:var(--pc);color:var(--onpc);border-radius:22px;height:44px;display:flex;align-items:center;justify-content:center;font-size:17px;font-weight:500}
.outl{border:1px solid var(--outline);color:var(--prim);border-radius:22px;height:44px;display:flex;align-items:center;justify-content:center;font-size:17px;font-weight:500;margin-top:8px}
.small{font-size:13px;color:var(--onv);line-height:18px}
.step{display:flex;font-size:15px;line-height:20px;margin-bottom:10px}.step b{color:var(--prim);width:22px;flex:none}
.tabbar{position:absolute;bottom:0;left:0;right:0;height:var(--tb);background:var(--tab);border-top:0.5px solid var(--sep);display:flex;justify-content:center;gap:var(--tg);padding-top:7px}
.ti{display:flex;flex-direction:column;align-items:center;gap:2px;font-size:10px;font-weight:500;color:#8E8E93;width:80px}
.ti.sel{color:var(--prim)}
.home{position:absolute;bottom:8px;left:50%;width:140px;margin-left:-70px;height:5px;border-radius:3px;background:var(--on)}
.spinner{width:22px;height:22px;margin:4px auto 12px;border-radius:50%;border:3px solid var(--outv);border-top-color:var(--onv)}
.form{background:var(--form);position:absolute;top:0;left:0;right:0;bottom:0}
.sec{margin:0 auto;max-width:680px;padding:0 20px}
.sh{font-size:13px;color:#8E8E93;text-transform:uppercase;padding:22px 16px 7px}
.sf{font-size:13px;color:#8E8E93;padding:7px 16px 0;line-height:18px}
.group{background:var(--card);border-radius:10px;overflow:hidden}
.cell{min-height:44px;display:flex;align-items:center;padding:11px 16px;font-size:17px;position:relative}
.cell+.cell:before{content:"";position:absolute;top:0;left:16px;right:0;height:0.5px;background:var(--sep)}
.toggle{margin-left:auto;width:51px;height:31px;border-radius:16px;background:#34C759;position:relative}
.toggle:after{content:"";position:absolute;right:2px;top:2px;width:27px;height:27px;border-radius:50%;background:#fff;box-shadow:0 2px 4px rgba(0,0,0,.2)}
.seg{display:flex;background:rgba(118,118,128,.12);border-radius:9px;padding:2px;width:100%}
.seg div{flex:1;text-align:center;font-size:13px;font-weight:500;padding:6px 0;border-radius:7px}
.seg .on{background:var(--card);box-shadow:0 3px 8px rgba(0,0,0,.12)}
.log{font-family:'DejaVu Sans Mono',monospace;font-size:12px;line-height:16px;display:flex;gap:10px;margin-bottom:6px}
.log span:last-child{word-break:break-all;min-width:0}
.ib{width:44px;height:44px;display:flex;align-items:center;justify-content:center;color:var(--prim)}
"""


def page(theme, device, body, tab, form=False):
    w, h, sb, tb, tg, ipad = device
    vars_ = ";".join(f"--{k}:{v}" for k, v in theme.items()) + f";--w:{w}px;--h:{h}px;--sb:{sb}px;--tb:{tb}px;--tg:{tg}px"
    tabs = "".join(f'<div class="ti{" sel" if i == tab else ""}">{svg(ic, 28)}{lbl}</div>'
                   for i, (lbl, ic) in enumerate([("Game", "house"), ("Log", "list"), ("Settings", "gear")]))
    status = (f'<div class="status"><span>9:41</span><div class="island"></div>'
              f'<span class="bars"><svg width="18" height="12" viewBox="0 0 18 12"><path fill="currentColor" d="M1 8h3v4H1zm4.5-2h3v6h-3zM10 3.5h3V12h-3zM14.5 1h3v11h-3z"/></svg>'
              f'<svg width="26" height="13" viewBox="0 0 26 13"><rect x=".5" y=".5" width="22" height="12" rx="3.5" fill="none" stroke="currentColor" opacity=".4"/>'
              f'<rect x="2" y="2" width="19" height="9" rx="2" fill="currentColor"/><path d="M24 4.5v4c.8-.3 1.3-1.1 1.3-2s-.5-1.7-1.3-2z" fill="currentColor" opacity=".5"/></svg></span></div>')
    back = '<div class="form"></div>' if form else ""
    content = body if form else f'<div class="wrap"><div class="logo"><img src="logo.png"></div>{body}</div>'
    cls = "ipad" if ipad else ""
    return (f'<html><head><style>:root{{{vars_}}}{CSS}</style></head><body class="{cls}">{back}'
            f'<div style="position:relative">{status}{content}</div>'
            f'<div class="tabbar">{tabs}</div><div class="home"></div></body></html>')


def row(lbl, val, color, action=""):
    a = f'<div class="link">{action}</div>' if action else ""
    return (f'<div class="row"><div class="dot" style="background:var(--{color})"></div>'
            f'<div style="flex:1"><div class="lbl">{lbl}</div><div class="val">{val}</div></div>{a}</div>')


def play(ready):
    if ready:
        return (f'<div class="play" style="background:var(--pc)"><div style="flex:1"><h2 style="color:var(--onpc)">Ready to play</h2>'
                f'<p>Your kingdom is waiting online.</p></div><div class="fab" style="background:var(--prim)">{svg("play", 30, "var(--onprim)")}</div></div>')
    return (f'<div class="play card" style="padding:20px"><div style="flex:1"><h2>Game data needed</h2>'
            f'<p>Import the game files below to start.</p></div><div class="fab" style="background:var(--disbg)">{svg("play", 30, "var(--dis)")}</div></div>')


NOTE = ('<div class="small" style="margin-top:10px">Use the original game files from your own Pocket Kingdom game card. '
        'The app does not include or download any game data.</div>')
GC = ('<div class="title">Game Center</div><div class="btns"><div class="outl" style="flex:1;margin:0">Achievements</div>'
      '<div class="outl" style="flex:1;margin:0">Leaderboards</div></div>') if GAME_CENTER else ""


def home_ready(model):
    return (play(True) + GC + '<div class="title">Status</div><div class="card">' +
            row("Game data", "1,248 files, 40.3 MB", "ok") + '<div class="div"></div>' +
            row("Server", "phantom-kingdom.de:80 reachable (42 ms)", "ok", "Test") + '<div class="div"></div>' +
            row("N-Gage Arena account", "kingdomfan", "ok") + '</div>' +
            '<div class="link" style="padding:10px 4px">Server and account</div>' +
            '<div class="title">Game data</div><div class="card"><div style="padding:10px 18px">' +
            '<div style="font-size:17px;font-weight:600">PocketKingdom.zip</div><div class="small" style="margin-top:2px">Imported 2 minutes ago</div>' +
            '<div class="btns" style="margin-top:12px"><div class="tonal">ZIP archive</div><div class="tonal">Folder</div></div>' +
            '<div class="outl">Remove game data</div>' + NOTE + '</div></div>')


def home_start(model):
    return (play(False) + GC + '<div class="title">Status</div><div class="card">' +
            row("Game data", "Not imported", "off") + '<div class="div"></div>' +
            row("Server", "phantom-kingdom.de", "off", "Test") + '<div class="div"></div>' +
            row("N-Gage Arena account", "Not set, needed for online play", "off") + '</div>' +
            '<div class="link" style="padding:10px 4px">Server and account</div>' +
            '<div class="title">Game data</div><div class="card"><div style="padding:10px 18px">' +
            f'<div class="step"><b>1</b>Copy the original game files from your Pocket Kingdom game card to this {model}, as a folder or a ZIP archive, for example with the Files app.</div>' +
            '<div class="step"><b>2</b>Tap ZIP archive or Folder and select them.</div><div class="step"><b>3</b>Tap the play button above.</div>' +
            '<div class="btns" style="margin-top:4px"><div class="tonal">ZIP archive</div><div class="tonal">Folder</div></div>' + NOTE + '</div></div>')


def home_importing(model):
    return (play(False) + GC + '<div class="title">Status</div><div class="card">' +
            row("Game data", "Importing… 612 files, 17.9 MB", "busy", "Cancel") + '<div class="spinner"></div><div class="div"></div>' +
            row("Server", "phantom-kingdom.de:80 reachable (38 ms)", "ok", "Test") + '<div class="div"></div>' +
            row("N-Gage Arena account", "kingdomfan", "ok") + '</div>' +
            '<div class="link" style="padding:10px 4px">Server and account</div>')


def settings(model):
    def sec(head, cells, foot=""):
        f = f'<div class="sf">{foot}</div>' if foot else ""
        return f'<div class="sh">{head}</div><div class="group">{"".join(cells)}</div>{f}'
    cell = lambda inner, style="": f'<div class="cell" style="{style}">{inner}</div>'
    return ('<div class="sec"><div class="logo"><img src="logo.png"></div>' +
            sec("Server", [cell("phantom-kingdom.de"), cell('<span style="color:var(--dis)">Use the default server</span>')],
                "PhantomLink server; empty uses phantom-kingdom.de") +
            sec("N-Gage Arena account", [cell("kingdomfan"), cell("••••••••")],
                "Your account on the PhantomLink server, for N-Gage Arena in the game's title menu. Passed to the game on startup; "
                "an account is automatically created on first login.") +
            sec("Player", [cell('<div><div class="lbl">N-Gage ID (IMEI)</div><div style="font-family:\'DejaVu Sans Mono\',monospace;font-size:16px">'
                                '356938035643809</div></div>')],
                "PhantomLink binds your Arena account to this number, like to an N-Gage's IMEI. It is randomly generated and can be "
                "replaced by restoring a save backup.") +
            sec("Save backup", [cell('<span class="link">Export save</span>'), cell('<span class="link">Restore save</span>'),
                                cell('<span class="link">Export for N-Gage</span>')]) +
            sec("Game", [cell('Smooth rendering<div class="toggle"></div>')]) +
            sec("Touch", [cell('Vibrate on touch<div class="toggle"></div>')]) +
            '</div>')


def log(model):
    lines = [("10:02:11", 3, "PhantomKingdom 1.5.0 started")] + \
        ([("10:02:11", 2, "Game Center: signed in")] if GAME_CENTER else []) + [
             ("10:02:12", 2, "Server phantom-kingdom.de:80 reachable (42 ms)"),
             ("10:03:40", 2, "Importing game data from PocketKingdom.zip"),
             ("10:03:52", 2, "Imported 1248 files (40265318 bytes) from PocketKingdom.zip"),
             ("10:04:05", 2, "Game started: --data /var/mobile/Containers/Data/Application/PhantomKingdom/game/System/Apps/6RAH "
                             "--arena-host phantom-kingdom.de --arena-user kingdomfan --arena-pass *** --smooth --fullscreen"),
             ("10:41:37", 2, "Game closed (exit code 0)")]
    col = {3: "var(--onv)", 2: "var(--on)", 1: "var(--busy)", 0: "var(--bad)"}
    body = (f'<div style="display:flex;align-items:center;padding:8px 0 4px 4px"><div style="flex:1;font-size:22px">Log</div>'
            f'<div class="ib">{svg("share")}</div><div class="ib">{svg("trash")}</div></div>')
    body += "".join(f'<div class="log"><span style="color:var(--outline)">{t}</span><span style="color:{col[lv]}">{x}</span></div>'
                    for t, lv, x in lines)
    return body


# logical size, status bar, tab bar height, tab spacing, iPad; scale
DEVICES = {
    "iphone69": ((440, 956, 54, 83, 40, False), 3, "iPhone"),
    "iphone63": ((402, 874, 54, 83, 34, False), 3, "iPhone"),
    "ipad13": ((1032, 1376, 32, 65, 90, True), 2, "iPad"),
}
SHOTS = [("1_ready_to_play", LIGHT, home_ready, 0, False), ("2_getting_started", LIGHT, home_start, 0, False),
         ("3_importing", LIGHT, home_importing, 0, False), ("4_settings", LIGHT, settings, 2, True),
         ("5_log", LIGHT, log, 1, False), ("6_dark_mode", DARK, home_ready, 0, False)]

with sync_playwright() as p:
    browser = p.chromium.launch()
    for dev, (geom, scale, model) in DEVICES.items():
        pg = browser.new_page(viewport={"width": geom[0], "height": geom[1]}, device_scale_factor=scale)
        for name, theme, fn, tab, form in SHOTS:
            f = HERE / f"{dev}_{name}.html"
            f.write_text(page(theme, geom, fn(model), tab, form), encoding="utf-8")
            pg.goto(f.as_uri())
            pg.wait_for_timeout(150)
            png = OUT / f"{dev}_{name}.png"
            pg.screenshot(path=str(png))
        pg.close()
    browser.close()

# App Store Connect refuses images with an alpha channel
try:
    from PIL import Image
    for png in OUT.glob("*.png"):
        im = Image.open(png)
        if im.mode != "RGB":
            im.convert("RGB").save(png, optimize=True)
except ImportError:
    print("Pillow not installed: check that the PNGs have no alpha channel")
print("screens written to", OUT)
