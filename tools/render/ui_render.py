#!/usr/bin/env python3
"""WAVE HUNT — UI approximation rasterizer (tools/render/ui_render.py).

Consumes the JSON UI-tree dump produced by tools/harness/ui_dump.luau and
paints one PNG per scene. The tree comes from the REAL game code (real boot
order, real remote payloads, real component factories), so geometry
(UDim2/anchor/rotation/z-order/DisplayOrder), colors, transparency, corner
radii, strokes, gradients, list layouts and text are the actual values the
Roblox client would lay out.

WHAT THIS IS NOT: Roblox raster output. Fonts are metric-compatible
substitutes (Liberation Sans for Gotham, Liberation Mono for RobotoMono,
DejaVu Bold as the heavier display cut), text wrapping/raster effects,
gradient transparency sequences and BillboardGui world layers differ from
the engine. It is a layout/contrast/hierarchy inspection instrument, and
every image it produces is labeled as an approximation.

Usage:
  python3 tools/render/ui_render.py tools/render/output/dump.txt
  python3 tools/render/ui_render.py dump.txt --only hud,shop --audit
Output: tools/render/output/scenes/<scene>.png (+ contact sheets + audit.json)
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

FONTS = {
    # Luau Enum.Font -> approximation file
    "GothamBlack": "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "GothamBold": "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "Gotham": "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "RobotoMono": "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
}
HEAVY_SET = {"GothamBlack"}  # drawn with extra letter-spacing to read heavier

GUI_OBJECTS = {
    "Frame", "TextLabel", "TextButton", "TextBox", "ScrollingFrame",
    "ImageView", "ViewportFrame",
}
NON_LAYOUT = {"UICorner", "UIStroke", "UIScale", "UIListLayout", "UIGridLayout",
              "UIGradient", "UITextSizeConstraint", "UIPadding"}

_font_cache: dict[tuple, ImageFont.FreeTypeFont] = {}


def get_font(name: str, px: float) -> ImageFont.FreeTypeFont:
    px = max(4, int(round(px)))
    key = (name, px)
    if key not in _font_cache:
        path = FONTS.get(name, FONTS["Gotham"])
        _font_cache[key] = ImageFont.truetype(path, px)
    return _font_cache[key]


# scratch surface for measuring text width without a target image
_scratch_img = Image.new("RGB", (4, 4))
_scratch_d = ImageDraw.Draw(_scratch_img)


def text_width(font_name: str, fpx: float, text: str) -> float:
    """Measured rendered width of one line (incl. display tracking)."""
    f = get_font(font_name, fpx)
    track = 1.0 if font_name in HEAVY_SET and fpx >= 18 else 0.0
    return _scratch_d.textlength(text, font=f) + track * max(0, len(text) - 1)


def hex_to_rgb(h: str) -> tuple:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def udim_val(comp, parent_px: float) -> float:
    """UDim [scale, offset] resolved against parent extent in px."""
    if comp is None:
        return 0.0
    return float(comp[0]) * parent_px + float(comp[1])


class Audit:
    def __init__(self):
        self.items = []

    def add(self, scene, path, kind, detail):
        self.items.append({"scene": scene, "path": path, "kind": kind, "detail": detail})


# ----------------------------------------------------------------------
# Node model: normalized tree
# ----------------------------------------------------------------------

class Node:
    __slots__ = ("cls", "name", "props", "children", "rect", "path")

    def __init__(self, d: dict, path: str):
        self.cls = d.get("class", "?")
        self.name = d.get("name", "?")
        self.props = d.get("props", {})
        self.children = [Node(c, path + "/" + (c.get("name") or "?")) for c in d.get("ch", [])]
        self.path = path
        self.rect = None  # (x, y, w, h) unscaled
        # engine-fidelity: a UIScale child scales the PARENT's rendered content
        # ("multiplies the AbsoluteSize of the parent UI element"). Hoist the
        # child UIScale's Scale onto the parent node so node_scale() sees it.
        for c in self.children:
            if c.cls == "UIScale" and c.props.get("scale") is not None:
                own = self.props.get("scale")
                self.props["scale"] = (float(own) if own is not None else 1.0) * float(c.props["scale"])
                c.props["scale"] = None


def parse_scenes(dump_path: str):
    scenes = []
    cur_name, cur_W, cur_H = None, 0, 0
    with open(dump_path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if line.startswith("===SCENE=== "):
                rest = line[len("===SCENE=== "):]
                name, _, dim = rest.partition(" ")
                dim_s = json.loads(dim)  # quoted "1280x720"
                w_s, h_s = dim_s.split("x")
                cur_name, cur_W, cur_H = name, int(w_s), int(h_s)
            elif line.startswith("{") and cur_name is not None:
                scenes.append((cur_name, cur_W, cur_H, json.loads(line)))
            elif line.startswith("===DUMPDONE==="):
                break
    return scenes


# ----------------------------------------------------------------------
# Layout pass (unscaled pixel space, viewport = root)
# ----------------------------------------------------------------------

def node_scale(node: Node) -> float:
    s = node.props.get("scale")
    return float(s) if s is not None else 1.0


def child_intended_size(c: Node, pw: float, ph: float) -> tuple:
    size = c.props.get("size") or [[0, 0], [0, 0]]
    return udim_val(size[0], pw), udim_val(size[1], ph)


def layout_children(node: Node) -> None:
    """Place node's GuiObject children (list layout or UDim2) and recurse."""
    p = node.props
    x, y, w, h = node.rect
    lay = next((c for c in node.children if c.cls == "UIListLayout"), None)
    gui_kids = [c for c in node.children if c.cls in GUI_OBJECTS]
    if not gui_kids:
        return

    if lay is None:
        for c in gui_kids:
            assign_rect(c, x, y, w, h)
            layout_children(c)
        return

    lp = lay.props
    pad = float((lp.get("padding") or [0, 6])[1])
    direction = lp.get("direction", "Vertical")
    halign = lp.get("halign", "Left")
    valign = lp.get("valign", "Top")
    kids = sorted(gui_kids, key=lambda c: c.props.get("order", 0))
    sizes = [child_intended_size(c, w, h) for c in kids]

    total_main = sum((cw if direction == "Horizontal" else ch) for cw, ch in sizes)
    if kids:
        total_main += pad * (len(kids) - 1)
    cross_extent = max((ch if direction == "Horizontal" else cw) for cw, ch in sizes) if kids else 0.0

    # AutomaticSize grows the parent to content BEFORE painting; growth
    # respects the anchor (AnchorPoint pins the opposite edge while growing)
    auto = p.get("autosize")
    anchor = p.get("anchor") or [0, 0]
    ay = float(anchor[1])
    if auto == "Y":
        if direction == "Vertical":
            new_h = max(total_main, 0.0)
        else:
            new_h = max(cross_extent, h)
        if new_h != h:
            y = y - (new_h - h) * ay
            node.rect = (x, y, w, new_h)
            h = new_h
    elif auto == "X" and direction == "Horizontal":
        ax = float(anchor[0])
        new_w = max(total_main, w)
        if new_w != w:
            x = x - (new_w - w) * ax
            node.rect = (x, y, new_w, h)
            w = new_w

    if direction == "Vertical":
        cy = y
        if valign == "Center":
            cy = y + max(0, (h - total_main) / 2)
        elif valign == "Bottom":
            cy = y + max(0, h - total_main)
        for c, (cw, ch) in zip(kids, sizes):
            if halign == "Center":
                cx = x + (w - cw) / 2
            elif halign == "Right":
                cx = x + w - cw
            else:
                cx = x
            c.rect = (cx, cy, cw, ch)
            layout_children(c)
            cy += ch + pad
    else:
        cx = x
        if halign == "Center":
            cx = x + max(0, (w - total_main) / 2)
        elif halign == "Right":
            cx = x + max(0, w - total_main)
        for c, (cw, ch) in zip(kids, sizes):
            if valign == "Center":
                cy = y + (h - ch) / 2
            elif valign == "Bottom":
                cy = y + h - ch
            else:
                cy = y
            c.rect = (cx, cy, cw, ch)
            layout_children(c)
            cx += cw + pad


