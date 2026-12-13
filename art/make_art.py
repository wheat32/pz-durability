#!/usr/bin/env python3
"""Draws the Durable Gear icon, poster and Workshop preview.

The emblem is a steel shield with a brass cog ("gear"), in front of a crossed wrench
and hammer. Writes the SVG sources next to this script, then renders the PNGs the game
and the Workshop use with rsvg-convert:

  Contents/mods/DurableTools/42/icon.png    64x64, mod list (drawn about 28 px tall)
  Contents/mods/DurableTools/42/poster.png  512x512, the mod's page in the Mods menu
  preview.png                               512x512, the Steam Workshop page
  art/icon.png                              256x256, for the README (not shipped)

Run from anywhere: python3 art/make_art.py
"""
import math
import os
import subprocess

ART = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(ART)
MOD = os.path.join(REPO, "Contents", "mods", "DurableTools", "42")

OUTLINE = "#141716"


def cog_path(cx, cy, outer, inner, teeth, hole):
    """A cog outline with flat-topped teeth, plus its center hole (evenodd)."""
    points = []
    step = 2 * math.pi / teeth
    for i in range(teeth):
        a = i * step - math.pi / 2
        # root, rise, top, top, fall
        for da, r in ((-0.50, inner), (-0.30, outer), (0.30, outer), (0.50, inner)):
            angle = a + da * step
            points.append((cx + r * math.cos(angle), cy + r * math.sin(angle)))
    d = "M " + " L ".join(f"{x:.2f},{y:.2f}" for x, y in points) + " Z"
    d += (f" M {cx + hole:.2f},{cy:.2f} A {hole},{hole} 0 1,0 {cx - hole:.2f},{cy:.2f}"
          f" A {hole},{hole} 0 1,0 {cx + hole:.2f},{cy:.2f} Z")
    return d


def wrench(fill):
    """An open-end wrench, upright, centered on x=128: jaw at the top, ring at the bottom."""
    return f"""
      <path fill="{fill}" d="M 138,6 A 26,26 0 1,1 118,6 L 118,28 A 10,10 0 0,0 138,28 Z"/>
      <rect x="118" y="44" width="20" height="180" rx="10" fill="{fill}"/>
      <path fill-rule="evenodd" fill="{fill}" d="
        M 111,228 a 17,17 0 1,0 34,0 a 17,17 0 1,0 -34,0 Z
        M 120,228 a 8,8 0 1,1 16,0 a 8,8 0 1,1 -16,0 Z"/>"""


def wrench_layers():
    # Each tool is drawn twice: a thick dark outline under, the fill over, so the parts
    # that overlap share one outline.
    return (f'<g stroke="{OUTLINE}" stroke-width="10" stroke-linejoin="round">{wrench(OUTLINE)}</g>'
            f'<g>{wrench("url(#steel)")}</g>')


def hammer_layers():
    handle = '<rect x="119" y="40" width="18" height="196" rx="9" fill="{f}"/>'
    head = ('<rect x="88" y="18" width="76" height="28" rx="3" fill="{f}"/>'
            '<rect x="158" y="12" width="24" height="40" rx="5" fill="{f}"/>'
            '<path fill="{f}" d="M 90,19 C 76,19 63,25 55,37 C 66,37 77,40 90,45 Z"/>')
    outline = (f'<g stroke="{OUTLINE}" stroke-width="10" stroke-linejoin="round">'
               + handle.format(f=OUTLINE) + head.format(f=OUTLINE) + "</g>")
    fill = (handle.format(f="url(#wood)")
            + '<rect x="119" y="192" width="18" height="44" rx="6" fill="#2b231d"/>'
            + head.format(f="url(#steelDark)"))
    return outline + fill


SHIELD = ("M 64,54 Q 128,38 192,54 L 192,128 C 192,178 162,210 128,228 "
          "C 94,210 64,178 64,128 Z")


