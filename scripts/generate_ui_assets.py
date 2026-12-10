#!/usr/bin/env python3
"""
JessFlix Roku v3.2.0 — Gerador de Assets UI Reais (PNG, .9.png, MaskGroup, Gradientes, Icones)
Zero dependencias externas (usa apenas Python stdlib struct/zlib/math) com anti-aliasing 4x SDF.
"""
import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "images" / "ui"


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def write_png(path: Path, width: int, height: int, rgba_rows: list[bytes]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = bytearray()
    for row in rgba_rows:
        raw.append(0)  # Filter type 0 (None)
        raw.extend(row)

    def chunk(kind: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(kind + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)  # 8-bit RGBA
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png.extend(chunk(b"IHDR", ihdr))
    png.extend(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
    png.extend(chunk(b"IEND", b""))
    path.write_bytes(bytes(png))


def sdf_rounded_box(px: float, py: float, cx: float, cy: float, hx: float, hy: float, r: float) -> float:
    dx = abs(px - cx) - (hx - r)
    dy = abs(py - cy) - (hy - r)
    out_dist = math.hypot(max(dx, 0.0), max(dy, 0.0))
    in_dist = min(max(dx, dy), 0.0)
    return out_dist + in_dist - r


def render_rounded_rect_rgba(
    w: int,
    h: int,
    radius: float,
    fill_rgba: tuple[int, int, int, int],
    border_rgba: tuple[int, int, int, int] | None = None,
    border_width: float = 0.0,
    glow_rgba: tuple[int, int, int, int] | None = None,
    glow_spread: float = 0.0,
    inset: float = 0.0,
) -> list[bytearray]:
    cx, cy = w * 0.5, h * 0.5
    hx, hy = max(1.0, (w * 0.5) - inset), max(1.0, (h * 0.5) - inset)
    r = min(radius, hx, hy)
    rows: list[bytearray] = []
    for y in range(h):
        row = bytearray(w * 4)
        py = y + 0.5
        for x in range(w):
            px = x + 0.5
            d = sdf_rounded_box(px, py, cx, cy, hx, hy, r)
            out_r = out_g = out_b = out_a = 0.0

            # Outer subtle glow if enabled
            if glow_rgba is not None and glow_spread > 0.0 and d > -0.5 and d < glow_spread:
                ga = (glow_rgba[3] / 255.0) * (1.0 - clamp(max(d, 0.0) / glow_spread)) ** 1.8
                out_r, out_g, out_b, out_a = glow_rgba[0], glow_rgba[1], glow_rgba[2], ga

            # Fill interior
            if fill_rgba[3] > 0:
                cov = clamp(0.5 - d)
                fa = (fill_rgba[3] / 255.0) * cov
                if fa > 0.0:
                    inv = 1.0 - fa
                    new_a = fa + out_a * inv
                    if new_a > 0.0:
                        out_r = (fill_rgba[0] * fa + out_r * out_a * inv) / new_a
                        out_g = (fill_rgba[1] * fa + out_g * out_a * inv) / new_a
                        out_b = (fill_rgba[2] * fa + out_b * out_a * inv) / new_a
                        out_a = new_a

            # Crisp rounded stroke border
            if border_rgba is not None and border_width > 0.0 and border_rgba[3] > 0:
                outer_cov = clamp(0.5 - d)
                inner_cov = clamp(0.5 - (d + border_width))
                ring_cov = clamp(outer_cov - inner_cov)
                ba = (border_rgba[3] / 255.0) * ring_cov
                if ba > 0.0:
                    inv = 1.0 - ba
                    new_a = ba + out_a * inv
                    if new_a > 0.0:
                        out_r = (border_rgba[0] * ba + out_r * out_a * inv) / new_a
                        out_g = (border_rgba[1] * ba + out_g * out_a * inv) / new_a
                        out_b = (border_rgba[2] * ba + out_b * out_a * inv) / new_a
                        out_a = new_a

            idx = x * 4
            row[idx] = int(clamp(out_r, 0, 255))
            row[idx + 1] = int(clamp(out_g, 0, 255))
            row[idx + 2] = int(clamp(out_b, 0, 255))
            row[idx + 3] = int(clamp(out_a * 255.0, 0, 255))
        rows.append(row)
    return rows


def wrap_nine_patch(
    inner_rows: list[bytearray],
    stretch_x: tuple[int, int],
    stretch_y: tuple[int, int],
    pad_x: tuple[int, int] | None = None,
    pad_y: tuple[int, int] | None = None,
) -> tuple[int, int, list[bytes]]:
    ih = len(inner_rows)
    iw = len(inner_rows[0]) // 4
    w, h = iw + 2, ih + 2
    if pad_x is None:
        pad_x = stretch_x
    if pad_y is None:
        pad_y = stretch_y

    out: list[bytes] = []
    # Top 1px stretch row
    top = bytearray(w * 4)
    for x in range(max(1, stretch_x[0] + 1), min(iw + 1, stretch_x[1] + 1)):
        top[x * 4 + 3] = 255
    out.append(bytes(top))

    # Middle rows with left stretch + right content markers
    for y in range(ih):
        row = bytearray(w * 4)
        if stretch_y[0] <= y < stretch_y[1]:
            row[3] = 255
        row[4 : 4 + iw * 4] = inner_rows[y]
        if pad_y[0] <= y < pad_y[1]:
            row[(w - 1) * 4 + 3] = 255
        out.append(bytes(row))

    # Bottom 1px content padding row
    bot = bytearray(w * 4)
    for x in range(max(1, pad_x[0] + 1), min(iw + 1, pad_x[1] + 1)):
        bot[x * 4 + 3] = 255
    out.append(bytes(bot))
    return w, h, out


def save_nine_patch(
    name: str,
    w: int,
    h: int,
    radius: float,
    fill_rgba: tuple[int, int, int, int],
    border_rgba: tuple[int, int, int, int] | None = None,
    border_width: float = 0.0,
    glow_rgba: tuple[int, int, int, int] | None = None,
    glow_spread: float = 0.0,
    inset: float = 0.0,
    stretch_margin: int | None = None,
) -> None:
    inner = render_rounded_rect_rgba(w, h, radius, fill_rgba, border_rgba, border_width, glow_rgba, glow_spread, inset)
    m = stretch_margin if stretch_margin is not None else max(int(math.ceil(radius + inset + 2)), 4)
    sx = (min(m, w // 2 - 1), max(w - m, w // 2 + 1))
    sy = (min(m, h // 2 - 1), max(h - m, h // 2 + 1))
    nw, nh, rows = wrap_nine_patch(inner, sx, sy)
    write_png(OUT_DIR / name, nw, nh, rows)


def save_mask(name: str, w: int, h: int, radius: float) -> None:
    inner = render_rounded_rect_rgba(w, h, radius, (255, 255, 255, 255))
    write_png(OUT_DIR / name, w, h, [bytes(r) for r in inner])


def save_gradients() -> None:
    # Horizontal hero left gradient (#0E1015 100% -> 0%)
    gw, gh = 640, 64
    base_r, base_g, base_b = 14, 16, 21
    rows = []
    line = bytearray(gw * 4)
    for x in range(gw):
        t = x / float(gw - 1)
        # Hold solid on far left (0..22%), smooth ease-out curve to 0%
        if t <= 0.22:
            a = 1.0
        else:
            u = (t - 0.22) / 0.78
            a = (1.0 - u) ** 1.85
        idx = x * 4
        line[idx] = base_r
        line[idx + 1] = base_g
        line[idx + 2] = base_b
        line[idx + 3] = int(clamp(a * 255.0, 0, 255))
    bline = bytes(line)
    for _ in range(gh):
        rows.append(bline)
    write_png(OUT_DIR / "grad_hero_left.png", gw, gh, rows)

    # Vertical hero bottom gradient (0% top -> #0E1015 100% bottom)
    vw, vh = 64, 360
    vrows = []
    for y in range(vh):
        t = y / float(vh - 1)
        a = clamp((t ** 1.75) * 1.05, 0.0, 1.0)
        alpha_byte = int(a * 255.0)
        pixel = bytes((base_r, base_g, base_b, alpha_byte))
        vrows.append(pixel * vw)
    write_png(OUT_DIR / "grad_hero_bottom.png", vw, vh, vrows)

    # Vertical top-nav fade gradient (#0E1015 84% top -> 0% bottom) for clean floating header
    tw, th = 64, 140
    trows = []
    for y in range(th):
        t = y / float(th - 1)
        a = clamp(((1.0 - t) ** 1.45) * 0.84, 0.0, 1.0)
        alpha_byte = int(a * 255.0)
        pixel = bytes((base_r, base_g, base_b, alpha_byte))
        trows.append(pixel * tw)
    write_png(OUT_DIR / "grad_top_nav.png", tw, th, trows)


def point_seg_dist(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    c1 = vx * wx + vy * wy
    if c1 <= 0.0:
        return math.hypot(px - ax, py - ay)
    c2 = vx * vx + vy * vy
    if c2 <= c1:
        return math.hypot(px - bx, py - by)
    t = c1 / c2
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def point_in_poly(px: float, py: float, pts: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(pts)
    j = n - 1
    for i in range(n):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if ((yi > py) != (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi + 1e-9) + xi):
            inside = not inside
        j = i
    return inside


def render_icon(name: str, size: int, sample_fn) -> None:
    """Render crisp white anti-aliased icon using 4x4 supersampling."""
    rows = []
    sub = 4
    inv_n = 1.0 / (sub * sub)
    for y in range(size):
        row = bytearray(size * 4)
        for x in range(size):
            hits = 0.0
            for sy in range(sub):
                py = (y + (sy + 0.5) / sub) / size
                for sx in range(sub):
                    px = (x + (sx + 0.5) / sub) / size
                    if sample_fn(px, py):
                        hits += 1.0
            a = int(clamp(hits * inv_n * 255.0, 0, 255))
            idx = x * 4
            row[idx] = 255
            row[idx + 1] = 255
            row[idx + 2] = 255
            row[idx + 3] = a
        rows.append(bytes(row))
    write_png(OUT_DIR / name, size, size, rows)


def save_icons() -> None:
    # 1. ic_play.png — right-pointing play triangle
    play_tri = [(0.26, 0.16), (0.84, 0.50), (0.26, 0.84)]
    render_icon("ic_play.png", 32, lambda x, y: point_in_poly(x, y, play_tri))

    # 2. ic_star.png — 5-point crisp star
    star_pts = []
    for i in range(10):
        ang = -math.pi / 2 + i * (math.pi / 5.0)
        rad = 0.40 if i % 2 == 0 else 0.175
        star_pts.append((0.5 + rad * math.cos(ang), 0.52 + rad * math.sin(ang)))
    render_icon("ic_star.png", 32, lambda x, y: point_in_poly(x, y, star_pts))

    # 3. ic_info.png — circle ring + 'i'
    def fn_info(x: float, y: float) -> bool:
        d = math.hypot(x - 0.5, y - 0.5)
        if 0.36 <= d <= 0.44:
            return True
        if math.hypot(x - 0.5, y - 0.30) <= 0.055:
            return True
        if 0.455 <= x <= 0.545 and 0.43 <= y <= 0.72:
            return True
        return False

    render_icon("ic_info.png", 32, fn_info)

    # 4. ic_search.png — magnifying glass
    def fn_search(x: float, y: float) -> bool:
        d = math.hypot(x - 0.42, y - 0.42)
        if 0.21 <= d <= 0.30:
            return True
        if point_seg_dist(x, y, 0.61, 0.61, 0.84, 0.84) <= 0.055:
            return True
        return False

    render_icon("ic_search.png", 32, fn_search)

    # 5. ic_history.png — clock ring + hands
    def fn_history(x: float, y: float) -> bool:
        d = math.hypot(x - 0.5, y - 0.5)
        if 0.34 <= d <= 0.43:
            return True
        if point_seg_dist(x, y, 0.5, 0.5, 0.5, 0.26) <= 0.042:
            return True
        if point_seg_dist(x, y, 0.5, 0.5, 0.68, 0.58) <= 0.042:
            return True
        return False

    render_icon("ic_history.png", 32, fn_history)

    # 6. ic_plus.png — crisp rounded plus
    def fn_plus(x: float, y: float) -> bool:
        return (
            point_seg_dist(x, y, 0.5, 0.18, 0.5, 0.82) <= 0.065
            or point_seg_dist(x, y, 0.18, 0.5, 0.82, 0.5) <= 0.065
        )

    render_icon("ic_plus.png", 32, fn_plus)

    # 7. ic_live_eq.png — 3 equalizer bars
    def fn_eq(x: float, y: float) -> bool:
        return (
            (0.18 <= x <= 0.32 and 0.42 <= y <= 0.84)
            or (0.43 <= x <= 0.57 and 0.16 <= y <= 0.84)
            or (0.68 <= x <= 0.82 and 0.32 <= y <= 0.84)
        )

    render_icon("ic_live_eq.png", 32, fn_eq)

    # 8. ic_settings.png — clean 8-tooth gear
    def fn_settings(x: float, y: float) -> bool:
        dx, dy = x - 0.5, y - 0.5
        d = math.hypot(dx, dy)
        if d < 0.13:
            return False
        if d <= 0.30:
            return True
        if d <= 0.43:
            ang = math.atan2(dy, dx)
            sector = (ang / (math.pi / 4.0)) % 1.0
            if sector < 0.44 or sector > 0.56:
                return False
            return True
        return False

    render_icon("ic_settings.png", 32, fn_settings)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Rounded MaskGroup masks (unmistakable rounded corners on 720p/1080p TVs)
    save_mask("mask_poster_rounded.png", 210, 315, 18.0)
    save_mask("mask_card_wide.png", 320, 180, 16.0)

    # 2. 9-patch rounded surfaces (.9.png)
    # Primary accent coral-red (#E54858) pill
    save_nine_patch("pill_primary.9.png", 84, 56, 28.0, (229, 72, 88, 255))
    # Translucent dark glass pill with subtle 1px border
    save_nine_patch("pill_glass.9.png", 84, 56, 28.0, (26, 30, 38, 210), (226, 232, 240, 72), 1.5)
    # Circular dark glass button (Info / Icon shortcuts)
    save_nine_patch("circle_glass.9.png", 56, 56, 28.0, (26, 30, 38, 215), (226, 232, 240, 82), 1.5, stretch_margin=26)
    # Sidebar focused pill (#D6DCE2, 10px radius)
    save_nine_patch("sidebar_focus.9.png", 64, 48, 10.0, (214, 220, 226, 255))
    # Small white rounded badge (NOVO)
    save_nine_patch("badge_new.9.png", 56, 28, 14.0, (244, 246, 249, 245))
    # Subtle light poster focus ring (#E2E8F0, 18px radius + soft glow, transparent interior)
    save_nine_patch(
        "poster_focus_ring.9.png",
        68,
        68,
        18.0,
        (0, 0, 0, 0),
        (226, 232, 240, 248),
        3.0,
        (226, 232, 240, 95),
        5.0,
        inset=5.0,
        stretch_margin=24,
    )
    # Live TV focused channel row (#E2E8F0 rounded 12px)
    save_nine_patch("channel_row_focus.9.png", 64, 56, 12.0, (226, 232, 240, 255))
    # Search keyboard keys (focus #E2E8F0 vs idle #1A1E26 with subtle border)
    save_nine_patch("key_focus.9.png", 52, 52, 10.0, (226, 232, 240, 255))
    save_nine_patch("key_idle.9.png", 52, 52, 10.0, (26, 30, 38, 245), (50, 58, 72, 180), 1.2)
    # Dark rounded card container (#1A1E26 with 1px subtle border, 16px radius)
    save_nine_patch("card_dark.9.png", 64, 64, 16.0, (26, 30, 38, 245), (48, 56, 70, 160), 1.2)
    # Focus ring for rounded pills (#E2E8F0)
    save_nine_patch("pill_focus.9.png", 88, 60, 30.0, (0, 0, 0, 0), (226, 232, 240, 255), 3.0, stretch_margin=30)

    # 3. Real gradients
    save_gradients()

    # 3b. Crisp carousel indicator dots (regular PNGs so 8px height never distorts 9-patch corners)
    dot_act = render_rounded_rect_rgba(28, 8, 4.0, (255, 255, 255, 245))
    write_png(OUT_DIR / "dot_active.png", 28, 8, [bytes(r) for r in dot_act])
    dot_idl = render_rounded_rect_rgba(8, 8, 4.0, (255, 255, 255, 92))
    write_png(OUT_DIR / "dot_idle.png", 8, 8, [bytes(r) for r in dot_idl])

    # 4. Crisp white icons
    save_icons()

    files = sorted(p.name for p in OUT_DIR.glob("*.png"))
    print(f"Generated {len(files)} UI assets in {OUT_DIR}:")
    for f in files:
        sz = (OUT_DIR / f).stat().st_size
        print(f"  - {f} ({sz} bytes)")


if __name__ == "__main__":
    main()
