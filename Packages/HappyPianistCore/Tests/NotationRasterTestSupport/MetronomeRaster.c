#include "MetronomeRaster.h"
#include <arm_neon.h>

static inline uint8x16_t red_mask(uint8x16x4_t p) {
    return vcgtq_u8(vqsubq_u8(p.val[0], vmaxq_u8(p.val[1], p.val[2])), vdupq_n_u8(30));
}

static inline void include_bounds(MetronomeRasterBounds *bounds, size_t first, size_t last, size_t y) {
    if (first < bounds->minX) bounds->minX = first;
    if ((ptrdiff_t)last > bounds->maxX) bounds->maxX = (ptrdiff_t)last;
    if (y < bounds->minY) bounds->minY = y;
    bounds->maxY = (ptrdiff_t)y;
}

MetronomeRasterInk metronome_raster(const uint8_t *bytes, size_t width, size_t height,
                                    size_t *longestRuns, size_t *staffRows) {
    MetronomeRasterInk result = {0, {width, height, -1, -1}, {width, height, -1, -1}};
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = bytes + y * width * 4;
        size_t x = 0, run = 0, longest = 0, neutral = 0;
        for (; width - x >= 16; x += 16) {
            uint8x16x4_t p = vld4q_u8(row + 4*x);
            uint8x16_t r = p.val[0], g = p.val[1], b = p.val[2];
            uint8x16_t red = red_mask(p);
            uint8x16_t blue = vcgtq_u8(vqsubq_u8(b, vmaxq_u8(r, g)), vdupq_n_u8(30));
            uint8x16_t brightest = vmaxq_u8(r, vmaxq_u8(g, b));
            uint8x16_t darkest = vminq_u8(r, vminq_u8(g, b));
            uint8x16_t gray = vandq_u8(vcltq_u8(brightest, vdupq_n_u8(254)),
                                       vcleq_u8(vsubq_u8(brightest, darkest), vdupq_n_u8(3)));
            neutral += vaddlvq_u8(vshrq_n_u8(gray, 7));
            size_t redCount = vaddlvq_u8(vshrq_n_u8(red, 7));
            result.red += redCount;
            if (!redCount) {
                run = 0;
            } else if (redCount == 16) {
                include_bounds(&result.redBounds, x, x+15, y);
                run += 16;
                if (run > longest) longest = run;
            } else {
                uint8_t mask[16];
                vst1q_u8(mask, red);
                for (size_t i = 0; i < 16; i++) {
                    if (mask[i]) {
                        include_bounds(&result.redBounds, x+i, x+i, y);
                        run++;
                        if (run > longest) longest = run;
                    } else { run = 0; }
                }
            }
            if (vmaxvq_u8(blue)) {
                uint8_t mask[16];
                vst1q_u8(mask, blue);
                size_t first = 0, last = 15;
                while (!mask[first]) first++;
                while (!mask[last]) last--;
                include_bounds(&result.blueBounds, x+first, x+last, y);
            }
        }
        // Preserve the partial row without reading outside the buffer.
        for (; x < width; x++) {
            const uint8_t *p = row + 4*x;
            int r = p[0], g = p[1], b = p[2];
            int brightest = r > g ? r : g, darkest = r < g ? r : g;
            if (b > brightest) brightest = b;
            if (b < darkest) darkest = b;
            if (r > g+30 && r > b+30) {
                result.red++;
                include_bounds(&result.redBounds, x, x, y);
                run++;
                if (run > longest) longest = run;
            } else { run = 0; }
            if (brightest < 254 && brightest-darkest <= 3) neutral++;
            if (b > r+30 && b > g+30) include_bounds(&result.blueBounds, x, x, y);
        }
        longestRuns[y] = longest;
        staffRows[y] = neutral;
    }
    return result;
}

size_t metronome_red_indices(const uint8_t *bytes, size_t pixelCount,
                             size_t *indices, size_t capacity) {
    size_t count = 0, i = 0;
    for (; pixelCount-i >= 16; i += 16) {
        uint8x16_t red = red_mask(vld4q_u8(bytes + 4*i));
        if (!vmaxvq_u8(red)) continue;
        uint8_t mask[16];
        vst1q_u8(mask, red);
        for (size_t j = 0; j < 16; j++) {
            if (mask[j]) {
                if (count < capacity) indices[count] = i+j;
                count++;
            }
        }
    }
    for (; i < pixelCount; i++) {
        const uint8_t *p = bytes + 4*i;
        if ((int)p[0] > (int)p[1]+30 && (int)p[0] > (int)p[2]+30) {
            if (count < capacity) indices[count] = i;
            count++;
        }
    }
    return count;
}
