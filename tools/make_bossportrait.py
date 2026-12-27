"""Build an Encounter Journal boss portrait from a picture of the model.

The journal draws a boss as a 128x64 cut-out standing on the bottom edge. Making
one means removing the background, cropping to the model, scaling it to the right
height and placing it -- four mechanical steps that are slow by hand and identical
every time, which is the whole of this script.

    python tools/make_bossportrait.py build shot.png LynTheIgnored
    python tools/make_bossportrait.py build shot.png LynTheIgnored --tolerance 40
    python tools/make_bossportrait.py build "<retail UI-EJ-BOSS art>.blp" TheButcher
    python tools/make_bossportrait.py build shot.png Boss --crop 1596,813,648,309

`--crop` is the rectangle the portrait studio prints beside each shot, and it is
the guide box the studio drew on screen. Pass it. Everything below crops to the
outline of whatever is not backdrop, so without it a shot framed perfectly inside
the box is still cut to the whole creature: measured on one plate, 18% of the
result was solid pixels cropped to the creature and 36% cropped to the box, and
the shipped and retail portraits sit at 34-55%. The difference is entirely legs
and the lit ground under them.

It writes `images/UIEJBoss<Name>.png` and prints the line to paste into the
encounter. What it cannot do is produce the model: that still comes from the game,
through the addon's own model viewer (`/run AGC_NpcPreview(id)`), or from retail
art for a boss that already has some.

Shoot the model against a flat background of a colour the model does not contain --
the removal floods in from the edges, so it will not punch holes in the middle of a
creature that happens to share the backdrop's colour.

Needs Pillow; shares the BLP decoder with blp2png.py.

The format, measured from the 59 portraits already shipped and confirmed against
retail's own (also 128x64):

- the canvas is 128x64 and the model stands on the bottom edge
- it fills most of the height -- 60 of 64 on average -- and about 96 of 128 across
- it sits a little left of centre, at x 59 rather than 64
"""
import argparse
import glob
import hashlib
import json
import os
import re
import shutil
import sys
from collections import deque
from datetime import datetime

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageMath, ImageStat

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from blp2png import read_blp  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
AG_ROOT = os.path.dirname(HERE)

WIDTH, HEIGHT = 128, 64
# What the shipped portraits average, so a new one sits among them rather than
# looming over them or floating small.
TARGET_HEIGHT = 61
CENTRE_X = 59

# The drop shadow, recovered from the 64 portraits that already ship rather than
# guessed. Modelling each as opacity * blur(shift(silhouette)) and fitting the
# four numbers gives the same answer on every one of them: four pixels to the
# right, no vertical offset, a Gaussian of three, at full strength, in black.
#
# It is what lifts a cut-out off the panel behind it, and the reason the art made
# in Photoshop reads as placed rather than pasted. Retail's own portraits have no
# shadow at all, so art taken from there needs one adding to sit with ours --
# which is why this is on by default rather than a flag to remember.
SHADOW_OFFSET = (4, 0)
SHADOW_RADIUS = 3.0
SHADOW_OPACITY = 1.0
SHADOW_COLOUR = (0, 0, 0)


def open_any(path):
    if path.lower().endswith(".blp"):
        im, description = read_blp(path)
        if im is None:
            sys.exit("cannot read %s: %s" % (path, description))
        return im.convert("RGBA")
    return Image.open(path).convert("RGBA")


def pixels(im):
    """Every pixel, flat, on any Pillow we might be run against.

    `getdata` is deprecated and goes away in Pillow 14; `get_flattened_data` is
    its replacement and does not exist before Pillow 11.3. Asking for whichever
    is there keeps the tool working either side of that.
    """
    reader = getattr(im, "get_flattened_data", None) or im.getdata
    return reader()


def has_alpha(im):
    low, _ = im.split()[3].getextrema()
    return low < 250


def chroma_signature(key):
    """How strongly coloured the backdrop is: its highest channel minus its lowest.

    Magenta and green score around 255; any grey scores 0. It is what tells a
    backdrop chosen to be unmistakable from one that merely happens to be there.
    """
    high = [c for c in range(3) if key[c] >= 128]
    low = [c for c in range(3) if key[c] < 128]
    return (min(key[c] for c in high) - max(key[c] for c in low)
            if high and low else 0)


def drop_enclosed(im, key, tolerance):
    """Clear backdrop the flood cannot reach, where the backdrop is a chroma key.

    The flood only clears what joins the edge, so backdrop seen *through* a model
    survives: Marrowgar is a cage of bone and the gaps between his ribs came out
    filled with magenta, which no tolerance fixes because the pixels are correct
    and merely unreachable.

    Clearing them everywhere is safe only because of how the backdrop is chosen.
    The studio offers magenta and green precisely as colours the creature cannot
    contain -- that is the whole premise of the keyer -- so a pixel that still
    matches one is backdrop wherever it sits. A grey backdrop carries no such
    promise, which is why the flood alone handles those.
    """
    px = im.load()
    w, h = im.size
    cleared = 0
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if abs(r - key[0]) + abs(g - key[1]) + abs(b - key[2]) <= tolerance * 3:
                px[x, y] = (0, 0, 0, 0)
                cleared += 1
    return cleared


def drop_background(im, tolerance, key=None):
    """Clear the backdrop by flooding in from the edges.

    A flood rather than a colour match everywhere: a grey backdrop and a grey
    creature are common, and only the part connected to the edge is background.
    Where the backdrop is a chroma key, drop_enclosed then takes the parts the
    flood could not reach.

    `key` is the backdrop's colour. It defaults to the top-left pixel, which is
    backdrop in any shot framed with room around the creature -- but a --crop
    deliberately has none, and a creature covering that corner made the whole
    thing run backwards: the model keyed out and the magenta kept. So a caller
    that crops reads the colour off the plate first and passes it in.
    """
    im = im.copy()
    px = im.load()
    w, h = im.size
    seeds = [(x, y) for x in range(w) for y in (0, h - 1)]
    seeds += [(x, y) for y in range(h) for x in (0, w - 1)]
    key = tuple(key)[:3] if key else px[0, 0][:3]
    seen = bytearray(w * h)
    queue = deque()
    for x, y in seeds:
        if not seen[y * w + x]:
            seen[y * w + x] = 1
            queue.append((x, y))
    cleared = 0
    while queue:
        x, y = queue.popleft()
        r, g, b, _ = px[x, y]
        if abs(r - key[0]) + abs(g - key[1]) + abs(b - key[2]) > tolerance * 3:
            continue
        px[x, y] = (0, 0, 0, 0)
        cleared += 1
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx]:
                seen[ny * w + nx] = 1
                queue.append((nx, ny))
    if chroma_signature(key) >= 60:
        cleared += drop_enclosed(im, key, tolerance)
    defringe(im, key, tolerance)
    return im, cleared


def erode(im, pixels):
    """Shave the outermost pixels of the matte.

    Unmixing recovers a soft edge but cannot rescue a pixel that is mostly
    backdrop, and those are what is left of a halo. Shaving them costs a sliver of
    silhouette at the source's resolution, which is far finer than the 64pt canvas
    this ends up on, and is the difference between a cut-out and a cut-out with a
    coloured rim around it.
    """
    if pixels < 1:
        return
    px = im.load()
    w, h = im.size
    for _ in range(pixels):
        doomed = [(x, y) for y in range(h) for x in range(w)
                  if px[x, y][3] != 0
                  and any(px[nx, ny][3] == 0
                          for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))
                          if 0 <= nx < w and 0 <= ny < h)]
        for x, y in doomed:
            px[x, y] = (0, 0, 0, 0)


def defringe(im, key, tolerance, band=3):
    """Take the backdrop's colour back out of the edge pixels.

    An edge pixel is a blend of model and backdrop, so it survives the flood and
    keeps a rim of the backdrop's colour -- the green or magenta halo that makes a
    cut-out look cut out. Reading that blend as C = a*model + (1-a)*backdrop gives
    both the pixel's real alpha and its real colour.
    """
    px = im.load()
    w, h = im.size
    edge = []
    for y in range(h):
        for x in range(w):
            if px[x, y][3] != 0:
                continue
            for dy in range(-band, band + 1):
                for dx in range(-band, band + 1):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and px[nx, ny][3] == 255:
                        edge.append((nx, ny))
    # How much backdrop is in a pixel, by colour difference rather than by
    # distance from the backdrop's colour. Distance does not work: half a dark
    # model mixed into magenta still lands far from magenta, so the pixel reads as
    # pure model and keeps its rim. What separates them is the backdrop's shape --
    # magenta is high red and blue against low green -- and that gap shrinks in
    # proportion as model is mixed in.
    high = [c for c in range(3) if key[c] >= 128]
    low = [c for c in range(3) if key[c] < 128]
    signature = chroma_signature(key)
    reach = max(1.0, tolerance * 2.5)

    def backdrop_share(pixel):
        if signature >= 60:
            gap = min(pixel[c] for c in high) - max(pixel[c] for c in low)
            return max(0.0, min(1.0, gap / signature))
        # A backdrop with no colour of its own: distance is all there is.
        distance = max(abs(pixel[c] - key[c]) for c in range(3))
        return max(0.0, 1.0 - min(1.0, distance / reach))

    for x, y in set(edge):
        r, g, b, _ = px[x, y]
        alpha = 1.0 - backdrop_share((r, g, b))
        if alpha >= 0.995:
            continue
        if alpha <= 0.02:
            px[x, y] = (0, 0, 0, 0)
            continue
        unmixed = tuple(
            max(0, min(255, int((c - (1 - alpha) * k) / alpha)))
            for c, k in ((r, key[0]), (g, key[1]), (b, key[2])))
        px[x, y] = unmixed + (int(alpha * 255),)


def add_shadow(im, offset=SHADOW_OFFSET, radius=SHADOW_RADIUS,
               opacity=SHADOW_OPACITY):
    """Lay a blurred copy of the silhouette under the model.

    Blurred on a padded canvas and cropped back, so the shadow does not fade
    towards the edges of a model that reaches them -- blurring in place treats
    everything outside the canvas as empty and eats the edge.

    Running this on art that already carries a shadow doubles it. Nothing detects
    that, because a shadow is indistinguishable from dark pixels that belong to
    the creature; rebuild from the source rather than from `images/`.
    """
    width, height = im.size
    pad = int(radius * 3) + max(abs(offset[0]), abs(offset[1])) + 2
    canvas = Image.new("L", (width + pad * 2, height + pad * 2), 0)
    canvas.paste(im.getchannel("A"), (pad + offset[0], pad + offset[1]))
    canvas = canvas.filter(ImageFilter.GaussianBlur(radius))
    mask = canvas.crop((pad, pad, pad + width, pad + height))
    if opacity != 1.0:
        mask = mask.point(lambda v: int(max(0, min(255, v * opacity))))
    shadow = Image.new("RGBA", (width, height), SHADOW_COLOUR + (0,))
    shadow.putalpha(mask)
    return Image.alpha_composite(shadow, im)


def parse_crop(text):
    """`x,y,w,h` as the portrait studio prints it, in screenshot pixels."""
    if not text:
        return None
    parts = [p.strip() for p in text.replace(" ", "").split(",")]
    if len(parts) != 4 or not all(p.lstrip("-").isdigit() for p in parts):
        sys.exit("--crop wants four numbers, x,y,w,h -- got %r" % text)
    x, y, w, h = (int(p) for p in parts)
    if w <= 0 or h <= 0:
        sys.exit("--crop width and height must be positive")
    return (x, y, x + w, y + h)


