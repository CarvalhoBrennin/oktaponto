#!/usr/bin/env python3
"""Generate the OktaPonto icons from simple vector primitives.

The Android launcher icon, the adaptive foreground and the notification small
icon are all derived from the same mark so they stay visually consistent. The
notification icon is a white-on-transparent silhouette: Android tints it and a
full-colour launcher icon there shows up as a solid white square.
"""
from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "icon"
SIZE = 1024
SCALE = 4
PIXELS = SIZE * SCALE

NAVY = (31, 54, 100, 255)
ORANGE = (249, 115, 22, 255)
WHITE = (255, 255, 255, 255)


def _point(cx: float, cy: float, radius: float, degrees: float) -> tuple[float, float]:
    radians = math.radians(degrees)
    return cx + radius * math.cos(radians), cy + radius * math.sin(radians)


def _mark(*, white: bool = False) -> Image.Image:
    """Clock/check mark on transparency, supersampled for smooth edges."""
    canvas = Image.new("RGBA", (PIXELS, PIXELS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    cx = cy = PIXELS / 2
    ring = PIXELS * 0.35
    width = PIXELS * (0.058 if white else 0.052)
    accent = WHITE if white else ORANGE
    # As mãos ficam brancas para contrastar com o fundo azul do launcher; no
    # ícone de notificação tudo é branco de propósito (o Android tinge o alpha).
    dark = WHITE

    # The gap in the lower right leaves room for the check badge.
    box = [cx - ring, cy - ring, cx + ring, cy + ring]
    draw.arc(box, start=75, end=360, fill=accent, width=round(width))
    draw.arc(box, start=0, end=45, fill=accent, width=round(width))
    for degrees in (45, 75):
        x, y = _point(cx, cy, ring, degrees)
        draw.ellipse(
            [x - width / 2, y - width / 2, x + width / 2, y + width / 2],
            fill=accent,
        )

    hand_width = round(width * (1.35 if white else 0.95))
    up = (cx, cy - ring * 0.47)
    right = _point(cx, cy, ring * 0.52, 28)
    draw.line([(cx, cy), up], fill=dark, width=hand_width)
    draw.line([(cx, cy), right], fill=dark, width=hand_width, joint="curve")
    for x, y in (up, right):
        draw.ellipse(
            [
                x - hand_width / 2,
                y - hand_width / 2,
                x + hand_width / 2,
                y + hand_width / 2,
            ],
            fill=dark,
        )
    draw.ellipse(
        [cx - hand_width, cy - hand_width, cx + hand_width, cy + hand_width],
        fill=dark,
    )

    badge_x, badge_y = _point(cx, cy, ring * 0.80, 60)
    badge_r = PIXELS * (0.165 if white else 0.155)
    badge_box = [
        badge_x - badge_r,
        badge_y - badge_r,
        badge_x + badge_r,
        badge_y + badge_r,
    ]
    if white:
        # Contorno em vez de disco sólido: um disco viraria um borrão branco
        # depois de o Android aplicar o tint do ícone de notificação.
        draw.ellipse(badge_box, outline=WHITE, width=round(PIXELS * 0.035))
    else:
        draw.ellipse(badge_box, fill=accent)
    check = PIXELS * (0.072 if white else 0.066)
    check_width = round(PIXELS * (0.042 if white else 0.038))
    draw.line(
        [
            (badge_x - check * 0.85, badge_y + check * 0.05),
            (badge_x - check * 0.18, badge_y + check * 0.72),
            (badge_x + check, badge_y - check * 0.62),
        ],
        fill=WHITE if white else NAVY,
        width=check_width,
        joint="curve",
    )
    return canvas.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def _scaled(mark: Image.Image, fraction: float) -> Image.Image:
    side = round(SIZE * fraction)
    resized = mark.resize((side, side), Image.Resampling.LANCZOS)
    result = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    offset = (SIZE - side) // 2
    result.alpha_composite(resized, (offset, offset))
    return result


def _launcher(mark: Image.Image) -> Image.Image:
    background = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(background)
    radius = round(SIZE * 0.22)
    draw.rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=radius, fill=NAVY)
    background.alpha_composite(_scaled(mark, 0.76))
    return background


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    mark = _mark()
    launcher = _launcher(mark)
    launcher.save(OUT / "oktaponto_icon_1024.png")
    launcher.save(OUT / "oktaponto_preview.png")
    _scaled(mark, 0.64).save(OUT / "oktaponto_adaptive_foreground.png")
    _scaled(_mark(white=True), 0.82).save(
        OUT / "oktaponto_notification_white.png"
    )


if __name__ == "__main__":
    main()