def emblem():
    """The 256x256 emblem: crossed tools behind a shield with a cog."""
    cog = cog_path(128, 134, 42, 32, 8, 13)
    shield = "translate(128 136) scale(0.86) translate(-128 -136)"
    return f"""
    <g transform="rotate(-45 128 128)">{hammer_layers()}</g>
    <g transform="rotate(45 128 128)">{wrench_layers()}</g>
    <g transform="{shield}">
      <path d="{SHIELD}" fill="url(#shield)" stroke="{OUTLINE}" stroke-width="10" stroke-linejoin="round"/>
      <path d="{SHIELD}" fill="none" stroke="#a9bab4" stroke-opacity="0.45" stroke-width="3"
            transform="translate(128 132) scale(0.88) translate(-128 -132)"/>
    </g>
    <path d="{cog}" fill-rule="evenodd" fill="url(#brass)" stroke="#3b2608" stroke-width="5"
          stroke-linejoin="round"/>
    <circle cx="128" cy="134" r="24" fill="none" stroke="#f6d27a" stroke-opacity="0.55" stroke-width="3"/>"""


DEFS = """
  <defs>
    <linearGradient id="steel" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#e3e8e6"/><stop offset="0.55" stop-color="#aab4b1"/>
      <stop offset="1" stop-color="#7c8784"/>
    </linearGradient>
    <linearGradient id="steelDark" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#9aa5a2"/><stop offset="1" stop-color="#5b6563"/>
    </linearGradient>
    <linearGradient id="wood" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#b98450"/><stop offset="1" stop-color="#7a4e2a"/>
    </linearGradient>
    <linearGradient id="shield" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#6a7f78"/><stop offset="1" stop-color="#2f3b38"/>
    </linearGradient>
    <linearGradient id="brass" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#f2be4c"/><stop offset="1" stop-color="#b8741d"/>
    </linearGradient>
    <radialGradient id="bg" cx="0.5" cy="0.45" r="0.7">
      <stop offset="0" stop-color="#3b4636"/><stop offset="1" stop-color="#121611"/>
    </radialGradient>
    <linearGradient id="bar" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#8fd650"/><stop offset="1" stop-color="#4f9a2a"/>
    </linearGradient>
  </defs>"""


def icon_svg():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">{DEFS}
  <rect x="4" y="4" width="248" height="248" rx="40" fill="url(#bg)" stroke="#0b0d0b" stroke-width="6"/>
  <g transform="translate(128 128) scale(0.9) translate(-128 -128)">{emblem()}</g>
</svg>
"""


def condition_bar(x, y, width, height, segments):
    gap = 4
    seg = (width - gap * (segments + 1)) / segments
    parts = [f'<rect x="{x}" y="{y}" width="{width}" height="{height}" rx="4" fill="#0c0f0c" '
             f'stroke="#5d6a5a" stroke-width="2"/>']
    for i in range(segments):
        sx = x + gap + i * (seg + gap)
        parts.append(f'<rect x="{sx:.2f}" y="{y + gap}" width="{seg:.2f}" height="{height - 2 * gap}" '
                     f'rx="2" fill="url(#bar)"/>')
    return "".join(parts)


def poster_svg():
    title = "DURABLE GEAR"
    font = "font-family=\"Open Sans Condensed\" font-weight=\"800\""
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">{DEFS}
  <rect width="512" height="512" fill="url(#bg)"/>
  <text x="256" y="96" text-anchor="middle" {font} font-size="70" letter-spacing="3"
        fill="#000" fill-opacity="0.55" transform="translate(0 4)">{title}</text>
  <text x="256" y="96" text-anchor="middle" {font} font-size="70" letter-spacing="3"
        fill="#ece6d2">{title}</text>
  <g transform="translate(256 262) scale(1.28) translate(-128 -128)">{emblem()}</g>
  {condition_bar(146, 424, 220, 24, 10)}
  <text x="256" y="484" text-anchor="middle" {font} font-size="22" letter-spacing="4"
        fill="#bdb7a2">TOOLS · WEAPONS · CLOTHING · ARMOR</text>
</svg>
"""


def render(svg_name, svg, png_path, size):
    svg_path = os.path.join(ART, svg_name)
    with open(svg_path, "w") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", png_path, svg_path],
                   check=True)
    print(f"{os.path.relpath(png_path, REPO)}: {size}x{size}, {os.path.getsize(png_path)} bytes")


if __name__ == "__main__":
    render("icon.svg", icon_svg(), os.path.join(MOD, "icon.png"), 64)
    render("poster.svg", poster_svg(), os.path.join(MOD, "poster.png"), 512)
    render("poster.svg", poster_svg(), os.path.join(REPO, "preview.png"), 512)
    render("icon.svg", icon_svg(), os.path.join(ART, "icon.png"), 256)