def assign_rect(node: Node, px: float, py: float, pw: float, ph: float) -> None:
    """Compute node.rect from its own Position/Size/AnchorPoint against the parent box."""
    p = node.props
    pos = p.get("pos") or [[0, 0], [0, 0]]
    size = p.get("size") or [[0, 0], [0, 0]]
    anchor = p.get("anchor") or [0, 0]
    ox = udim_val(pos[0], pw)
    oy = udim_val(pos[1], ph)
    w = udim_val(size[0], pw)
    h = udim_val(size[1], ph)
    ax, ay = float(anchor[0]), float(anchor[1])
    x = px + ox - ax * w
    y = py + oy - ay * h
    node.rect = (x, y, w, h)


def layout_tree(root: Node, W: float, H: float) -> None:
    for sg in root.children:
        if sg.cls != "ScreenGui":
            continue
        sg.rect = (0.0, 0.0, float(W), float(H))
        layout_children(sg)


# ----------------------------------------------------------------------
# Paint pass
# ----------------------------------------------------------------------

def rounded_mask(w: int, h: int, radius: float) -> Image.Image:
    mask = Image.new("L", (max(w, 1), max(h, 1)), 0)
    if radius <= 0.5:
        mask.paste(255, (0, 0, mask.size[0], mask.size[1]))
        return mask
    d = ImageDraw.Draw(mask)
    r = min(radius, w / 2, h / 2)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    return mask