def build(source, tolerance=32, target_height=TARGET_HEIGHT, centre_x=CENTRE_X,
          erode_px=None, shadow=True, crop=None, like=None):
    """(128x64 portrait, note) from `source`.

    `like` is a retail portrait to frame the cut by instead of standing the
    whole model on the bottom edge at `target_height`; see like_crop.
    """
    im = open_any(source)
    key = None
    if crop:
        # The guide box, as the studio measured it on screen. Taking it before
        # anything else is the whole point: the steps below crop to the outline
        # of what is left, so whatever is still in the picture -- the legs, and
        # the lit ground they stand on -- is what the 61pt height gets spent on.
        # The backdrop's colour is read off the full plate first, because a good
        # crop may well have no backdrop in any of its corners.
        key = im.convert("RGB").getpixel((0, 0))
        im = im.crop(crop)
    if im.size == (WIDTH, HEIGHT) and has_alpha(im):
        if shadow:
            return add_shadow(im), "already a portrait, shadow added"
        return im, "already a portrait, copied as is"
    note = "used the source's own alpha"
    if not has_alpha(im):
        im, cleared = drop_background(im, tolerance, key)
        share = 100.0 * cleared / (im.width * im.height)
        note = "cleared %.0f%% as background" % share
        if share < 2:
            note += " -- looks wrong, try --tolerance higher"
        elif share > 97:
            note += " -- looks wrong, try --tolerance lower"
        box = im.split()[3].getbbox()
        if box:
            # One finished pixel's worth, so the shave is invisible once scaled.
            auto = max(1, min(6, round((box[3] - box[1]) / target_height)))
            erode(im, auto if erode_px is None else erode_px)
    box = im.split()[3].getbbox()
    if not box:
        sys.exit("nothing left after removing the background -- lower --tolerance")
    if like:
        # Framed as the retail portrait frames the same model: see like_crop.
        crop = like_crop(im.getchannel("A"), open_any(like))
        if crop is None:
            sys.exit("%s has nothing in it to frame by" % like)
        out = im.crop(crop).resize((WIDTH, HEIGHT), Image.LANCZOS)
        note += ", framed like %s" % os.path.splitext(os.path.basename(like))[0]
    else:
        model = im.crop(box)
        scale = target_height / model.height
        if model.width * scale > WIDTH:
            scale = WIDTH / model.width
        model = model.resize((max(1, round(model.width * scale)),
                              max(1, round(model.height * scale))), Image.LANCZOS)

        out = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
        x = round(centre_x - model.width / 2)
        x = max(0, min(WIDTH - model.width, x))
        out.alpha_composite(model, (x, HEIGHT - model.height))
    if shadow:
        out = add_shadow(out)
        note += ", with shadow"
    return out, note


def cmd_build(args):
    out, note = build(args.source, args.tolerance, args.height, args.centre_x,
                      args.erode, not args.no_shadow, parse_crop(args.crop),
                      args.like)
    name = args.name
    for prefix in ("I.UIEJBoss", "UIEJBoss"):
        if name.startswith(prefix):
            name = name[len(prefix):]
    path = args.out or os.path.join(AG_ROOT, "images", "UIEJBoss%s.png" % name)
    print("  %s" % note)
    if args.dry_run:
        print("would write %s" % os.path.relpath(path, AG_ROOT))
        return
    out.save(path)
    print("%s  %dx%d" % (os.path.relpath(path, AG_ROOT).replace("\\", "/"),
                         out.width, out.height))
    print("    portrait = I.UIEJBoss%s," % name)


#--------------------------------------------------------------------------
# Checking a finished portrait.
#
# Three things have gone wrong in practice and none of them is visible at
# 128x64 on a dark panel, which is why they are measured rather than looked at:
#
#   * backdrop left in the picture. A creature covering the plate's top-left
#     corner once inverted the key entirely and the result -- solid magenta with
#     bone fragments in it -- scored *better* on coverage than the real thing,
#     because the magenta counted as creature.
#   * too little of the creature. Below about 25% of its own box a model stops
#     reading as itself and becomes scattered specks.
#   * art behind the boss name. The row draws the 128x64 at TOPLEFT (-4, 13)
#     and the name at LEFT 105, so x 109 onwards is under the first letters.
#--------------------------------------------------------------------------

NAME_STARTS_AT = 109
THIN = 25.0

#--------------------------------------------------------------------------
# The standard: what UI-EJ-TEMPLATE.psd says a portrait looks like.
#
# The template is the maintainer's Photoshop file, a 128x64 canvas with one
# layer per hand-placed portrait -- 60 of them, from which 53 of the shipped
# PNGs were saved. It carries no guides; the standard is how those layers sit
# on the canvas, measured the way `measure` measures a PNG (alpha > 128, after
# the drop shadow every shipped portrait has). Each limit is the template's own
# extreme, so every portrait placed on it passes and nothing tighter is asked.
# tools/README.md has the table and where each number comes from.
#
# Every placed portrait is a bust cut off by the bottom edge, its crown in the
# top third, filling at least 58 across with no more than 25 empty on the left,
# centred left of the middle because the boss name sits over the right.
#--------------------------------------------------------------------------

STANDARD_SOLID = 128      # alpha above this counts as the creature
STANDARD = (
    # rule,         measurement, low,   high,  what it means
    ("top",         "top",       None,  19,    "crown in the top third"),
    # 62, not 64: portraits cut from retail art often stop a pixel or two short.
    ("bottom",      "bottom",    62,    None,  "cut off by the bottom edge"),
    ("width",       "width",     58,    None,  "wide enough to read"),
    ("left margin", "left",      None,  25,    "no wide empty margin on the left"),
    ("centre",      "centre_x",  42,    67,    "centred a little left of middle"),
    ("coverage",    "coverage",  23.0,  None,  "% of the canvas that is creature"),
    # Not a template extreme, since the template has no upper limit on width:
    # the gap between what was accepted and what was not. Of the strip from
    # NAME_STARTS_AT on, the most any template, retail or hand-placed portrait
    # fills is 10.3% (Plunder's fist; Solistrasza's wing 8.6%), while the
    # side-on raptors sent back as too big filled 22-57% with their heads.
    ("name",        "under_name", None, 15.0,  "% of the strip behind the boss name that is creature"),
)

# Reported but never failed: arms or a throne back measure the same as a cut.
STANDARD_WARNINGS = (
    ("flat top",    "top_run",   None,  16,    "longest straight run on the top row"),
)


def measure(im):
    """The numbers the standard is written in, for one 128x64 portrait.

    `top_run` is the longest unbroken stretch of the subject's topmost row: a
    head is round, so a long straight edge there is a cut across the model. It
    is 0 when the model runs off the top of the canvas, which the template does
    often and on purpose.
    """
    alpha = im.getchannel("A")
    solid = alpha.point(lambda v: 255 if v > STANDARD_SOLID else 0)
    m = {"size": im.size}
    box = solid.getbbox()
    if not box:
        return m
    x0, y0, x1, y1 = box
    values = list(pixels(solid))
    top_run = run = 0
    if y0 > 0:
        for v in values[y0 * im.width:(y0 + 1) * im.width]:
            run = run + 1 if v else 0
            top_run = max(top_run, run)
    strip = list(pixels(solid.crop((NAME_STARTS_AT, 0, im.width, im.height))))
    m.update(top=y0, bottom=y1, left=x0, width=x1 - x0,
             centre_x=(x0 + x1) / 2.0, top_run=top_run,
             coverage=100.0 * sum(1 for v in values if v) / len(values),
             under_name=100.0 * sum(1 for v in strip if v) / max(1, len(strip)))
    return m


def _outside(m, rules):
    """[(rule, message)] for every rule in `rules` the measurements miss."""
    missed = []
    for rule, field, low, high, meaning in rules:
        value = m[field]
        if (low is None or value >= low) and (high is None or value <= high):
            continue
        allowed = ("%g-%g" % (low, high) if low is not None and high is not None
                   else ">= %g" % low if low is not None else "<= %g" % high)
        missed.append((rule, "%s %g, allowed %s (%s)" % (
            field, round(value, 1), allowed, meaning)))
    return missed


def against_standard(m):
    """[(rule, message)] for every rule the measurements miss."""
    if m["size"] != (WIDTH, HEIGHT):
        return [("size", "%dx%d, wants %dx%d" % (m["size"] + (WIDTH, HEIGHT)))]
    if "top" not in m:
        return [("empty", "nothing in it above alpha %d" % STANDARD_SOLID)]
    return _outside(m, STANDARD)


def standard_warnings(m):
    """[(rule, message)] for the warning-only rules the measurements miss."""
    if m["size"] != (WIDTH, HEIGHT) or "top" not in m:
        return []
    return _outside(m, STANDARD_WARNINGS)


# Width and left margin stand in for zoom: a finished PNG has no chin to find,
# and a waist-up figure framed too far out (Atrexis, Lyn, Shade) is narrow and
# leaves a wide margin. A bust `auto` sized on the head (framed_on_head) has
# the template's head size by construction, so for it they say only that the
# creature is slim -- Katerina the Cleaner framed head and shoulders is 53
# across -- and are reported as warnings. Every other rule still fails.
ON_HEAD_WARNS = ("width", "left margin")


def judge(m, on_head=False):
    """([(rule, message)] failures, [(rule, message)] warnings) for a portrait;
    `on_head` when `auto` sized it on the creature's head."""
    failures, warnings = against_standard(m), standard_warnings(m)
    if on_head:
        warnings = warnings + [f for f in failures if f[0] in ON_HEAD_WARNS]
        failures = [f for f in failures if f[0] not in ON_HEAD_WARNS]
    return failures, warnings


# Portraits the maintainer has accepted, standard or not. A forced pick (named
# in --pick, or cut by hand) or a head-framed one can miss the standard and
# still be the portrait he chose, and without a record `auto` would replace it
# on the next run and `check` would fail it forever. `auto --wire` writes one
# entry per boss it wires, keyed by art key and encounterID, with the hash of
# the file it wrote: a portrait changed since is no longer the accepted one.
PICKS_PATH = os.path.join(HERE, "portrait_picks.json")


def load_picks(path):
    """The recorded picks, [] when there is no file yet."""
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)["picks"]


def save_picks(picks, path):
    picks = sorted(picks, key=lambda p: (p["key"], p["encounterID"]))
    with open(path, "w", newline="\n", encoding="utf-8") as fh:
        json.dump({"picks": picks}, fh, indent=2)
        fh.write("\n")


def recorded_pick(image_path, picks, encounter_id=None):
    """The pick recorded for this exact portrait file, or None.

    Matched on the art key in the file's name and the file's hash, and on the
    encounter when one is given.
    """
    name = os.path.basename(image_path)
    if not (name.startswith("UIEJBoss") and name.endswith(".png")):
        return None
    key = name[len("UIEJBoss"):-len(".png")]
    digest = None
    for pick in picks:
        if pick["key"] != key:
            continue
        if encounter_id is not None and pick["encounterID"] != encounter_id:
            continue
        digest = digest or file_sha256(image_path)
        if pick["sha256"] == digest:
            return pick
    return None


def accepted_as(failures, pick):
    """Why a portrait missing the standard is still accepted, or None.

    "forced" for the maintainer's own pick, whatever it misses. "head-framed"
    for a bust `auto` sized on the head when all it misses is ON_HEAD_WARNS,
    which is what `judge` let it through on.
    """
    if not pick:
        return None
    if pick.get("forced"):
        return "forced"
    if pick.get("on_head") and all(rule in ON_HEAD_WARNS for rule, _ in failures):
        return "head-framed"
    return None


def check(path, key):
    """([report lines], [(rule, message)]) for one portrait."""
    im = open_any(path)
    measured = measure(im)
    failures = against_standard(measured)
    warnings = standard_warnings(measured)
    alpha = im.getchannel("A")
    box = alpha.getbbox()
    if not box:
        return ["%s: nothing in it at all" % os.path.basename(path)], failures

    values = list(pixels(alpha))
    solid = sum(1 for v in values if v >= 200)
    fill = 100.0 * solid / ((box[2] - box[0]) * (box[3] - box[1]))

    # Only pixels that are actually drawn can be leftover backdrop; the shadow
    # is black at low alpha and would otherwise read as a near miss on green.
    left = 0
    if key:
        for r, g, b, a in pixels(im):
            if a >= 32 and abs(r - key[0]) + abs(g - key[1]) + abs(b - key[2]) <= 150:
                left += 1

    strip = list(pixels(alpha.crop((NAME_STARTS_AT, 0, WIDTH, HEIGHT))))
    under = 100.0 * sum(1 for v in strip if v >= 32) / len(strip)

    lines = ["%s  %dx%d, filling %.1f%% of its box" % (
        os.path.basename(path), im.width, im.height, fill)]
    if fill < THIN:
        lines.append("  [warn] thin -- shipped art runs 34-55% and retail's own "
                     "34-37%; frame tighter on the creature, or accept it for "
                     "something as full of gaps as a spider")
    if key and left:
        lines.append("  [warn] %d pixels still match the backdrop %s -- raise "
                     "--tolerance, or shoot against the other colour if the "
                     "creature shares it" % (left, key))
    if under > 12:
        lines.append("  [warn] %.0f%% of the strip behind the boss name is drawn; "
                     "lower --height to narrow it, then --centre-x to move it "
                     "left" % under)
    for rule, message in warnings:
        lines.append("  [warn] %s: %s" % (rule, message))
    for rule, message in failures:
        lines.append("  [fail] %s: %s" % (rule, message))
    if len(lines) == 1:
        lines.append("  nothing to report")
    return lines, failures


