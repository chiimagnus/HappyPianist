"""Author a local HDR reflection map for R1; no photographs or third-party inputs.

From the repository root:
  python3 Packages/RealityKitContent/generate_recital_softboxes.py \
    HappyPianistAVP/Resources/RecitalSoftboxes.skybox/RecitalSoftboxes.hdr
"""

import math
from pathlib import Path
import sys

WIDTH, HEIGHT = 512, 256

# azimuth, elevation, width/height in radians, linear RGB of diffused softboxes
BOXES = (
    (-.65, .56, .31, .24, (3.1, 2.8, 2.45)),
    (1.55, .42, .27, .48, (1.25, 1.45, 1.75)),
    (-2.50, .89, .55, .24, (2.15, 2.1, 2.0)),
)


def write_reflection(path):
    with path.open("wb") as hdr:
        hdr.write(f"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y {HEIGHT} +X {WIDTH}\n".encode())
        for row in range(HEIGHT):
            elevation = math.pi * (.5 - (row + .5) / HEIGHT)
            sky = max(0, math.sin(elevation))
            scanline = []
            for column in range(WIDTH):
                azimuth = math.tau * ((column + .5) / WIDTH - .5)
                color = [.075 + .10 * sky] * 3
                for az, el, half_width, half_height, rgb in BOXES:
                    dx = math.remainder(azimuth - az, math.tau) * math.cos(elevation) / half_width
                    dy = (elevation - el) / half_height
                    falloff = math.exp(-.65 * (dx**4 + dy**4))
                    for i in range(3):
                        color[i] += rgb[i] * falloff
                mantissa, exponent = math.frexp(max(color))
                factor = 256 * mantissa / max(color)
                scanline.append((*[int(c * factor) for c in color], exponent + 128))
            # Radiance's literal scanline packets.
            hdr.write(bytes((2, 2, WIDTH >> 8, WIDTH & 255)))
            for channel in zip(*scanline):
                for offset in range(0, WIDTH, 128):
                    packet = channel[offset:offset + 128]
                    hdr.write(bytes((len(packet), *packet)))


if __name__ == "__main__":
    write_reflection(Path(sys.argv[1]))