def gradient_factors(w: int, h: int, rot: float, stops) -> np.ndarray:
    """Per-pixel gradient color (RGB) from stops along the rotation axis."""
    xs = np.linspace(0.0, 1.0, w, dtype=np.float32)
    ys = np.linspace(0.0, 1.0, h, dtype=np.float32)
    xx, yy = np.meshgrid(xs, ys)
    rad = math.radians(rot % 360)
    t = xx * math.cos(rad) + yy * math.sin(rad)
    tmin, tmax = t.min(), t.max()
    if tmax - tmin < 1e-6:
        t = np.full_like(t, 0.0)
    else:
        t = (t - tmin) / (tmax - tmin)
    cols = np.zeros((h, w, 3), dtype=np.float32)
    stops = sorted(stops, key=lambda s: s[0])
    lo_rgb = np.array(hex_to_rgb(stops[0][1]), dtype=np.float32)
    hi_rgb = np.array(hex_to_rgb(stops[-1][1]), dtype=np.float32)
    for i in range(len(stops) - 1):
        t0, c0 = stops[i]
        t1, c1 = stops[i + 1]
        seg = (t >= t0) & (t <= t1)
        f = np.zeros_like(t)
        if t1 - t0 > 1e-6:
            f = np.clip((t - t0) / (t1 - t0), 0, 1)
        c0v = np.array(hex_to_rgb(c0), dtype=np.float32)
        c1v = np.array(hex_to_rgb(c1), dtype=np.float32)
        mix = (c0v[None, None, :] * (1 - f[..., None]) + c1v[None, None, :] * f[..., None])
        cols[seg] = mix[seg]
    # guard empty ends
    cols = np.where(cols.sum(axis=2, keepdims=True) == 0, lo_rgb[None, None, :], cols)
    return cols


def lerp_color(a, b, f):
    return tuple(int(round(a[i] + (b[i] - a[i]) * f)) for i in range(3))