def cmd_check(args):
    key = None
    if args.key:
        parts = args.key.split(",")
        if len(parts) != 3 or not all(p.strip().isdigit() for p in parts):
            sys.exit("--key wants three numbers, r,g,b")
        key = tuple(int(p) for p in parts)
    paths = list(args.portraits)
    if args.all:
        paths += sorted(glob.glob(os.path.join(AG_ROOT, "images", "UIEJBoss*.png")))
    if not paths:
        sys.exit("name a portrait, or pass --all for every one in images/")

    picks = load_picks(PICKS_PATH)
    failed = accepted = 0
    for path in paths:
        lines, failures = check(path, key)
        why = accepted_as(failures, recorded_pick(path, picks)) if failures else None
        if why:
            accepted += 1
            verdict = "accepted (%s)" % why
            lines.append("  %s: the maintainer's pick, recorded in %s" % (
                verdict, os.path.basename(PICKS_PATH)))
        else:
            failed += bool(failures)
            verdict = "FAIL" if failures else "pass"
        if args.all:
            # One row each: sixty-odd full reports is more than anyone reads.
            name = os.path.basename(path)[:-4]
            if name.startswith("UIEJBoss"):
                name = name[len("UIEJBoss"):]
            warned = standard_warnings(measure(open_any(path)))
            print("%-28s %s  %s" % (name, verdict,
                                    ", ".join([rule for rule, _ in failures] +
                                              ["[warn] %s" % rule for rule, _ in warned])))
        else:
            for line in lines:
                print(line)
    if len(paths) > 1:
        print("\n%d of %d meet the standard%s" % (
            len(paths) - failed - accepted, len(paths),
            ", %d more accepted as picked" % accepted if accepted else ""))
    if failed:
        sys.exit(1)


# The id every boss with no art of its own carries.
PLACEHOLDER = "521744"
ENCOUNTER_RE = re.compile(r'^\t\tname = "([^"]+)",(.*?)(?=^\t\tname = "|\Z)',
                          re.M | re.S)
PORTRAIT_RE = re.compile(r"^\t\tportrait = ([^,\r\n]+),", re.M)


def art_key(boss):
    """LynTheIgnored from "Lyn the Ignored"."""
    words = re.findall(r"[A-Za-z0-9]+", boss)
    return "".join(w[:1].upper() + w[1:] for w in words)


def normalise(text):
    return re.sub(r"[^a-z0-9]", "", text.lower())


def read_text(path):
    with open(path, newline="", encoding="utf-8") as fh:
        return fh.read()


def placeholder_bosses():
    """Every encounter still carrying the placeholder, or no portrait line at
    all (the journal then draws its default), in file order."""
    found = []
    pattern = os.path.join(AG_ROOT, "data", "*", "*", "*.lua")
    for path in sorted(glob.glob(pattern)):
        text = read_text(path)
        instance = re.search(r'^\tname = "([^"]+)"', text, re.M)
        if not instance:
            continue
        for match in ENCOUNTER_RE.finditer(text):
            portrait = PORTRAIT_RE.search(match.group(2))
            if not portrait or portrait.group(1).strip() == PLACEHOLDER:
                found.append((path, instance.group(1), match.group(1)))
    return found


def cmd_worklist(args):
    found = placeholder_bosses()
    current = None
    for path, instance, boss in found:
        if instance != current:
            current = instance
            print("\n%s" % instance)
        if args.names:
            print("    %s.png" % boss)
        else:
            print("    %-28s -> images/UIEJBoss%s.png" % (boss, art_key(boss)))
    print("\n%d bosses still on the placeholder or with no portrait." % len(found))
    if not args.names:
        print("`worklist --names` prints just the filenames to shoot, one per line.")


def wire(path, boss, key):
    """Point one encounter's portrait at its new art, leaving the rest alone."""
    # Only the matched `portrait = ...,` is replaced, so every line ending in the
    # file survives untouched and none of this has to know what they are.
    text = read_text(path)
    for match in ENCOUNTER_RE.finditer(text):
        if match.group(1) != boss:
            continue
        body = match.group(2)
        portrait = PORTRAIT_RE.search(body)
        if not portrait:
            return False, "no portrait line"
        start = match.start(2) + portrait.start()
        end = match.start(2) + portrait.end()
        new = "\t\tportrait = I.UIEJBoss%s," % key
        text = text[:start] + new + text[end:]
        with open(path, "w", newline="", encoding="utf-8") as fh:
            fh.write(text)
        return True, None
    return False, "encounter not found"


def cmd_batch(args):
    wanted = {normalise(boss): (path, boss) for path, _, boss in placeholder_bosses()}
    sources = [p for p in sorted(glob.glob(os.path.join(args.folder, "*")))
               if p.lower().endswith((".png", ".jpg", ".jpeg", ".blp", ".tga"))]
    if not sources:
        sys.exit("no images in %s" % args.folder)

    done, unmatched = 0, []
    for source in sources:
        stem = os.path.splitext(os.path.basename(source))[0]
        hit = wanted.get(normalise(stem))
        if not hit:
            unmatched.append(stem)
            continue
        path, boss = hit
        key = art_key(boss)
        out, note = build(source, args.tolerance, args.height, args.centre_x,
                          args.erode, not args.no_shadow)
        target = os.path.join(AG_ROOT, "images", "UIEJBoss%s.png" % key)
        if not args.dry_run:
            out.save(target)
        print("  %-28s -> UIEJBoss%s.png   (%s)" % (boss, key, note))
        if args.wire and not args.dry_run:
            ok, why = wire(path, boss, key)
            if not ok:
                print("      could not wire it up: %s" % why)
        done += 1

    print("\n%d portrait%s%s" % (done, "" if done == 1 else "s",
                                 " (dry run, nothing written)" if args.dry_run else ""))
    if args.wire and not args.dry_run:
        print("data files updated; the rest still carry the placeholder.")
    elif done:
        print("run again with --wire to point the data files at them.")
    if unmatched:
        print("\n%d file%s matched no boss still on the placeholder:"
              % (len(unmatched), "" if len(unmatched) == 1 else "s"))
        for stem in unmatched:
            print("    %s" % stem)
        print("Name each file after the boss -- `worklist --names` prints them.")


#--------------------------------------------------------------------------
# Automatic portraits.
#
# "Shoot all" in the studio logs every screenshot it takes to
# SavedVariables.PortraitShots, one record per shot. WoW names the screenshots
# by the second they were taken and nothing else, so the log is the only thing
# that says which file is which boss, and the pairing below is how a folder of
# anonymous TGAs gets its names back.
#--------------------------------------------------------------------------

# How late a file may be stamped after its record. The addon logs the shot just
# before asking the client for it, and the client names it from its own clock.
STAMP_SLACK = 2

# Two records further apart than this belong to different sessions. Shots in one
# run are a few seconds apart; a longer silence means the studio was closed and
# whatever was taken in between is unrelated and must not fail the next run.
RUN_GAP = 120

# When nothing pairs, how many of the newest stamps from each side to show: the
# last run is what was meant, and a few are enough to see the two disagree.
NEWEST_SHOWN = 3


def tokenize_lua(text):
    """Tokens of the subset of Lua that WoW writes into SavedVariables.

    Only `{ } , =`, `[key]`, strings, numbers and true/false/nil appear; there is
    no expression to evaluate, so a tokenizer is all the reading it takes and no
    Lua is run on a file that came off another machine. Comments are the
    `-- [1]` markers WoW adds after each array entry.
    """
    tokens = []
    pos = 0
    escapes = {"n": "\n", "r": "\r", "t": "\t"}
    while pos < len(text):
        ch = text[pos]
        if ch.isspace():
            pos += 1
        elif text.startswith("--", pos):
            end = text.find("\n", pos)
            pos = len(text) if end < 0 else end
        elif ch in "{}[],=":
            tokens.append(ch)
            pos += 1
        elif ch == '"':
            chars = []
            pos += 1
            while pos < len(text) and text[pos] != '"':
                if text[pos] == "\\" and pos + 1 < len(text):
                    pos += 1
                    chars.append(escapes.get(text[pos], text[pos]))
                else:
                    chars.append(text[pos])
                pos += 1
            tokens.append(("str", "".join(chars)))
            pos += 1
        else:
            match = re.compile(r"[A-Za-z0-9_.+-]+").match(text, pos)
            if not match:
                sys.exit("cannot read the SavedVariables file near %r" % text[pos:pos + 20])
            word = match.group()
            pos = match.end()
            if word in ("true", "false", "nil"):
                tokens.append(("lit", {"true": True, "false": False, "nil": None}[word]))
            elif re.match(r"[A-Za-z_]\w*$", word):
                # A bare field name, `file = 1`: WoW never writes one, but the
                # addon's own data files do (read_portrait_guides).
                tokens.append(("name", word))
            else:
                try:
                    tokens.append(("lit", int(word)))
                except ValueError:
                    tokens.append(("lit", float(word)))
    return tokens


def parse_lua_value(tokens, i):
    """(value, next index) for the value starting at tokens[i].

    A table with only positional entries comes back as a list, one with any key
    as a dict -- which is how WoW writes arrays and records respectively.
    """
    token = tokens[i]
    if token != "{":
        return token[1], i + 1
    i += 1
    items, keyed = [], {}
    while tokens[i] != "}":
        if tokens[i] == "[":
            key, i = parse_lua_value(tokens, i + 1)
            value, i = parse_lua_value(tokens, i + 2)    # past `]` and `=`
            keyed[key] = value
        elif tokens[i][0] == "name" and tokens[i + 1] == "=":
            value, next_i = parse_lua_value(tokens, i + 2)
            keyed[tokens[i][1]] = value
            i = next_i
        else:
            value, i = parse_lua_value(tokens, i)
            items.append(value)
        if tokens[i] == ",":
            i += 1
    if keyed:
        return keyed, i + 1
    return items, i + 1


def read_portrait_shots(sv_path):
    """The shot log from a SavedVariables file, as a list of dicts; [] if none."""
    text = read_text(sv_path)
    marker = '["PortraitShots"]'
    at = text.find(marker)
    if at < 0:
        return []
    try:
        tokens = tokenize_lua(text[at + len(marker):])
        if not tokens or tokens[0] != "=":
            return []
        shots, _ = parse_lua_value(tokens, 1)
    except (IndexError, ValueError, TypeError):
        sys.exit("cannot read PortraitShots from %s -- the file looks truncated "
                 "or damaged" % sv_path)
    return shots if isinstance(shots, list) else []


def read_portrait_guide_picks(sv_path):
    """{encounterID: file id} the studio's guide picker stored in a SavedVariables
    file (PortraitGuidePicks); {} if none."""
    text = read_text(sv_path)
    marker = '["PortraitGuidePicks"]'
    at = text.find(marker)
    if at < 0:
        return {}
    try:
        tokens = tokenize_lua(text[at + len(marker):])
        if not tokens or tokens[0] != "=":
            return {}
        picks, _ = parse_lua_value(tokens, 1)
    except (IndexError, ValueError, TypeError):
        sys.exit("cannot read PortraitGuidePicks from %s -- the file looks truncated "
                 "or damaged" % sv_path)
    return {int(k): int(v) for k, v in picks.items()
            if isinstance(k, int) and isinstance(v, int)} if isinstance(picks, dict) else {}


def screenshot_stamp(filename):
    """`MMDDYY_HHMMSS` from a WoWScrnShot_ name, or None for any other file."""
    match = re.match(r"WoWScrnShot_(\d{6}_\d{6})", os.path.basename(filename))
    return match.group(1) if match else None


def stamp_seconds(stamp):
    return datetime.strptime(stamp, "%m%d%y_%H%M%S").timestamp()


class ShotMismatch(Exception):
    """The log and the screenshot folder disagree inside the run they both cover."""

    def __init__(self, unmatched_records, unmatched_files):
        self.unmatched_records = unmatched_records
        self.unmatched_files = unmatched_files
        super().__init__("%d logged shot(s) have no screenshot and %d screenshot(s) "
                         "have no logged shot" % (len(unmatched_records),
                                                  len(unmatched_files)))


