#include "VectorRaster.h"
#include <arm_neon.h>

// RGBA8 channels are interleaved. Saturating subtraction preserves the
// scalar strict positive-contrast predicates without integer underflow.
static inline uint8x16_t red_mask(uint8x16x4_t p, uint8_t threshold) {
    return vcgtq_u8(vqsubq_u8(p.val[0], vmaxq_u8(p.val[1], p.val[2])), vdupq_n_u8(threshold));
}

VectorCanvasInk vector_canvas(const uint8_t *bytes, size_t width, size_t height) {
    VectorCanvasInk result = {0, 0, 0, width, height, -1, -1};
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = bytes + y * width * 4;
        size_t x = 0;
        for (; width - x >= 16; x += 16) {
            uint8x16x4_t p = vld4q_u8(row + 4*x);
            uint8x16_t contrast = vqsubq_u8(p.val[0], vmaxq_u8(p.val[1], p.val[2]));
            uint8x16_t red = vcgtq_u8(contrast, vdupq_n_u8(20));
            uint8x16_t blue = vcgtq_u8(vqsubq_u8(p.val[2], vmaxq_u8(p.val[0], p.val[1])), vdupq_n_u8(20));
            result.redCoverage += vaddlvq_u8(contrast);
            result.red += vaddlvq_u8(vshrq_n_u8(red, 7));
            result.blue += vaddlvq_u8(vshrq_n_u8(blue, 7));
            if (vmaxvq_u8(red)) {
                uint8_t mask[16];
                vst1q_u8(mask, red);
                size_t first = 0, last = 15;
                while (!mask[first]) first++;
                while (!mask[last]) last--;
                if (x+first < result.minX) result.minX = x+first;
                if ((ptrdiff_t)(x+last) > result.maxX) result.maxX = (ptrdiff_t)(x+last);
                if (y < result.minY) result.minY = y;
                result.maxY = (ptrdiff_t)y;
            }
        }
        // The final partial vector is scanned without reading outside the row.
        for (; x < width; x++) {
            const uint8_t *p = row + 4*x;
            int r = p[0], g = p[1], b = p[2], maxGB = g > b ? g : b;
            if (r > maxGB) result.redCoverage += (size_t)(r-maxGB);
            if (r > g+20 && r > b+20) {
                result.red++;
                if (x < result.minX) result.minX = x;
                if ((ptrdiff_t)x > result.maxX) result.maxX = (ptrdiff_t)x;
                if (y < result.minY) result.minY = y;
                result.maxY = (ptrdiff_t)y;
            }
            if (b > r+20 && b > g+20) result.blue++;
        }
    }
    return result;
}

VectorPaperInk vector_paper(const uint8_t *bytes, size_t width, size_t height) {
    VectorPaperInk result = {0, 0, 0};
    int previousGreen = 0, previousMagenta = 0;
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = bytes + y * width * 4;
        size_t x = 0;
        int green = 0, magenta = 0;
        for (; width - x >= 16; x += 16) {
            uint8x16x4_t p = vld4q_u8(row + 4*x);
            result.red += vaddlvq_u8(vshrq_n_u8(red_mask(p,20),7));
            if (!green) green = vmaxvq_u8(vcgtq_u8(vqsubq_u8(p.val[1], vmaxq_u8(p.val[0], p.val[2])), vdupq_n_u8(40))) != 0;
            if (!magenta) magenta = vmaxvq_u8(vcgtq_u8(vqsubq_u8(vminq_u8(p.val[0], p.val[2]), p.val[1]), vdupq_n_u8(40))) != 0;
        }
        // The final partial vector is scanned without reading outside the row.
        for (; x < width; x++) {
            const uint8_t *p = row + 4*x;
            int r = p[0], g = p[1], b = p[2];
            if (r > g+20 && r > b+20) result.red++;
            if (g > r+40 && g > b+40) green = 1;
            if (r > g+40 && b > g+40) magenta = 1;
        }
        result.greenBands += green && !previousGreen;
        result.magentaBands += magenta && !previousMagenta;
        previousGreen = green; previousMagenta = magenta;
    }
    return result;
}