def paint_node(img: Image.Image, node: Node, scale: float,
               clip: tuple | None, audit: Audit, scene: str,
               origin_scale: float = 1.0) -> None:
    p = node.props
    if p.get("visible") is False:
        return
    cls = node.cls
    if cls not in GUI_OBJECTS:
        return

    # accumulated UIScale (ancestral plain transform + this node's own)
    own = node_scale(node)
    s = scale * own

    x, y, w, h = node.rect
    # Engine fidelity: the ANCESTRAL scale transforms the subtree uniformly
    # (plain multiply in the ancestor frame); the node's OWN UIScale pivots
    # around the node's ANCHOR POINT (the anchor pin holds) — so a mounted
    # cluster exactly fills its anchor-true wrapper, and children inside a
    # scaled parent keep the uniform transform.
    ax, ay = (p.get("anchor") or [0, 0])
    axf, ayf = float(ax), float(ay)
    sx = scale * (x + axf * w - axf * w * own)
    sy = scale * (y + ayf * h - ayf * h * own)
    sw = scale * w * own
    sh = scale * h * own
    px_x, px_y, px_w, px_h = int(round(sx)), int(round(sy)), int(round(sw)), int(round(sh))

    rot = float(p.get("rot", 0) or 0)
    target = img
    clip_now = clip
    tile = None
    if abs(rot) > 0.05:
        pad = int(max(px_w, px_h))
        tile = Image.new("RGBA", (max(px_w + 2 * pad, 1), max(px_h + 2 * pad, 1)), (0, 0, 0, 0))
        target = tile
        toff = (pad, pad)
    else:
        toff = (0, 0)

    if px_w > 0 and px_h > 0 and cls != "ScreenGui":
        bg = p.get("bg")
        bg_t = float(p.get("bgT", 0) or 0)
        if bg is not None and bg_t < 1:
            alpha = int(round((1 - bg_t) * 255))
            base = hex_to_rgb(bg)
            grad = next((c for c in node.children if c.cls == "UIGradient"), None)
            corner = next((c for c in node.children if c.cls == "UICorner"), None)
            radius = 0.0
            if corner is not None:
                cr = corner.props.get("radius") or [0, 0]
                radius = float(cr[0]) * min(px_w, px_h) + float(cr[1]) * s
            if grad is not None and grad.props.get("gradient"):
                stops = grad.props["gradient"]
                rot_g = float(grad.props.get("gradientRot", 0) or 0)
                gcols = gradient_factors(px_w, px_h, rot_g, stops)
                layer_np = np.zeros((px_h, px_w, 4), dtype=np.uint8)
                layer_np[..., 0] = np.clip(gcols[..., 0], 0, 255).astype(np.uint8)
                layer_np[..., 1] = np.clip(gcols[..., 1], 0, 255).astype(np.uint8)
                layer_np[..., 2] = np.clip(gcols[..., 2], 0, 255).astype(np.uint8)
                layer_np[..., 3] = alpha
                layer = Image.fromarray(layer_np, "RGBA")
            else:
                layer = Image.new("RGBA", (px_w, px_h), base + (alpha,))
            mask = rounded_mask(px_w, px_h, radius)
            if cls == "ScrollingFrame":
                mask = Image.new("L", (px_w, px_h), 255)
            target.paste(layer, (px_x + toff[0], px_y + toff[1]), mask)

        # strokes
        stroke = next((c for c in node.children if c.cls == "UIStroke"), None)
        if stroke is not None:
            sp = stroke.props
            sc_hex = sp.get("strokeColor")
            if sc_hex is not None:
                col = hex_to_rgb(sc_hex)
                thick = max(1.0, float(sp.get("thickness", 1) or 1) * s)
                tr = float(sp.get("strokeT", 0) or 0)
                if tr < 1:
                    a = int(round((1 - tr) * 255))
                    d = ImageDraw.Draw(target)
                    radius = 0.0
                    corner = next((c for c in node.children if c.cls == "UICorner"), None)
                    if corner is not None:
                        cr = corner.props.get("radius") or [0, 0]
                        radius = float(cr[0]) * min(px_w, px_h) + float(cr[1]) * s
                    half = thick / 2
                    d.rounded_rectangle(
                        [px_x - half + toff[0], px_y - half + toff[1],
                         px_x + px_w - 1 + half + toff[0], px_y + px_h - 1 + half + toff[1]],
                        radius=radius + half, outline=col + (a,), width=max(1, int(round(thick))))

    # clipping
    if cls == "ScrollingFrame" or p.get("clips"):
        clip_now = (px_x, px_y, px_w, px_h)

    # text
    if cls in ("TextLabel", "TextButton", "TextBox"):
        text = p.get("text", "")
        if text:
            tcol = hex_to_rgb(p.get("color", "#FFFFFF"))
            tt = float(p.get("textT", 0) or 0)
            alpha = int(round((1 - tt) * 255))
            font_name = p.get("font", "Gotham")
            if p.get("scaled"):
                cap = next((c for c in node.children if c.cls == "UITextSizeConstraint"), None)
                cap_max = float(cap.props.get("maxText", 1e9)) if cap else 1e9
                cap_min = float(cap.props.get("minText", 6)) if cap else 6
                # engine TextScaled fits BOTH axes (bounded by the constraint
                # cap): fit height, then shrink for width like the engine does
                fpx = min(cap_max, max(cap_min, px_h * 0.82))
                if text and px_w > 4:
                    # 2px safety inside the 2px truncation trigger below keeps
                    # sub-pixel rounding from flagging false clips
                    fit_w = px_w - 4
                    tw = text_width(font_name, fpx, text)
                    if tw > fit_w and tw > 0:
                        fpx = max(cap_min, fpx * fit_w / tw)
                        # one refinement pass (font metrics are not perfectly linear)
                        tw2 = text_width(font_name, fpx, text)
                        if tw2 > fit_w and tw2 > 0:
                            fpx = max(cap_min, fpx * fit_w / tw2)
            else:
                fpx = float(p.get("textSize", 14) or 14) * s
            draw_text(target, px_x, px_y, px_w, px_h, text, tcol + (alpha,),
                     font_name, fpx, p, toff, audit, scene, node.path)

    # children, sorted by ZIndex (stable)
    kids = [c for c in node.children if c.cls in GUI_OBJECTS]
    kids_sorted = sorted(kids, key=lambda c: c.props.get("z", 1))
    if cls == "ScrollingFrame" or p.get("clips"):
        # REAL clipping like the engine: children render into a layer, then
        # the layer is cropped to this frame's rect before compositing back.
        # Content beyond a ScrollingFrame viewport is NOT visible in Roblox,
        # so the approximation must not show it either.
        clip_tile = Image.new("RGBA", img.size, (0, 0, 0, 0))
        for c in kids_sorted:
            paint_node(clip_tile, c, s, None, audit, scene)
        cx0 = max(0, min(img.size[0], px_x))
        cy0 = max(0, min(img.size[1], px_y))
        cx1 = max(0, min(img.size[0], px_x + max(px_w, 0)))
        cy1 = max(0, min(img.size[1], px_y + max(px_h, 0)))
        if cx1 > cx0 and cy1 > cy0:
            cropped = clip_tile.crop((cx0, cy0, cx1, cy1))
            img.alpha_composite(cropped, (cx0, cy0))
    else:
        for c in kids_sorted:
            paint_node(target, c, s, clip_now, audit, scene)

    # rotation: rotate the tile and paste back
    if tile is not None:
        tile = tile.rotate(-rot, resample=Image.BICUBIC, center=(tile.size[0] / 2, tile.size[1] / 2))
        cx_screen = px_x + px_w / 2 + 0  # note: px coords already include toff offset? no
        # recompute center in the outer image space
        cx_screen = sx + sw / 2
        cy_screen = sy + sh / 2
        img.alpha_composite(tile, (int(round(cx_screen - tile.size[0] / 2)),
                                   int(round(cy_screen - tile.size[1] / 2))))