def pair_shots(records, files):
    """[(record, filename)] in record order, each shot matched to its screenshot.

    The folder holds every screenshot ever taken and the log holds earlier runs
    too, so neither is expected to match whole. The run is the stretch where
    both have something -- from the first record that has a file to the last --
    and inside it a record with no file, or a file with no record, means a shot
    was lost or one was taken by hand, so it refuses rather than hand a portrait
    the wrong boss's name.

    A failed shot (`ok` false) usually has no file, but one the studio gave up
    waiting for can still be written late. So once every taken shot has its
    file, each failed one claims a file left over in its own stamp window and
    discards it: that file is the failed plate, not one taken by hand, and the
    studio stops the run on a failure, so there is no later plate it could be.
    """
    taken = sorted((r for r in records if r["ok"]), key=lambda r: r["seq"])
    failed = sorted((r for r in records if not r["ok"]), key=lambda r: r["seq"])
    named = sorted((f for f in files if screenshot_stamp(f)), key=os.path.basename)
    stamps = {f: stamp_seconds(screenshot_stamp(f)) for f in named}

    def candidates(rec):
        start = stamp_seconds(rec["stamp"])
        return [f for f in named if 0 <= stamps[f] - start <= STAMP_SLACK]

    # Sessions that still have their screenshots are separate runs, and what
    # was shot between them is nobody's business: each is checked on its own.
    runs = []
    for rec in (r for r in taken if candidates(r)):
        if runs and (stamp_seconds(rec["stamp"])
                     - stamp_seconds(runs[-1][-1]["stamp"])) <= RUN_GAP:
            runs[-1].append(rec)
        else:
            runs.append([rec])

    pairs, used, lost, strays = [], set(), [], []
    spans = []
    for covered in runs:
        first = stamp_seconds(covered[0]["stamp"])
        last = stamp_seconds(covered[-1]["stamp"])
        spans.append((first, last))
        for rec in taken:
            if not first <= stamp_seconds(rec["stamp"]) <= last:
                continue
            free = [f for f in candidates(rec) if f not in used]
            if free:
                used.add(free[0])
                pairs.append((rec, free[0]))
            else:
                lost.append(rec)
    for rec in failed:
        late = [f for f in candidates(rec) if f not in used]
        if late:
            used.add(late[0])
    for first, last in spans:
        strays += [f for f in named
                   if first <= stamps[f] <= last + STAMP_SLACK and f not in used]
    if lost or strays:
        raise ShotMismatch(lost, strays)
    return pairs


# The two backdrops the studio shoots against. They differ by the full 255 in
# every channel, so any colour the creature can have is told apart on at least
# one of them -- which is the point of shooting it twice.
MAGENTA = (255, 0, 255)
GREEN = (0, 255, 0)

# Keying one plate on its own uses the same tolerance `build` defaults to.
PLATE_TOLERANCE = 32

# Room left round the creature when work is cut down to it, so the flood has
# backdrop to start from and the unmixing has backdrop to read.
BOX_MARGIN = 8

# Below this much coverage a pixel is backdrop that noise has tinted, and
# dividing by so little alpha only turns that noise into colour.
ALPHA_FLOOR = 0.02

# Two keyed plates agree when their silhouettes differ by less than this share
# of their union. Frozen animation leaves them identical to the pixel, so a
# real mismatch is a creature that moved and is anything but marginal.
AGREE_SHARE = 0.005

# A keyed pixel above this alpha is the creature rather than a stray edge, when
# judging its colour and how much of it there is.
SOLID_ALPHA = 128

# A keyed creature smaller than this many pixels is noise. A creature the
# magenta key ate whole (it is the backdrop's own colour) leaves nothing or
# next to nothing, and that is a reason to key the green plate instead.
MIN_CREATURE = 100

# Mean colour of a magenta-keyed creature that has magenta bled into it: strong
# red and blue, weak green. Magenta is exactly that, so a creature this close
# to it was keyed badly against magenta and the green plate is the better one.
BLEED_RED = 150
BLEED_BLUE = 150
BLEED_GREEN = 100

# ImageMath.eval became unsafe_eval in Pillow 12; take whichever is there, as
# `pixels` does for getdata.
_math = getattr(ImageMath, "unsafe_eval", None) or ImageMath.eval


def off_backdrop(im, key, tolerance=PLATE_TOLERANCE):
    """Mask (255 where set) of the pixels further from `key` than the keyer's reach."""
    rgb = im.convert("RGB")
    key = tuple(int(round(c)) for c in key[:3])
    r, g, b = ImageChops.difference(rgb, Image.new("RGB", rgb.size, key)).split()
    off = ImageChops.add(ImageChops.add(r, g), b)
    return off.point(lambda v: 255 if v > tolerance * 3 else 0)


def creature_box(im, key, tolerance=PLATE_TOLERANCE):
    """The box round everything in `im` that is not the backdrop, or None.

    A 2560x1440 screenshot is mostly backdrop, and the keyer walks pixels in
    Python, so all the slow work is done inside this box and pasted back.
    """
    box = off_backdrop(im, key, tolerance).getbbox()
    if not box:
        return None
    w, h = im.size
    return (max(0, box[0] - BOX_MARGIN), max(0, box[1] - BOX_MARGIN),
            min(w, box[2] + BOX_MARGIN), min(h, box[3] + BOX_MARGIN))


def single_plate(im, key, tolerance=PLATE_TOLERANCE):
    """The creature keyed out of one plate, as RGBA the size of the plate."""
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    box = creature_box(im, key, tolerance)
    if box:
        keyed, _ = drop_background(im.convert("RGBA").crop(box), tolerance, key)
        out.paste(keyed, box[:2])
    return out


def difference_matte(on_magenta, on_green):
    """RGBA of the creature, recovered from the same shot over two backdrops.

    A pixel is C = a*model + (1-a)*backdrop, so the two plates differ by exactly
    (1-a) times the gap between the backdrops, whatever the model's colour: that
    gives alpha even where the creature is translucent, which a keyer cannot do.
    With alpha known the magenta plate is unmixed for colour.

    The backdrops are read from the plates' corners rather than taken to be
    MAGENTA and GREEN: the studio's are 242, not 255, and assuming 255 makes
    the gap too wide, so bare backdrop came out about a fifth opaque.
    """
    mag = [band.convert("F") for band in on_magenta.convert("RGB").split()]
    grn = [band.convert("F") for band in on_green.convert("RGB").split()]
    mag_key, grn_key = backdrop_colour(on_magenta), backdrop_colour(on_green)
    gap = max(1.0, sum((m - g) ** 2 for m, g in zip(mag_key, grn_key)) ** 0.5)
    spread = _math("((mr - gr) ** 2 + (mg - gg) ** 2 + (mb - gb) ** 2) ** 0.5",
                   mr=mag[0], mg=mag[1], mb=mag[2], gr=grn[0], gg=grn[1], gb=grn[2])
    alpha = _math("convert(255 - d * k + 0.5, 'L')", d=spread, k=255 / gap)
    # Divided by a floored copy, so no pixel divides by zero; the floor's own
    # pixels are zeroed in the result, where there is no colour to recover.
    floor = round(ALPHA_FLOOR * 255) + 1
    divisor = ImageChops.lighter(alpha, Image.new("L", alpha.size, floor)).convert("F")
    bands = [_math("convert((p * 255 - (255 - a) * k) / a + 0.5, 'L')",
                   p=band, a=divisor, k=float(key))
             for band, key in zip(mag, mag_key)]
    alpha = alpha.point(lambda v: v if v >= floor else 0)
    return Image.merge("RGBA", bands + [alpha])


def backdrop_colour(im):
    """The backdrop's (r, g, b), as the median of the four corners per channel.

    The studio frames the creature well inside the shot, so the corners are
    bare backdrop; the median shrugs off one corner a creature does reach.
    """
    rgb = im.convert("RGB")
    w, h = rgb.size
    corners = [rgb.getpixel(xy) for xy in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1))]
    middle = [sorted(c[i] for c in corners)[1:3] for i in range(3)]
    return tuple((low + high) / 2.0 for low, high in middle)


def plates_agree(on_magenta, on_green, tolerance=24):
    """True when both plates show the creature in the same place.

    Matting from two plates only holds if the creature did not move between
    them; if it did, the difference reads the movement as translucency.

    The plates are compared raw, with no keying, because a keyer clears faint
    translucent edges on one plate and keeps them on the other, which would
    read as movement. What does not need a keyer: a pixel of a creature that
    covers it by `a` differs between the plates by (1-a) times the backdrop
    gap, so red, green (reversed) and blue must differ by the same amount.
    Where they do not, something other than the creature changed. Only pixels
    that are solid on at least one plate are judged, so faint halos and bare
    backdrop never count.

    "The same amount" is in proportion to the gap in each channel, read off the
    plates as difference_matte does: a colour grade over the whole screen left
    the Hall of Thanes backdrops 19 apart in red and about 60 in green and blue,
    so equal shifts called every pixel of the frame a mismatch. What is judged
    is how far a pixel's shift strays from the line of the gap.
    """
    if on_magenta.size != on_green.size:
        return False
    mag_key, grn_key = backdrop_colour(on_magenta), backdrop_colour(on_green)
    solid = ImageChops.lighter(off_backdrop(on_magenta, mag_key, tolerance),
                               off_backdrop(on_green, grn_key, tolerance))
    union = solid.histogram()[255]
    if not union:
        return True
    mag = [band.convert("F") for band in on_magenta.convert("RGB").split()]
    grn = [band.convert("F") for band in on_green.convert("RGB").split()]
    gap = [m - g for m, g in zip(mag_key, grn_key)]
    shifts = [_math("m - g", m=m, g=g) for m, g in zip(mag, grn)]
    along = _math("(s0 * d0 + s1 * d1 + s2 * d2) / dd", s0=shifts[0], s1=shifts[1],
                  s2=shifts[2], d0=gap[0], d1=gap[1], d2=gap[2],
                  dd=max(1.0, sum(d * d for d in gap)))
    stray = _math("(s0 - t * d0) ** 2 + (s1 - t * d1) ** 2 + (s2 - t * d2) ** 2",
                  s0=shifts[0], s1=shifts[1], s2=shifts[2], t=along,
                  d0=gap[0], d1=gap[1], d2=gap[2])
    odd = _math("convert((s > k) * 255, 'L')", s=stray, k=float(tolerance ** 2))
    differ = ImageChops.multiply(odd, solid).histogram()[255]
    return differ <= union * AGREE_SHARE


def matte(on_magenta, on_green):
    """(RGBA cut-out, note saying how it was made); either plate may be None.

    Two plates that agree give the true matte. Otherwise one plate is keyed
    alone -- the magenta one, unless the creature is purple enough that magenta
    has bled into it, or magenta ate it altogether, then the green. Each plate
    is keyed at most once.

    Each plate is keyed on its own backdrop as read off its corners, not on
    MAGENTA and GREEN, for the reason difference_matte gives. A backdrop out
    of the keyer's reach of the studio's colour means something graded the
    whole screen, creature included, so the note says so: the cut-out is the
    right shape but its colours are not the model's.
    """
    if on_magenta is None and on_green is None:
        sys.exit("no plate to matte")
    mag_key = backdrop_colour(on_magenta) if on_magenta is not None else MAGENTA
    grn_key = backdrop_colour(on_green) if on_green is not None else GREEN
    out, note = _matte(on_magenta, on_green, mag_key, grn_key)
    tinted = [name for name, key, studio in (("magenta", mag_key, MAGENTA),
                                             ("green", grn_key, GREEN))
              if sum(abs(k - s) for k, s in zip(key, studio)) > PLATE_TOLERANCE * 3]
    if tinted:
        note += ", backdrop tinted (%s) - reshoot" % " and ".join(tinted)
    return out, note


def _matte(on_magenta, on_green, mag_key, grn_key):
    """matte's choice of method, with the backdrops already read."""
    if on_magenta is not None and on_green is not None:
        if (creature_box(on_magenta, mag_key) is None
                and creature_box(on_green, grn_key) is None):
            return Image.new("RGBA", on_magenta.size, (0, 0, 0, 0)), "no creature"
        if plates_agree(on_magenta, on_green):
            return difference_matte(on_magenta, on_green), "two plates"
    if on_magenta is None:
        return single_plate(on_green, grn_key), "green only"
    keyed = single_plate(on_magenta, mag_key)
    if on_green is not None:
        mask = keyed.split()[3].point(lambda v: 255 if v > SOLID_ALPHA else 0)
        if mask.histogram()[255] < MIN_CREATURE:
            return single_plate(on_green, grn_key), "green only"
        r, g, b = ImageStat.Stat(keyed.convert("RGB"), mask).mean
        if r > BLEED_RED and b > BLEED_BLUE and g < BLEED_GREEN:
            return single_plate(on_green, grn_key), "green only"
    return keyed, "magenta only"


