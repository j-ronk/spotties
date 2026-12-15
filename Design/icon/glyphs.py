#!/usr/bin/env python3
"""Writes the Spotties glyph layers into AppIcon.icon/Assets: a pair of round driving lights on a bar, beams up.

Usage: python3 Design/icon/glyphs.py
The background gradient, glass and dark colours live in AppIcon.icon/icon.json.
"""
import math
import os

S = 1024
CY = 566                 # lamp centres
CXS = (340, 684)
R_BEZEL, BEZEL_W = 124, 38
R_LENS = 94
BAR_Y, BAR_H, BAR_X0, BAR_X1 = 764, 42, 196, 828
RAY_IN, RAY_OUT, RAY_W = 172, 246, 38
RAY_ANGLES = (-90, -126, -160)  # left lamp, degrees: 0 = right, -90 = up; the right lamp mirrors it
WARM = "#FFDC7A"
WARM_CORE = "#FFF8E6"
ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "AppIcon.icon", "Assets")


def housings():
    # White bezels, their stems and the bar they're bolted to. Round ends throughout: sharp corners break up small.
    parts = []
    for cx in CXS:
        parts.append(f'<circle cx="{cx}" cy="{CY}" r="{R_BEZEL}" fill="none" stroke="#FFFFFF" stroke-width="{BEZEL_W}"/>')
        parts.append(f'<line x1="{cx}" y1="{CY + R_BEZEL}" x2="{cx}" y2="{BAR_Y}" stroke="#FFFFFF" '
                     f'stroke-width="40" stroke-linecap="round"/>')
    parts.append(f'<rect x="{BAR_X0}" y="{BAR_Y - BAR_H / 2}" width="{BAR_X1 - BAR_X0}" height="{BAR_H}" '
                 f'rx="{BAR_H / 2}" fill="#FFFFFF"/>')
    return "".join(parts)


def lenses():
    grad = (f'<defs><radialGradient id="g" cx="0.42" cy="0.4" r="0.65">'
            f'<stop offset="0" stop-color="{WARM_CORE}"/><stop offset="1" stop-color="{WARM}"/>'
            f'</radialGradient></defs>')
    return grad + "".join(f'<circle cx="{cx}" cy="{CY}" r="{R_LENS}" fill="url(#g)"/>' for cx in CXS)


def beams():
    lines = []
    for cx, side in zip(CXS, (1, -1)):
        for a in RAY_ANGLES:
            a = a if side == 1 else -180 - a
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            lines.append(f'<line x1="{cx + RAY_IN * c:.1f}" y1="{CY + RAY_IN * s:.1f}" '
                         f'x2="{cx + RAY_OUT * c:.1f}" y2="{CY + RAY_OUT * s:.1f}" '
                         f'stroke="{WARM}" stroke-width="{RAY_W}" stroke-linecap="round"/>')
    return "".join(lines)


def write(name, body):
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" '
           f'viewBox="0 0 {S} {S}">{body}</svg>\n')
    with open(os.path.join(ASSETS, name), "w") as f:
        f.write(svg)


def main():
    os.makedirs(ASSETS, exist_ok=True)
    for old in ("lamp.svg",):
        path = os.path.join(ASSETS, old)
        if os.path.exists(path):
            os.remove(path)
    write("beams.svg", beams())
    write("lenses.svg", lenses())
    write("housings.svg", housings())


if __name__ == "__main__":
    main()