def draw_text(img, x, y, w, h, text, col, font_name, fpx, p, toff,
              audit, scene, path):
    if w <= 0 or h <= 0:
        return
    font = get_font(font_name, fpx)
    d = ImageDraw.Draw(img)
    xa = p.get("xalign", "Center")
    ya = p.get("yalign", "Center")
    wrapped = p.get("wrapped", False)
    stroke_t = p.get("textStroke", None)

    # letter-spacing for the heavy display cut (GothamBlack approximation)
    track = 1.0 if font_name in HEAVY_SET and fpx >= 18 else 0.0

    def measure(s: str) -> float:
        if track:
            return d.textlength(s, font=font) + track * (len(s) - 1)
        return d.textlength(s, font=font)

    lines = [text]
    if wrapped:
        words = text.split(" ")
        lines = []
        cur = ""
        for word in words:
            trial = word if not cur else cur + " " + word
            if measure(trial) <= w - 2 or not cur:
                cur = trial
            else:
                lines.append(cur)
                cur = word
        if cur:
            lines.append(cur)
    else:
        if p.get("xalign") and False:
            pass
        # truncation with ellipsis when overflowing (TextTruncate.AtEnd convention)
        if measure(lines[0]) > w - 2 and len(lines[0]) > 4:
            t = lines[0]
            while t and measure(t + "...") > w - 2 and len(t) > 1:
                t = t[:-1]
            if measure(t + "...") > w - 2:
                t = t[: max(1, len(t) - 2)]
            if len(t) < len(lines[0]):
                audit.add(scene, path, "text-clipped",
                          f"'{text[:28]}' clipped to '{t}' at {w:.0f}px width")
            lines[0] = t + "..."

    line_h = font.size * 1.15
    total_h = line_h * len(lines)
    if total_h > h * 1.35 and len(lines) == 1 and not wrapped:
        audit.add(scene, path, "text-overflow-y",
                  f"'{text[:26]}' line {line_h:.0f}px vs label {h:.0f}px")

    if ya == "Top":
        ty = y
    elif ya == "Bottom":
        ty = y + h - total_h
    else:
        ty = y + (h - total_h) / 2

    for i, line in enumerate(lines):
        lw = measure(line)
        if xa == "Left":
            tx = x + (2 if track else 0)
        elif xa == "Right":
            tx = x + w - lw
        else:
            tx = x + (w - lw) / 2
        yy = ty + i * line_h
        if stroke_t is not None and stroke_t < 1:
            sa = int((1 - float(stroke_t)) * 255)
            d.text((tx + toff[0], yy + toff[1] - 1), line, font=font,
                   fill=col, stroke_width=1, stroke_fill=col[:3] + (sa,))
        else:
            d.text((tx + toff[0], yy + toff[1]), line, font=font, fill=col)