# Framing a bust from a shot of the whole creature.
#
# The template's portraits are all busts: crown near the top, cut across the
# chest, a little left of centre. For anything standing upright, how tight a
# bust is is how big the head is in it, so that is what the crop is sized by;
# for anything wider than tall, which has no head to measure from, it is how
# wide the creature is where the bottom edge cuts it. Three sizes give three
# candidates to choose between.
VARIANTS = ("tight", "medium", "loose")

# Rows of the 64 the head takes, from head_top's crown to the chin, in the
# template's 42 humanoid layers (judged by eye on 4x enlargements; the beasts,
# constructs and winged things are left out): 20-36, lower quartile 24, median
# 26.5, upper quartile 30. So the medium bust is the template's median head and
# tight and loose its quartiles. The chin sits at row 34 of 64 on the median
# layer: the frame is the head and as much again of shoulders and chest.
HEAD_ROWS = {"tight": 30, "medium": 26.5, "loose": 24}

# A shot's head, crown to chin, as a share of the creature's height from
# head_top: 0.130 for Katerina the Cleaner, 0.135 for The Questioner and 0.146
# for Overseer Wrex, on 3840x2160 shots. The chin cannot be found on the
# silhouette instead -- the narrowest row under the crown is the brow on Wrex
# (row 31, chin at 57) and The Questioner (19 against 48), because shoulder
# armour rises level with the jaw -- so the head is taken as this share of
# the height, which the three agree on to within a tenth.
HEAD_SHARE = 0.135

# The widest a medium bust sized on the head is drawn, in columns of the 128.
# HEAD_SHARE overstates the head of a short, broad creature: Overseer Wrex's
# shoulders are 210 across against 140 for The Questioner at the same height,
# so his bust filled all 128 columns and his head, crown to chin, took 33 rows
# to The Questioner's 28. The template's 60 layers are 57-128 wide, median 85,
# upper quartile 93. Blizzard's own dwarves agree: the Blackrock Depths male
# dwarf portraits (Angerforge, Hurley, Thaurissan, Fineous) are 81, 85, 83 and
# 85 wide shadow included, crown at rows 4-7, head 17-22 rows crown to chin. A
# cap of 100 still left Wrex 103 wide with a head of about 26 rows; at 85 he is
# 86 wide, crown at row 3 (his topknot) and the head about 19-22 rows, among
# them. The Questioner is 84 (between 84 and 85: a cap of 84 re-crops him) and
# Katerina the Cleaner 53, so neither is touched. Tight and loose scale it by
# their head sizes (96 and 77), so a broad creature's three variants stay
# three different pictures.
BUST_WIDTH_MAX = 85

# For a creature wider than tall: its width on the bottom row (first to last
# solid pixel), measured from UI-EJ-TEMPLATE.psd's 60 layers, bottom-row width:
# lower quartile 63, median 73, upper quartile 84.75. A tighter crop magnifies
# the creature, so it is wider where it is cut. It does not size an upright
# bust: a waist-length crop of a broad-shouldered figure is as wide as a
# head-and-shoulders one of a slim figure.
WIDTH_TARGET = {"tight": 85, "medium": 73, "loose": 63}

# Where the template's layers put the crown and the middle: the medians of
# `measure`'s top and centre_x over the same 60 layers, shadow included.
TOP_TARGET = 6
CENTRE_TARGET = 57

# The shortest bust, as a share of the creature's height from its crown. A
# creature whose shoulders slope never gets as wide as the tighter targets
# below the neck, and searching on would cut across the face, where a head
# fills a small frame as wide as shoulders fill a large one. A quarter of a
# standing figure is about where the neck meets the shoulders.
MIN_BUST_SHARE = 0.25

# Bust heights, as a share of the creature's height from its crown, for the
# shapes the width search cannot tell apart (those wider than tall; anything
# upright is sized on its head instead). A robe widens all the way to the
# hem, so no target is met above the floor;
# a spider's legs are wider than any crop, so every target is met at once.
# Either way the three variants would be the same picture.
#
# The template's busts put the head in the top third of the frame and end at
# the chest, so a frame is about three heads tall. A head is a sixth to an
# eighth of a standing figure (WoW models run large-headed), so three heads is
# 0.4-0.5 of it: medium takes the lower end and tight cuts at the shoulders,
# just above the floor.
#
# Loose is not a bust here but the whole creature. These are the shapes the
# head finder is likeliest to misread -- a spider's crown is its highest knee,
# so every bust of it is legs -- and a whole-body frame is right whatever was
# taken for the head.
BUST_SHARE = {"tight": 0.3, "medium": 0.4}

# Two searched variants closer than this share of the looser one's height are
# one picture, and the bust heights are used instead.
DISTINCT_SHARE = 0.05


def _solid(alpha):
    """Mask (255 where set) of the creature, by the same alpha the standard uses."""
    return alpha.point(lambda v: 255 if v > STANDARD_SOLID else 0)


# The solid run head_top asks for, as a share of the creature's height. Sized to
# the head, not the shot: a slim humanoid in a 3840-wide shot is about 345 tall
# with a head 28-37 across (Katerina the Cleaner, The Questioner) against 45-50
# for a dwarf (Overseer Wrex), so a run of 1% of the shot's width -- 38 -- skipped
# the slim heads and framed the shoulders. 4% asks 14 there, which those crowns
# reach within four rows, while a horn or spear tip is a few pixels across.
HEAD_RUN_SHARE = 0.04
HEAD_RUN_FLOOR = 4


def head_top(alpha, min_run=None):
    """The first row with a solid run of at least `min_run` pixels, or None.

    Not simply the topmost solid row: a horn, antenna or spear tip stands above
    the head and would frame the portrait round a sliver. A head is wide on its
    second row already, so asking for a run loses nothing off the crown.
    `min_run` defaults to HEAD_RUN_SHARE of the creature's height.
    """
    solid = _solid(alpha)
    box = solid.getbbox()
    if not box:
        return None
    if min_run is None:
        min_run = max(HEAD_RUN_FLOOR, int(HEAD_RUN_SHARE * (box[3] - box[1])))
    band = solid.crop(box)
    width = band.width
    data = band.tobytes()
    run = b"\xff" * min_run
    for row in range(band.height):
        if data.find(run, row * width, (row + 1) * width) >= 0:
            return box[1] + row
    return None


# What trails behind a bust, as a share of the frame's height: a column with
# less of the creature in it than this, and clear of the bottom edge, is tail
# and not body. The Shaper's Terrace raptors' tails are a tenth to a fifth of
# the frame deep and the chest in front of them a half; 0.2 and 0.3 trim the
# same columns.
TRAIL_SHARE = 0.25

# A creature is side on, with a tail to leave out of its width, when one end of
# what the frame shows trails further than the other by this share of it. The
# raptors' tails are a third of their length and their snouts trail nothing.
# Facing the camera the two ends match -- a spider's legs trail as far on
# either side -- or neither is long: the tip of Twilight Commander Zarmok's
# shoulder plate is a fiftieth of him.
TAIL_SHARE = 0.15


def _row_widths(solid, box):
    """{shot row: first-to-last solid width} for each row of `box`."""
    band = solid.crop(box)
    width = band.width
    data = band.tobytes()
    widths = {}
    for row in range(band.height):
        start, end = row * width, (row + 1) * width
        first = data.find(b"\xff", start, end)
        if first >= 0:
            widths[box[1] + row] = data.rfind(b"\xff", start, end) - first + 1
    return widths


def bust_width_max(variant):
    """BUST_WIDTH_MAX scaled to `variant`'s head size, in columns of the 128."""
    return BUST_WIDTH_MAX * HEAD_ROWS[variant] / HEAD_ROWS["medium"]


def framed_on_head(alpha):
    """True when the bust is sized by the head: the creature, from head_top
    down, is taller than it is wide. A beast side on, a spider or a robe that
    spreads to the hem is not, and is sized by its width instead."""
    box = _solid(alpha).getbbox()
    top = head_top(alpha) if box else None
    return top is not None and box[3] - top > box[2] - box[0]


def bust_crop(alpha, variant):
    """(x0, y0, x1, y1) of the 2:1 bust in shot pixels, or None for no creature.

    The crop's top sits TOP_TARGET above the head (scaled to the crop). For an
    upright creature (framed_on_head) its height puts a head of HEAD_SHARE of
    the creature's height at HEAD_ROWS[variant] of the 64, made taller where
    that would draw the bust wider than bust_width_max. Otherwise the height
    is searched so the creature's width on its bottom row, scaled to 128, lands
    nearest WIDTH_TARGET[variant], and then made taller where that would draw
    the bust wider than bust_width_max too -- for a creature side on, the bust
    without its tail. The box may run past the shot; the renderer pads that
    with clear pixels.

    The search runs from the crop that takes in the whole creature downwards
    and stops at the first height that reaches the width. Searching every height
    for the nearest would find a second answer on most creatures: a crop cut
    across the face, where a head fills the frame as wide as shoulders do. The
    first one reached from below is the chest, or for a creature wider than it
    is tall -- a beast side on, a spider -- the legs, which is the template's
    own framing of those. Nor does it go below MIN_BUST_SHARE of the creature.

    When a target is out of reach, or two variants land on the same crop, tight
    and medium take BUST_SHARE of the creature's height instead and loose takes
    the whole creature, so the three candidates are always three different
    pictures.
    """
    solid = _solid(alpha)
    box = solid.getbbox()
    if not box:
        return None
    top = head_top(alpha)
    if top is None:
        # specks and threads only: nothing a portrait could be framed on
        return None
    widths = _row_widths(solid, box)
    height = box[3] - top

    def crop_top(h):
        return top - int(round(TOP_TARGET * h / float(HEIGHT)))

    # Tall enough that the bottom row clears the creature's feet.
    tallest = int(height * HEIGHT / float(HEIGHT - TOP_TARGET)) + 2

    def search(target):
        """(crop height, whether the target width was reached)."""
        best = None
        for h in range(tallest, max(2, int(height * MIN_BUST_SHARE)) - 1, -1):
            scaled = widths.get(crop_top(h) + h - 1, 0) * WIDTH / (2.0 * h)
            if best is None or abs(scaled - target) < best[0]:
                best = (abs(scaled - target), h)
            if scaled >= target:
                return best[1], True
        return best[1], False

    if framed_on_head(alpha):
        found, distinct = None, False
    else:
        found = [search(WIDTH_TARGET[v]) for v in VARIANTS]
        distinct = all(reached for _, reached in found) and all(
            tighter < looser * (1 - DISTINCT_SHARE)
            for (tighter, _), (looser, _) in zip(found, found[1:]))
    def band(h):
        """The bbox of what a crop `h` tall shows of the creature."""
        y0 = crop_top(h)
        return solid.crop((0, max(0, y0), solid.width, min(solid.height, y0 + h))).getbbox()

    # The creature column by column, for bust(): column x of the box is
    # columns[x * deep:(x + 1) * deep], top to bottom.
    columns = solid.crop(box).transpose(Image.TRANSPOSE).tobytes()
    deep = box[3] - box[1]

    def bust(h):
        """(first column, past the last) of what a crop `h` tall shows of the
        creature, without the tail of one seen side on.

        The head is taken to be at the end that does not trail (TRAIL_SHARE,
        TAIL_SHARE), so nothing here looks for a head. That is wrong for a
        creature that is thin for a long way in front and bulky behind -- a
        long neck or snout held level, a spear carried forwards -- whose front
        is then the part left out of the width and run off the frame.
        """
        y0 = crop_top(h)
        rows = (max(0, y0 - box[1]), min(deep, y0 + h - box[1]))

        def depth(x):
            return columns.count(b"\xff", x * deep + rows[0], x * deep + rows[1])

        def trails(x):
            # Thin, clear of the bottom edge, and one piece: a tail is a
            # single stroke, where a spider's legs cross each column twice
            # or more and are not to be told from the rest of the spider.
            column = columns[x * deep + rows[0]:x * deep + rows[1]]
            return (depth(x) < TRAIL_SHARE * h and column[-1] != 255
                    and column.count(b"\x00\xff") + (column[0] == 255) == 1)

        first, last = 0, box[2] - box[0] - 1
        while first < last and not depth(first):
            first += 1
        while last > first and not depth(last):
            last -= 1
        left = right = 0
        while first + left < last and trails(first + left):
            left += 1
        while last - right > first and trails(last - right):
            right += 1
        tail = TAIL_SHARE * (last - first + 1)
        if left - right >= tail:
            first += left
        elif right - left >= tail:
            last -= right
        return box[0] + first, box[0] + last + 1

    if found is None:
        h = max(2, int(round(HEAD_SHARE * height * HEIGHT / HEAD_ROWS[variant])))
        # Taller, and so smaller, until the bust is no wider than the template's.
        limit = bust_width_max(variant)
        while True:
            shown = band(h)
            if (shown[2] - shown[0]) * WIDTH / (2.0 * h) <= limit:
                break
            h += 1
    elif distinct:
        h = found[VARIANTS.index(variant)][0]
    elif variant == "loose":
        h = tallest
    else:
        h = max(2, int(round(height * BUST_SHARE[variant])))
    # Centred on what is in the frame, not on the whole creature: a tail or an
    # outstretched arm below the cut should not pull the bust sideways.
    shown = band(h)[0::2]
    if found is not None and (shown[1] - shown[0]) * WIDTH / (2.0 * h) > bust_width_max(variant):
        # Wider than the template's busts, as an upright one is not allowed to
        # be: taller, and so smaller, until the bust fits -- for a creature
        # side on, the bust without its tail, which is left to run off behind
        # it. Where nothing short of the whole creature fits (a robe's hem, a
        # spider's legs) the crop stands, or every variant would be that one.
        limit = bust_width_max(variant)
        for fitted in range(h, tallest):
            fits = bust(fitted)
            if (fits[1] - fits[0]) * WIDTH / (2.0 * fitted) <= limit:
                h, shown = fitted, fits
                break
    y0 = crop_top(h)
    middle = (shown[0] + shown[1]) / 2.0
    x0 = int(round(middle - CENTRE_TARGET * 2 * h / float(WIDTH)))
    return (x0, y0, x0 + 2 * h, y0 + h)