# ----------------------------------------------------------------------
# World placeholder (labeled) + scene render
# ----------------------------------------------------------------------

def world_placeholder(W: int, H: int) -> Image.Image:
    """Bright low-poly world stand-in so HUD/world contrast can be judged.
    This is NOT the game world — an approximation backdrop."""
    img = Image.new("RGBA", (W, H))
    arr = np.zeros((H, W, 3), dtype=np.uint8)
    sky = np.array(hex_to_rgb("#AECBE3"))
    ground = np.array(hex_to_rgb("#8AA45F"))
    horizon = int(H * 0.42)
    for r in range(H):
        f = min(1.0, max(0.0, (r - horizon * 0.4) / (H - horizon * 0.4)))
        arr[r, :, :] = (sky * (1 - f) + ground * f).astype(np.uint8)
    img = Image.fromarray(arr).convert("RGBA")
    d = ImageDraw.Draw(img)
    # low-poly hills
    hill = hex_to_rgb("#6E8650")
    d.polygon([(0, horizon), (W * 0.22, horizon - H * 0.10), (W * 0.46, horizon)], fill=hill + (255,))
    d.polygon([(W * 0.30, horizon), (W * 0.62, horizon - H * 0.16), (W * 0.92, horizon)], fill=(110, 134, 80, 255))
    d.polygon([(W * 0.62, horizon), (W, horizon - H * 0.07), (W, horizon)], fill=(94, 118, 70, 255))
    d.rectangle([0, horizon, W, H], fill=None)
    return img


def render_scene(name, W, H, tree_d, audit, only=(), world=True) -> Image.Image:
    root = Node(tree_d, name)
    layout_tree(root, W, H)

    img = world_placeholder(W, H) if world else Image.new("RGBA", (W, H), (70, 74, 78, 255))

    # ScreenGuis in DisplayOrder (stable)
    sgs = [c for c in root.children if c.cls == "ScreenGui"]
    sgs_sorted = sorted(sgs, key=lambda c: c.props.get("displayOrder", 0))
    for sg in sgs_sorted:
        if sg.props.get("visible") is False or sg.props.get("enabled") is False:
            continue
        kids = [c for c in sg.children if c.cls in GUI_OBJECTS]
        kids_sorted = sorted(kids, key=lambda c: c.props.get("z", 1))
        for k in kids_sorted:
            paint_node(img, k, 1.0 * node_scale(sg), None, audit, name)

    # out-of-viewport audit
    def walk(n: Node):
        if n.cls in GUI_OBJECTS and n.props.get("visible") is not False:
            x, y, w, h = n.rect
            if w > 1 and h > 1 and (x < -2 or y < -2 or x + w > W + 2 or y + h > H + 2):
                if n.cls != "ScrollingFrame":
                    audit.add(name, n.path, "out-of-viewport",
                              f"{n.cls} '{n.name}' rect ({x:.0f},{y:.0f},{w:.0f},{h:.0f}) vs {W}x{H}")
            for c in n.children:
                walk(c)
    for sg in sgs_sorted:
        walk(sg)

    # overlap audit: top-level HUD clusters (children of one ScreenGui) must
    # not intersect. Cross-ScreenGui overlap is by design (layers), and
    # parent/child overlap is composition, so neither is checked here.
    def paints(n: Node) -> bool:
        """Cluster has any visible painted surface or text."""
        if n.props.get("visible") is False:
            return False
        bt = n.props.get("bgT", 0.0)
        if n.cls in ("TextLabel", "TextButton", "TextBox") and n.props.get("text"):
            return True
        if n.cls in GUI_OBJECTS and bt is not None and float(bt) < 0.95:
            return True
        return any(paints(c) for c in n.children)

    for sg in sgs_sorted:
        if sg.props.get("visible") is False or sg.props.get("enabled") is False:
            continue
        sg_s = node_scale(sg)
        clusters = [c for c in sg.children
                    if c.cls in GUI_OBJECTS
                    and c.props.get("visible") is not False
                    and c.rect is not None
                    and paints(c)]
        for i in range(len(clusters)):
            for j in range(i + 1, len(clusters)):
                a, b = clusters[i], clusters[j]
                s_a = sg_s * node_scale(a)
                s_b = sg_s * node_scale(b)
                ax, ay, aw, ah = a.rect
                bx, by, bw, bh = b.rect
                ax, ay, aw, ah = ax * s_a, ay * s_a, aw * s_a, ah * s_a
                bx, by, bw, bh = bx * s_b, by * s_b, bw * s_b, bh * s_b
                # full-bleed scrims/vignettes/backdrops are intentional layers
                if aw > 0.9 * W and ah > 0.9 * H:
                    continue
                if bw > 0.9 * W and bh > 0.9 * H:
                    continue
                ix = min(ax + aw, bx + bw) - max(ax, bx)
                iy = min(ay + ah, by + bh) - max(ay, by)
                if ix > 1 and iy > 1:
                    audit.add(name, f"{sg.name}/{a.name}+{b.name}", "overlap",
                              f"'{a.name}' ({ax:.0f},{ay:.0f},{aw:.0f},{ah:.0f}) x "
                              f"'{b.name}' ({bx:.0f},{by:.0f},{bw:.0f},{bh:.0f}) "
                              f"intersect {ix:.0f}x{iy:.0f}px")
    return img