def touches_edge(alpha):
    """True when the creature runs off the shot, so the frame may have cut it."""
    box = _solid(alpha).getbbox()
    return bool(box) and (box[0] == 0 or box[1] == 0
                          or box[2] == alpha.width or box[3] == alpha.height)


# A straight solid run along the creature's top, left or right side at least
# this share of the shot's shorter side means the studio's model frame cut it.
# The frame is a square well inside a full-screen shot, so a creature too big
# for it is sliced along a perfectly straight line that touches_edge cannot see.
# A rendered model's own outline is never straight for long -- a round crown
# meets its top row in a few pixels -- while a cut runs the creature's full
# width there: a head sliced at the frame is tens of pixels across even at 1080
# lines. Synthetic boxes are straight, so the test figure's square chest does
# read as clipped left and right; that is the shape being tested for.
CLIP_SHARE = 0.05


def clipped_sides(alpha):
    """[side] of "top", "left", "right" where the creature is cut off straight.

    A side at the shot's own edge is left out: touches_edge already says so.
    """
    solid = _solid(alpha)
    box = solid.getbbox()
    if not box:
        return []
    x0, y0, x1, y1 = box
    min_run = max(2, int(CLIP_SHARE * min(alpha.size)))
    sides = (("top", y0 > 0, (x0, y0, x1, y0 + 1)),
             ("left", x0 > 0, (x0, y0, x0 + 1, y1)),
             ("right", x1 < alpha.width, (x1 - 1, y0, x1, y1)))
    return [side for side, inside, strip in sides
            if inside and b"\xff" * min_run in solid.crop(strip).tobytes()]


def render_candidate(rgba, crop):
    """The 128x64 portrait `crop` frames, with the drop shadow it ships with.

    Pillow pads a crop past the image with zeros, which on RGBA is clear, so a
    creature at the edge of the shot is framed as if the shot went on, empty.
    """
    im = rgba.convert("RGBA").crop(crop).resize((WIDTH, HEIGHT), Image.LANCZOS)
    return add_shadow(im)


def candidates(rgba):
    """{variant: 128x64 portrait} for each of VARIANTS; {} when there is no creature."""
    alpha = rgba.getchannel("A")
    out = {}
    for variant in VARIANTS:
        crop = bust_crop(alpha, variant)
        if crop is None:
            return {}
        out[variant] = render_candidate(rgba, crop)
    return out


# Framing a cut like a retail portrait.
#
# Forever mostly reuses creature models that retail already drew a journal
# portrait of -- Plunder is the model of retail's Ancient Stone Keeper -- and
# that portrait is the framing to copy: where the crown sits, where the middle
# sits, and how much of the creature the bottom edge leaves in. Retail's
# portraits carry no shadow, so they are measured as they are and the shadow
# goes on afterwards, as for any other cut.

# A guide's bottom this close to the edge is a cut, not feet: retail's own
# portraits stop a row or two short, which is why the standard's "bottom" is 62.
CUT_SLACK = 2

# The scales like_crop tries, as steps of this share of the crop's height; the
# best is then refined in steps a tenth the size. 2% of a 64-row frame is about
# a row, which is all the precision there is to want.
LIKE_STEP = 0.02

# The smallest crop like_crop tries, as a share of the one that cuts at the
# feet: at a tenth the creature's head alone overfills the frame.
LIKE_MIN_SHARE = 0.1

# How many columns wider than the guide a framing may draw the creature. The
# overlap alone is fooled by a pose: Plunder holds his arms out where retail's
# Ancient Stone Keeper (the same model) hangs them, and the best overlap was a
# crop of his face, arms spanning the whole frame as the Keeper's shoulders
# span retail's. Asking for no more width than retail drew rules those out.
LIKE_WIDTH_SLACK = 2


def _mass_x(solid, box):
    """The solid pixels' mean column within `box`, in `solid`'s own columns."""
    band = solid.crop(box)
    columns = list(pixels(band.resize((band.width, 1), Image.BOX)))
    total = float(sum(columns))
    if not total:
        return (box[0] + box[2]) / 2.0
    return box[0] + sum((x + 0.5) * v for x, v in enumerate(columns)) / total


def guide_metrics(im):
    """What defines a portrait's framing, or None when there is nothing in it.

    `measure`'s numbers (top, bottom, left, width, centre_x, coverage) and:

    - `right`, the bbox's right edge;
    - `crown`, head_top's crown: the first row wide enough to be a head, so a
      horn or an ear tip does not set the frame;
    - `mass_x`, the mean column of the solid pixels: the middle a weapon or
      an outstretched arm does not drag sideways, as it does the bbox's;
    - `cut`, whether the bottom edge cuts the creature (a bust) rather than
      it standing clear of it (a whole body);
    - `crown_to_cut`, the rows from the crown to the bottom edge for a bust,
      None for a whole body; `body_rows`, crown to the bottom of the creature.
    """
    alpha = im.getchannel("A")
    solid = _solid(alpha)
    box = solid.getbbox()
    if not box:
        return None
    m = measure(im)
    crown = head_top(alpha)
    crown = box[1] if crown is None else crown
    cut = box[3] >= im.height - CUT_SLACK
    m.update(right=box[2], crown=crown, mass_x=_mass_x(solid, box), cut=cut,
             crown_to_cut=im.height - crown if cut else None,
             body_rows=box[3] - crown)
    return m


def like_crop(alpha, guide):
    """(x0, y0, x1, y1) of the 2:1 crop of a shot framing the creature as the
    128x64 `guide` frames its own, or None if either is empty.

    The crown always lands on the guide's crown row and the middle (mass_x) on
    the guide's. The scale is what has to be found: a bust is cut off by the
    bottom edge, so the guide alone does not say how much of the creature its
    `crown_to_cut` rows are. Each scale from a crop cut at the creature's feet
    down to LIKE_MIN_SHARE of that is tried, and the one whose silhouette
    overlaps the guide's most (intersection over union, solid pixels) wins,
    among those drawing it no wider than the guide (LIKE_WIDTH_SLACK); only if
    none is that narrow is every scale in the running. For the same model in
    the same pose that is the guide's own framing.

    The trade-off, when the proportions differ -- another pose, arms out where
    retail's hang, a bigger weapon: crown and middle still match exactly, but
    no scale matches everywhere. The width rule then decides: a creature
    spread wider than retail's comes out smaller than retail's (cut lower down
    the body), and the overlap settles the rest. A guide that stands clear
    of the bottom edge is matched without a search: crown to feet takes the
    guide's crown-to-bottom rows.

    A guide of another size is resized to 128x64 first, so long as it is 2:1;
    one that is not is refused rather than measured as if it were.
    """
    if guide.size != (WIDTH, HEIGHT):
        if guide.width != 2 * guide.height:
            sys.exit("the guide is %dx%d, not 2:1 like a 128x64 portrait -- "
                     "frame by a retail journal portrait" % guide.size)
        guide = guide.convert("RGBA").resize((WIDTH, HEIGHT), Image.LANCZOS)
    g = guide_metrics(guide)
    solid = _solid(alpha)
    box = solid.getbbox()
    if g is None or not box:
        return None
    top = head_top(alpha)
    top = box[1] if top is None else top
    height = box[3] - top
    guide_solid = _solid(guide.getchannel("A")).resize((WIDTH, HEIGHT))

    def frame(h):
        h = max(2, int(round(h)))
        y0 = int(round(top - g["crown"] * h / float(HEIGHT)))
        band = solid.crop((0, max(0, y0), solid.width,
                           min(solid.height, y0 + h))).getbbox()
        if band:
            middle = _mass_x(solid, (band[0], max(0, y0) + band[1],
                                     band[2], max(0, y0) + band[3]))
        else:
            middle = (box[0] + box[2]) / 2.0
        # 2h shot pixels across 128 columns: h/64 of them to a column.
        x0 = int(round(middle - g["mass_x"] * h / float(HEIGHT)))
        return (x0, y0, x0 + 2 * h, y0 + h)

    if not g["cut"]:
        return frame(height * HEIGHT / float(max(1, g["body_rows"])))

    def overlap(crop):
        """(intersection over union with the guide, whether no wider than it)."""
        shown = _solid(alpha.crop(crop).resize((WIDTH, HEIGHT), Image.BILINEAR))
        both = ImageChops.multiply(shown, guide_solid).histogram()[255]
        either = ImageChops.lighter(shown, guide_solid).histogram()[255]
        box = shown.getbbox()
        narrow = bool(box) and box[2] - box[0] <= g["width"] + LIKE_WIDTH_SLACK
        return (both / float(either) if either else 0.0), narrow

    def best(heights):
        scored = [overlap(frame(h)) + (h,) for h in heights]
        fits = [s for s in scored if s[1]] or scored
        return max((iou, -h, h) for iou, _, h in fits)[2]

    longest = height * HEIGHT / float(g["crown_to_cut"])
    heights, h = [], longest
    while h >= max(2, longest * LIKE_MIN_SHARE):
        heights.append(h)
        h *= 1 - LIKE_STEP
    found = best(heights)
    fine = LIKE_STEP / 10
    found = best([found * (1 + fine * k) for k in range(-10, 11)])
    return frame(found)


# Which retail portrait guides which boss: data/PortraitGuides.lua, written by
# tools/gen_portrait_guides.py and read by the studio's guide overlay too.
#   PortraitGuides = {
#       [3494] = { file = 607538, boss = "Ancient Stone Keeper",
#                  name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, ...
#   }
GUIDES_PATH = os.path.join(AG_ROOT, "data", "PortraitGuides.lua")

# The guide's portrait is looked for under its `name` in these formats: the
# NAS copy of retail's art is BLP, and a PNG made from one with blp2png works.
GUIDE_FORMATS = (".blp", ".png")


def read_lua_table(path, name):
    """The table a data file assigns to the global `name`, or None.

    Read with the SavedVariables tokenizer, no Lua run: the table is all
    literals. None when there is no file -- it is generated, and a branch can
    predate it -- or no such table in it.
    """
    if not os.path.exists(path):
        return None
    text = read_text(path)
    start = re.search(r"^%s\s*=" % re.escape(name), text, re.M)
    if not start:
        return None
    end = re.search(r"^\}", text[start.end():], re.M)
    body = text[start.end():start.end() + end.end()] if end else text[start.end():]
    try:
        table, _ = parse_lua_value(tokenize_lua(body), 0)
    except (IndexError, ValueError, TypeError, KeyError):
        sys.exit("cannot read %s from %s -- regenerate it with "
                 "tools/gen_portrait_guides.py" % (name, path))
    return table


def read_portrait_guides(path=GUIDES_PATH):
    """{encounterID: {file, boss, name, match}} from data/PortraitGuides.lua;
    {} when there is none."""
    guides = read_lua_table(path, "PortraitGuides")
    return guides if isinstance(guides, dict) else {}


# Every retail portrait a guide can be picked from in game: data/PortraitGuideCatalog.lua,
# written by tools/gen_portrait_guides.py --catalog. The studio stores a pick as
# SavedVariables.PortraitGuidePicks[encounterID] = file id.
CATALOG_PATH = os.path.join(AG_ROOT, "data", "PortraitGuideCatalog.lua")

# What a pick is recorded as in a guide's `match`: the maintainer chose it, so
# its like candidate is trusted (LIKE_TRUSTED) whatever model it shows.
PICK_MATCH = "pick"


def read_portrait_catalog(path=CATALOG_PATH):
    """{file id: {file, name, boss}} from the catalog; {} when there is none."""
    entries = read_lua_table(path, "PortraitGuideCatalog")
    if isinstance(entries, dict):
        entries = list(entries.values())
    return {e["file"]: e for e in entries or [] if isinstance(e, dict) and "file" in e}


def find_guide_image(folder, guide):
    """The path of `guide`'s portrait in `folder`, matched on its `name` in any
    case, or None."""
    wanted = {(guide["name"] + ext).lower() for ext in GUIDE_FORMATS}
    for name in sorted(os.listdir(folder)):
        if name.lower() in wanted:
            return os.path.join(folder, name)
    return None


# Picking, the contact sheet and wiring.
#
# Nothing is wired that has not been on the sheet first. `run_auto` cuts the
# candidates and writes the sheet and a manifest of what it drew; `wire_from_manifest`
# does not shoot, key or crop anything, it copies exactly the files the manifest
# lists, and refuses if one has changed since -- so what reaches images/ is what
# the maintainer looked at.

# The candidate framed like a boss's retail guide, when it has one, and the
# sheet cell that shows the guide itself beside it (never a candidate).
LIKE = "like"
RETAIL = "retail"

# The order a pick is tried in: retail's own framing of the same model when
# there is a guide, then the medium bust, the template's own framing; a
# tighter one is the next-best likeness, and the whole creature is last.
PICK_ORDER = (LIKE, "medium", "tight", "loose")

# The guide matches the like candidate is picked first for: the same creature,
# or at least the same boss by name. A guide matched only by race body or
# creature family frames another creature, so its like candidate is still on
# the sheet but comes after the usual order.
LIKE_TRUSTED = ("display", "skin", "model", "name", PICK_MATCH)


def like_trusted(guide):
    """Whether `guide`'s like candidate may be picked ahead of the others."""
    return bool(guide) and guide.get("match") in LIKE_TRUSTED

# The sheet: one row per boss, three candidates at 3x so the edges can be judged.
SHEET_BACKGROUND = (40, 34, 28)
SHEET_GOLD = (255, 209, 0)
SHEET_RED = (255, 90, 80)
SHEET_AMBER = (255, 170, 60)
SHEET_TEXT = (230, 224, 214)
SHEET_SCALE = 3
SHEET_GAP = 12
SHEET_TITLE = 22
# Two lines under each candidate: its name and failed rules, then its warnings.
SHEET_LINE = 18
SHEET_LABEL = 22 + SHEET_LINE


def choose(results, override, like_first=True):
    """The variant to wire, or None when none is good enough.

    `results` maps variant to the names of the standard's rules it fails. An
    override wins even over a failing candidate -- the maintainer has looked --
    and "none" says no candidate is good enough. Without `like_first` the like
    candidate is tried last (see LIKE_TRUSTED).
    """
    if override == "none":
        return None
    if override:
        return override
    order = PICK_ORDER if like_first else (
        tuple(v for v in PICK_ORDER if v != LIKE) + (LIKE,))
    for variant in order:
        if variant in results and not results[variant]:
            return variant
    return None


def file_sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def sheet_font():
    # Pillow before 10.1 has no sized default font; its bitmap one is still legible.
    try:
        return ImageFont.load_default(size=15)
    except TypeError:
        return ImageFont.load_default()


def draw_sheet(rows, path):
    """Write the contact sheet for `rows`,
    [(title, pick, [(variant, image, failed, warnings[, label])])].

    Failed rules are in red beside the variant's name, and warnings -- a flat
    top that may be a cut -- in amber on the line below, so a candidate the
    pick passed still shows what was doubtful about it. `label`, when given,
    is drawn in place of the variant's name: the like candidate and the retail
    portrait beside it are labelled with the retail boss.
    """
    cell_w, cell_h = WIDTH * SHEET_SCALE, HEIGHT * SHEET_SCALE
    row_h = SHEET_TITLE + cell_h + SHEET_LABEL + SHEET_GAP
    columns = max([len(VARIANTS)] + [len(shown) for _, _, shown in rows])
    width = columns * (cell_w + SHEET_GAP) + SHEET_GAP
    sheet = Image.new("RGB", (width, SHEET_GAP + row_h * max(1, len(rows))),
                      SHEET_BACKGROUND)
    draw = ImageDraw.Draw(sheet)
    font = sheet_font()
    for n, (title, pick, shown) in enumerate(rows):
        top = SHEET_GAP + n * row_h
        draw.text((SHEET_GAP, top), title, fill=SHEET_TEXT, font=font)
        for i, cell in enumerate(shown):
            variant, im, failed, warnings = cell[:4]
            label = cell[4] if len(cell) > 4 else variant
            left = SHEET_GAP + i * (cell_w + SHEET_GAP)
            y = top + SHEET_TITLE
            big = im.resize((cell_w, cell_h), Image.NEAREST)
            sheet.paste(big, (left, y), big)
            if variant == pick:
                draw.rectangle((left - 2, y - 2, left + cell_w + 1, y + cell_h + 1),
                               outline=SHEET_GOLD, width=3)
            draw.text((left, y + cell_h + 4), label, fill=SHEET_TEXT, font=font)
            if failed:
                after = max(70, int(draw.textlength(label, font=font)) + 12)
                draw.text((left + after, y + cell_h + 4), ", ".join(failed),
                          fill=SHEET_RED, font=font)
            if warnings:
                draw.text((left + 70, y + cell_h + 4 + SHEET_LINE),
                          "warn: " + ", ".join(warnings), fill=SHEET_AMBER, font=font)
    sheet.save(path)


def run_auto(shots_dir, sv_path, picks, work_dir, guides_dir=None,
             guides_path=GUIDES_PATH, catalog_path=CATALOG_PATH):
    """Cut candidates for every shot boss; write the sheet and manifest, return the sheet.

    `picks` maps a boss name to a variant or "none", overriding `choose`.
    With `guides_dir`, a folder of retail portraits, a boss with an entry in
    `guides_path` (data/PortraitGuides.lua) also gets a LIKE candidate framed
    by like_crop on its guide, and the guide is drawn beside the candidates.
    A portrait picked in game (PortraitGuidePicks in `sv_path`, a catalog file
    id per encounter) replaces the generated guide for that boss and counts as
    trusted; one the catalog does not know is reported and the generated guide
    stands.
    """
    guides = read_portrait_guides(guides_path) if guides_dir else {}
    guide_picks = read_portrait_guide_picks(sv_path) if guides_dir else {}
    catalog = read_portrait_catalog(catalog_path) if guide_picks else {}
    unknown_picks = {}
    for encounter_id, file_id in guide_picks.items():
        if file_id in catalog:
            guides[encounter_id] = {"file": file_id, "boss": catalog[file_id]["boss"],
                                    "name": catalog[file_id]["name"], "match": PICK_MATCH}
        else:
            unknown_picks[encounter_id] = file_id
    records = read_portrait_shots(sv_path)
    files = glob.glob(os.path.join(shots_dir, "*"))
    try:
        pairs = pair_shots(records, files)
    except ShotMismatch as err:
        lines = [str(err)]
        lines += ["    logged, no screenshot: %s (%s)" % (r["boss"], r["backdrop"])
                  for r in err.unmatched_records]
        lines += ["    screenshot, not logged: %s" % os.path.basename(f)
                  for f in err.unmatched_files]
        sys.exit("\n".join(lines))
    if not records:
        sys.exit("no PortraitShots in %s -- run Shoot all, then /reload or log out "
                 "so the log reaches disk, and copy this file again" % sv_path)
    if not pairs:
        # Not an empty run: the log says shots were taken, and none has a file.
        # A wrong folder, or a client that stamps or names screenshots other
        # than expected, looks exactly like this, so show what each side holds.
        named = [f for f in files if screenshot_stamp(f)]
        logged = sorted((r["stamp"] for r in records), key=stamp_seconds)
        found = sorted((screenshot_stamp(f) for f in named), key=stamp_seconds)
        sys.exit("none of the %d logged shot(s) has a screenshot stamped within %d "
                 "s of it in %s\n    newest logged: %s\n    newest screenshots: %s "
                 "(%d screenshot file(s) named WoWScrnShot_*)"
                 % (len(records), STAMP_SLACK, shots_dir,
                    ", ".join(logged[-NEWEST_SHOWN:]),
                    ", ".join(found[-NEWEST_SHOWN:]) or "none", len(named)))

    bosses = {}
    for record, path in pairs:
        group = bosses.setdefault((record["encounterID"], record["boss"]),
                                  {"instance": record["instance"]})
        group[record["backdrop"]] = path

    # A boss whose shots all failed has no file to pair, but the sheet should
    # still say so. Only failures near this run count: the log keeps old ones.
    if pairs:
        stamps = [stamp_seconds(r["stamp"]) for r, _ in pairs]
        for record in records:
            if (not record["ok"]
                    and min(stamps) - RUN_GAP <= stamp_seconds(record["stamp"])
                    <= max(stamps) + RUN_GAP):
                bosses.setdefault((record["encounterID"], record["boss"]),
                                  {"instance": record["instance"]})

    # Each boss is wired to images/UIEJBoss<key>.png, so two bosses sharing a
    # key -- one name in two instances -- would overwrite each other's art.
    owners = {}
    for encounter_id, boss in bosses:
        owners.setdefault(art_key(boss), []).append((encounter_id, boss))
    shared = ["UIEJBoss%s.png: %s" % (key, ", ".join(
        "%s (encounter %d)" % (boss, eid) for eid, boss in sorted(both)))
        for key, both in sorted(owners.items()) if len(both) > 1]
    if shared:
        sys.exit("two shot bosses would be wired to the same portrait file, each "
                 "overwriting the other's art:\n    %s\nClear the log with "
                 "/run AGC_PortraitShotsClear() so a run covers one dungeon, and "
                 "build the other by hand under a name of its own."
                 % "\n    ".join(shared))

    forced = {}
    for name, variant in picks.items():
        hit = [b for b in bosses if normalise(b[1]) == normalise(name)]
        if not hit:
            sys.exit("--pick names %s, which is not among the shot bosses: %s"
                     % (name, ", ".join(sorted(boss for _, boss in bosses))))
        if variant != "none" and variant not in VARIANTS + (LIKE,):
            sys.exit("--pick %s=%s: the variant is tight, medium, loose, %s or none"
                     % (name, variant, LIKE))
        for b in hit:
            forced[b] = variant

    os.makedirs(work_dir, exist_ok=True)
    entries, rows = [], []
    for (encounter_id, boss), group in bosses.items():
        plates = [open_any(group[b]) if b in group else None
                  for b in ("magenta", "green")]
        key = art_key(boss)
        results, info, shown = {}, {}, []
        if plates == [None, None]:
            rgba, note = None, "shot failed"
        else:
            rgba, note = matte(*plates)
        on_head = bool(rgba) and framed_on_head(rgba.getchannel("A"))
        cut = candidates(rgba) if rgba else {}
        guide, guide_im, labels = guides.get(encounter_id), None, {}
        if guide:
            found = find_guide_image(guides_dir, guide)
            guide = dict(guide, image=os.path.basename(found) if found else None)
            if found:
                guide_im = open_any(found)
                crop = like_crop(rgba.getchannel("A"), guide_im) if cut else None
                if crop:
                    cut[LIKE] = render_candidate(rgba, crop)
                    labels[LIKE] = "like %s" % guide["boss"]
        for variant, im in cut.items():
            file = "%s-%d-%s.png" % (key, encounter_id, variant)
            im.save(os.path.join(work_dir, file))
            failures, warned = judge(measure(im), on_head)
            failed = [rule for rule, _ in failures]
            warnings = [rule for rule, _ in warned]
            results[variant] = failed
            info[variant] = {
                "file": file, "sha256": file_sha256(os.path.join(work_dir, file)),
                "failed": failed, "warnings": warnings}
            shown.append((variant, im, failed, warnings)
                         + ((labels[variant],) if variant in labels else ()))
        if guide_im is not None:
            shown.append((RETAIL, guide_im, [], [], "retail %s (%s)" % (
                guide["boss"], guide["match"])))
        override = forced.get((encounter_id, boss))
        if override not in (None, "none") and override not in info:
            sys.exit("--pick %s=%s: %s" % (boss, override, (
                "available: %s" % ", ".join(info) if info else
                "no candidates for this boss (%s), only none is possible" % note)))
        pick = choose(results, override, like_trusted(guide))
        edge = bool(info) and touches_edge(rgba.getchannel("A"))
        clipped = clipped_sides(rgba.getchannel("A")) if info else []
        entries.append({"boss": boss, "instance": group["instance"],
                        "encounterID": encounter_id, "key": key, "pick": pick,
                        "forced": (encounter_id, boss) in forced,
                        "framed_on_head": on_head,
                        "matte": note, "touches_edge": edge, "clipped": clipped,
                        "guide": guide, "candidates": info})
        # A plain hyphen: Pillow's default font draws an em dash as a box.
        if rgba is None:
            title = "%s (%s) - needs the studio (shot failed)" % (boss, group["instance"])
        else:
            title = "%s (%s) - %s%s%s%s" % (
                boss, group["instance"], note, ", touches edge" if edge else "",
                ", clipped (%s)" % ", ".join(clipped) if clipped else "",
                ", needs the studio" if pick is None else "")
        if guide and not guide["image"]:
            title += ", guide %s not in %s" % (guide["name"], guides_dir)
        if encounter_id in unknown_picks:
            title += ", pick %d not in the catalog" % unknown_picks[encounter_id]
        rows.append((title, pick, shown))

    sheet = os.path.join(work_dir, "sheet.png")
    draw_sheet(rows, sheet)
    with open(os.path.join(work_dir, "manifest.json"), "w", encoding="utf-8") as fh:
        json.dump({"bosses": entries}, fh, indent=2)
    return sheet