def contrast_audit(audit: Audit, scenes):
    """Text/background contrast sampling from the dump is done at paint time via
    a simpler proxy: text luminance vs its own effective fill — skipped here;
    the approximation renderer reports clipping/overflow instead."""
    return


# ----------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------

def main(argv):
    dump_path = argv[1] if len(argv) > 1 else "tools/render/output/dump.txt"
    only = set()
    if "--only" in argv:
        idx = argv.index("--only")
        only = set(argv[idx + 1].split(","))
    do_audit = "--audit" in argv
    no_world = "--no-world" in argv
    out_dir = Path("tools/render/output")
    scenes_dir = out_dir / "scenes"
    scenes_dir.mkdir(parents=True, exist_ok=True)

    scenes = parse_scenes(dump_path)
    audit = Audit()
    for name, W, H, tree in scenes:
        if only and name not in only:
            continue
        img = render_scene(name, W, H, tree, audit, only, world=not no_world)
        out = scenes_dir / f"{name}.png"
        img.convert("RGB").save(out)

    # contact sheets (2 cols x 4 rows of half-scale scenes)
    rendered = [s for s in scenes if not only or s[0] in only]
    if rendered:
        half = [(n, img.convert("RGB").resize((W // 2, H // 2), Image.LANCZOS))
                for n, W, H, _ in rendered
                if (img := Image.open(scenes_dir / f"{n}.png"))]
        per_sheet = 8
        for si in range(0, len(half), per_sheet):
            chunk = half[si:si + per_sheet]
            cols, rows = 2, (len(chunk) + 1) // 2
            cw, chh = chunk[0][1].size
            label_h = 22
            sheet = Image.new("RGB", (cols * cw, rows * (chh + label_h)), (24, 24, 26))
            d = ImageDraw.Draw(sheet)
            f = get_font("GothamBold", 14)
            for i, (n, im) in enumerate(chunk):
                col_i, row_i = i % cols, i // cols
                x0, y0 = col_i * cw, row_i * (chh + label_h)
                sheet.paste(im, (x0, y0 + label_h))
                tag = f"{n}  [APPROXIMATION — not Roblox rendering]"
                d.text((x0 + 8, y0 + 2), tag, font=f, fill=(255, 178, 60))
            sheet.save(out_dir / f"sheet_{si // per_sheet + 1}.png")

    if do_audit:
        (out_dir / "audit.json").write_text(json.dumps(audit.items, indent=1))
        counts: dict[str, int] = {}
        for it in audit.items:
            counts[it["kind"]] = counts.get(it["kind"], 0) + 1
        print("scenes rendered:", len(rendered))
        print("audit counts:", counts)
        for it in audit.items[:60]:
            print(f"  [{it['kind']}] {it['scene']}: {it['path']} — {it['detail']}")
    print("wrote", scenes_dir)


if __name__ == "__main__":
    main(sys.argv)