def find_encounter(data_root, boss, encounter_id):
    """(path, body) of the encounter named `boss` carrying `encounter_id`, or None."""
    for path in sorted(glob.glob(os.path.join(data_root, "*", "*", "*.lua"))):
        for match in ENCOUNTER_RE.finditer(read_text(path)):
            found = re.search(r"^\t\tencounterID = (\d+),", match.group(2), re.M)
            if match.group(1) == boss and found and int(found.group(1)) == encounter_id:
                return path, match.group(2)
    return None


def passes_already(body, images_dir, picks, encounter_id):
    """"passes" when the encounter's current portrait file meets the standard,
    "accepted" when it is a pick recorded for this encounter, else None."""
    current = re.search(r"^\t\tportrait = I\.(UIEJBoss\w+),", body, re.M)
    if not current:
        return None
    path = os.path.join(images_dir, current.group(1) + ".png")
    if not os.path.exists(path):
        return None
    if recorded_pick(path, picks, encounter_id):
        return "accepted"
    return None if against_standard(measure(open_any(path))) else "passes"


def wire_from_manifest(work_dir, data_root, images_dir, picks_path=PICKS_PATH):
    """Wire what the latest sheet showed; returns a line per boss saying what happened.

    Nothing is written unless every candidate file still matches the hash the
    manifest recorded, so a file edited, replaced or regenerated since the
    sheet was drawn is caught before any of it reaches images/.
    """
    manifest_path = os.path.join(work_dir, "manifest.json")
    if not os.path.exists(manifest_path):
        sys.exit("no manifest in %s -- run auto first, without --wire" % work_dir)
    with open(manifest_path, encoding="utf-8") as fh:
        manifest = json.load(fh)

    for entry in manifest["bosses"]:
        for info in entry["candidates"].values():
            path = os.path.join(work_dir, info["file"])
            if not os.path.exists(path) or file_sha256(path) != info["sha256"]:
                sys.exit("%s has changed since the sheet was drawn -- run auto "
                         "again and look at the new sheet before wiring" % info["file"])

    # Every boss is checked before the first is written, so a refusal never
    # leaves a run half wired: (line, None) for a boss left alone, otherwise
    # (line, (source, target, data path, boss, key)) for one to write.
    picks = load_picks(picks_path)
    plan, problems = [], []
    for entry in manifest["bosses"]:
        boss, key, pick = entry["boss"], entry["key"], entry["pick"]
        forced = entry.get("forced", False)
        if pick is None:
            plan.append(("%s: needs the studio, left alone" % boss, None))
            continue
        if pick not in entry["candidates"]:
            problems.append("%s: picked %s, which has no candidate" % (boss, pick))
            continue
        found = find_encounter(data_root, boss, entry["encounterID"])
        if not found:
            problems.append("%s: no encounter with id %d in the data files"
                            % (boss, entry["encounterID"]))
            continue
        path, body = found
        standing = None if forced else passes_already(
            body, images_dir, picks, entry["encounterID"])
        if standing:
            plan.append(("%s: %s, skipped (name it in --pick to replace it)" % (
                boss, "already passes the standard" if standing == "passes"
                else "already accepted as picked"), None))
            continue
        if not PORTRAIT_RE.search(body):
            problems.append("%s: its data has no portrait line to repoint" % boss)
            continue
        plan.append(("%s -> UIEJBoss%s.png (%s)" % (boss, key, pick), (
            os.path.join(work_dir, entry["candidates"][pick]["file"]),
            os.path.join(images_dir, "UIEJBoss%s.png" % key), path, entry)))
    if problems:
        sys.exit("nothing wired:\n  %s" % "\n  ".join(problems))

    wired = False
    for line, job in plan:
        if job:
            source, target, path, entry = job
            shutil.copyfile(source, target)
            wire(path, entry["boss"], entry["key"])
            # The record says what was accepted, so a re-run leaves it alone
            # and `check` passes it, even where it misses the standard.
            picks = [p for p in picks if (p["key"], p["encounterID"])
                     != (entry["key"], entry["encounterID"])]
            picks.append({"key": entry["key"], "encounterID": entry["encounterID"],
                          "boss": entry["boss"], "variant": entry["pick"],
                          "forced": entry.get("forced", False),
                          "on_head": entry.get("framed_on_head", False),
                          "sha256": file_sha256(target)})
            wired = True
    if wired:
        save_picks(picks, picks_path)
    return [line for line, _ in plan]


def cmd_auto(args):
    picks = {}
    for text in args.pick:
        name, equals, variant = text.rpartition("=")
        if not equals or not name:
            sys.exit("--pick wants Name=variant, got %s" % text)
        picks[name] = variant
    work = args.work or os.path.join(args.shots, "agc-auto")

    if args.wire:
        if picks:
            sys.exit("re-run without --wire to see the new pick first")
        for line in wire_from_manifest(work, os.path.join(AG_ROOT, "data"),
                                       os.path.join(AG_ROOT, "images")):
            print("  %s" % line)
        print("\ndata files updated; check the result in game or with `check --all`.")
        return

    if args.guides and not os.path.exists(args.guides_file):
        print("  no %s, so no guides: every boss gets the usual three"
              % args.guides_file)
    sheet = run_auto(args.shots, args.sv, picks, work, args.guides, args.guides_file,
                     args.catalog_file)
    with open(os.path.join(work, "manifest.json"), encoding="utf-8") as fh:
        manifest = json.load(fh)
    needs = 0
    for entry in manifest["bosses"]:
        needs += entry["pick"] is None
        print("  %-28s %s" % (entry["boss"], entry["pick"] or "needs the studio"))
    print("\n%d boss%s, %d needing the studio." % (
        len(manifest["bosses"]), "" if len(manifest["bosses"]) == 1 else "es", needs))
    print("sheet: %s" % sheet)
    print("Look at it, re-run with --pick Name=variant|none to change one, then "
          "run again with --wire.")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(required=True)
    b = sub.add_parser("build", help="make images/UIEJBoss<Name>.png")
    b.add_argument("source", help="PNG, JPEG or BLP of the model")
    b.add_argument("name", help="boss name, no spaces, e.g. LynTheIgnored")
    b.add_argument("--crop", metavar="X,Y,W,H",
                   help="keep only this rectangle of the source; the portrait "
                        "studio prints the guide box in this form beside each shot")
    b.add_argument("--tolerance", type=int, default=32,
                   help="how close to the corner colour still counts as background")
    b.add_argument("--height", type=int, default=TARGET_HEIGHT,
                   help="model height in the 64pt canvas (default %d)" % TARGET_HEIGHT)
    b.add_argument("--centre-x", type=int, default=CENTRE_X,
                   help="where the model centres (default %d)" % CENTRE_X)
    b.add_argument("--erode", type=int, default=None,
                   help="source pixels to shave off the edge; raise it if a rim of "
                        "the backdrop's colour survives (default: one output pixel)")
    b.add_argument("--no-shadow", action="store_true",
                   help="skip the drop shadow the shipped portraits all carry")
    b.add_argument("--like", metavar="PORTRAIT",
                   help="a retail UI-EJ-BOSS portrait (BLP or PNG) of the same "
                        "model: frame the cut as it is framed, instead of "
                        "--height and --centre-x")
    b.add_argument("--out", help="write here instead of images/")
    b.add_argument("--dry-run", action="store_true")
    b.set_defaults(func=cmd_build)

    c = sub.add_parser("check", help="measure a finished portrait against the "
                                     "standard; exits 1 if any misses it")
    c.add_argument("portraits", nargs="*", help="images/UIEJBoss<Name>.png")
    c.add_argument("--all", action="store_true",
                   help="check every images/UIEJBoss*.png, one line each")
    c.add_argument("--key", metavar="R,G,B",
                   help="the backdrop it was shot against, so leftovers of it "
                        "can be counted -- 242,0,242 for magenta, 0,242,0 for green")
    c.set_defaults(func=cmd_check)

    w = sub.add_parser("worklist", help="bosses on the placeholder or with no portrait")
    w.add_argument("--names", action="store_true",
                   help="print just the filenames to shoot, one per line")
    w.set_defaults(func=cmd_worklist)

    t = sub.add_parser("batch", help="build every image in a folder at once")
    t.add_argument("folder", help="folder of exports, each named after its boss")
    t.add_argument("--wire", action="store_true",
                   help="also point the data files at the new art")
    t.add_argument("--tolerance", type=int, default=32)
    t.add_argument("--height", type=int, default=TARGET_HEIGHT)
    t.add_argument("--centre-x", type=int, default=CENTRE_X)
    t.add_argument("--erode", type=int, default=None)
    t.add_argument("--no-shadow", action="store_true")
    t.add_argument("--dry-run", action="store_true")
    t.set_defaults(func=cmd_batch)

    a = sub.add_parser("auto", help="pick, contact sheet and wire for a studio "
                                    "'Shoot all' run")
    a.add_argument("shots", help="the Screenshots folder")
    a.add_argument("sv", help="the SavedVariables file, AdventureGuideClassic.lua")
    a.add_argument("--pick", action="append", default=[], metavar="NAME=VARIANT",
                   help="override one boss: tight, medium, loose, like (with "
                        "--guides) or none; "
                        "naming a boss also replaces a portrait that already passes")
    a.add_argument("--work", metavar="DIR",
                   help="where the candidates, sheet and manifest go "
                        "(default <shots>/agc-auto)")
    a.add_argument("--wire", action="store_true",
                   help="wire exactly what the latest sheet showed; no --pick")
    a.add_argument("--guides", metavar="DIR",
                   help="folder of retail UI-EJ-BOSS portraits: a boss with an "
                        "entry in data/PortraitGuides.lua also gets a candidate "
                        "framed like its guide, shown beside the guide")
    a.add_argument("--guides-file", metavar="LUA", default=GUIDES_PATH,
                   help="read the guides from here instead of "
                        "data/PortraitGuides.lua")
    a.add_argument("--catalog-file", metavar="LUA", default=CATALOG_PATH,
                   help="read the picker's catalog from here instead of "
                        "data/PortraitGuideCatalog.lua (needed to honour "
                        "PortraitGuidePicks in the SavedVariables file)")
    a.set_defaults(func=cmd_auto)

    args = ap.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
