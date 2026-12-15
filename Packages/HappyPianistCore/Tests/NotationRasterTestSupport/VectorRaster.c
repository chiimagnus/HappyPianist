#include "VectorRaster.h"
#include <arm_neon.h>
#include <string.h>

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

VectorChromaticInk vector_chromatic(const uint8_t *bytes, size_t pixelCount) {
    VectorChromaticInk result = {0};
    size_t i = 0;
    for (; pixelCount - i >= 16; i += 16) {
        uint8x16x4_t p = vld4q_u8(bytes + 4*i);
        uint8x16_t r = p.val[0], g = p.val[1], b = p.val[2];
        result.red += vaddlvq_u8(vqsubq_u8(r, vmaxq_u8(g, b)));
        result.green += vaddlvq_u8(vqsubq_u8(g, vmaxq_u8(r, b)));
        result.blue += vaddlvq_u8(vqsubq_u8(b, vmaxq_u8(r, g)));
        result.blueOverGreen += vaddlvq_u8(vqsubq_u8(b, g));
        result.yellow += vaddlvq_u8(vqsubq_u8(vminq_u8(r, g), b));
        result.cyan += vaddlvq_u8(vqsubq_u8(vminq_u8(g, b), r));
    }
    for (; i < pixelCount; i++) {
        const uint8_t *p = bytes + i*4;
        int r = p[0], g = p[1], b = p[2];
        int maxGB = g > b ? g : b, maxRB = r > b ? r : b, maxRG = r > g ? r : g;
        int minRG = r < g ? r : g, minGB = g < b ? g : b;
        if (r > maxGB) result.red += (size_t)(r - maxGB);
        if (g > maxRB) result.green += (size_t)(g - maxRB);
        if (b > maxRG) result.blue += (size_t)(b - maxRG);
        if (b > g) result.blueOverGreen += (size_t)(b - g);
        if (minRG > b) result.yellow += (size_t)(minRG - b);
        if (minGB > r) result.cyan += (size_t)(minGB - r);
    }
    return result;
}

// Preserve the original every-sixteenth-pixel sampling across row boundaries.
size_t vector_sampled_ink(const uint8_t *bytes, size_t pixelCount) {
    size_t count = 0;
    for (size_t i = 0; i < pixelCount; i += 16) {
        const uint8_t *p = bytes + i*4;
        count += p[0] < 250 || p[1] < 250 || p[2] < 250;
    }
    return count;
}

static inline uint8x16_t pixel_mask(uint8x16x4_t p, VectorPixelPredicate predicate, uint8_t contrast) {
    uint8x16_t r = p.val[0], g = p.val[1], b = p.val[2];
    const uint8x16_t threshold = vdupq_n_u8(contrast);
    switch (predicate) {
        case VectorPixelRedDominant: return vcgtq_u8(vqsubq_u8(r, vmaxq_u8(g, b)), threshold);
        case VectorPixelRedOverGreen: return vcgtq_u8(vqsubq_u8(r, g), threshold);
        case VectorPixelBlue: return vcgtq_u8(vqsubq_u8(b, vmaxq_u8(r, g)), threshold);
        case VectorPixelGreen: return vcgtq_u8(vqsubq_u8(g, vmaxq_u8(r, b)), threshold);
        case VectorPixelYellow: return vcgtq_u8(vqsubq_u8(vminq_u8(r, g), b), threshold);
        case VectorPixelCyan: return vcgtq_u8(vqsubq_u8(vminq_u8(g, b), r), threshold);
        case VectorPixelNeutralLight:
        case VectorPixelNeutralDark: {
            uint8x16_t neutral = vandq_u8(vcleq_u8(vabdq_u8(r, g), vdupq_n_u8(3)),
                vcleq_u8(vabdq_u8(g, b), vdupq_n_u8(3)));
            return vandq_u8(neutral, predicate == VectorPixelNeutralDark
                ? vcgtq_u8(r, vdupq_n_u8(20)) : vcltq_u8(r, vdupq_n_u8(235)));
        }
    }
    return vdupq_n_u8(0);
}

static inline int pixel_matches_scalar(const uint8_t *p, VectorPixelPredicate predicate, uint8_t contrast) {
    int r = p[0], g = p[1], b = p[2];
    switch (predicate) {
        case VectorPixelRedDominant: return r > g+contrast && r > b+contrast;
        case VectorPixelRedOverGreen: return r > g+contrast;
        case VectorPixelBlue: return b > r+contrast && b > g+contrast;
        case VectorPixelGreen: return g > r+contrast && g > b+contrast;
        case VectorPixelYellow: return r > b+contrast && g > b+contrast;
        case VectorPixelCyan: return g > r+contrast && b > r+contrast;
        case VectorPixelNeutralLight:
        case VectorPixelNeutralDark:
            return r-g <= 3 && g-r <= 3 && g-b <= 3 && b-g <= 3 &&
                (predicate == VectorPixelNeutralDark ? r > 20 : r < 235);
    }
    return 0;
}

VectorPixelMatches vector_pixel_matches(const uint8_t *bytes, size_t width,
    size_t height, size_t bytesPerRow, VectorPixelPredicate predicate, uint8_t contrast, size_t *indices) {
    VectorPixelMatches result = {0, width, height, -1, -1};
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = bytes + y * bytesPerRow;
        size_t x = 0;
        for (; width - x >= 16; x += 16) {
            uint8x16_t mask = pixel_mask(vld4q_u8(row + 4*x), predicate, contrast);
            if (!vmaxvq_u8(mask)) continue;
            uint8_t lanes[16];
            vst1q_u8(lanes, mask);
            size_t first = 0, last = 15;
            while (!lanes[first]) first++;
            while (!lanes[last]) last--;
            if (x+first < result.minX) result.minX = x+first;
            if ((ptrdiff_t)(x+last) > result.maxX) result.maxX = (ptrdiff_t)(x+last);
            if (y < result.minY) result.minY = y;
            result.maxY = (ptrdiff_t)y;
            if (indices) {
                for (size_t lane = first; lane <= last; lane++)
                    if (lanes[lane]) indices[result.count++] = y*width + x + lane;
            } else {
                result.count += vaddlvq_u8(vshrq_n_u8(mask, 7));
            }
        }
        for (; x < width; x++) {
            if (!pixel_matches_scalar(row + 4*x, predicate, contrast)) continue;
            if (indices) indices[result.count] = y*width+x;
            result.count++;
            if (x < result.minX) result.minX = x;
            if ((ptrdiff_t)x > result.maxX) result.maxX = (ptrdiff_t)x;
            if (y < result.minY) result.minY = y;
            result.maxY = (ptrdiff_t)y;
        }
    }
    return result;
}

static inline void include_dot(VectorPixelMatches *m, size_t y, size_t first, size_t last) {
    if (first < m->minX) m->minX = first;
    if ((ptrdiff_t)last > m->maxX) m->maxX = (ptrdiff_t)last;
    if (y < m->minY) m->minY = y;
    m->maxY = (ptrdiff_t)y;
}

static inline uint32_t load_rgba(const uint8_t *p) {
    uint32_t pixel;
    memcpy(&pixel, p, sizeof(pixel));
    return pixel;
}

VectorLayerComparison vector_compare_layers(const uint8_t *blank, const uint8_t *dots,
    const uint8_t *ledger, const uint8_t *combined, size_t width, size_t height) {
    VectorLayerComparison result = {{0, width, height, -1, -1}, 0, 0, 0, 0};
    int previousLedgerRow = 0;
    for (size_t y = 0; y < height; y++) {
        size_t x = 0, row = y * width * 4;
        int ledgerRow = 0;
        for (; width - x >= 4; x += 4) {
            size_t i = row + x * 4;
            uint32x4_t a = vreinterpretq_u32_u8(vld1q_u8(blank + i));
            uint32x4_t b = vreinterpretq_u32_u8(vld1q_u8(dots + i));
            uint32x4_t c = vreinterpretq_u32_u8(vld1q_u8(ledger + i));
            uint32x4_t d = vreinterpretq_u32_u8(vld1q_u8(combined + i));
            uint32x4_t dot = vmvnq_u32(vceqq_u32(a, b));
            uint32x4_t line = vmvnq_u32(vceqq_u32(a, c));
            uint32x4_t unexpected = vorrq_u32(vandq_u32(dot, line),
                vmvnq_u32(vceqq_u32(d, vbslq_u32(dot, b, c))));
            size_t n = vaddvq_u32(vshrq_n_u32(dot, 31));
            size_t l = vaddvq_u32(vshrq_n_u32(line, 31));
            result.dots.count += n;
            result.ledgerCount += l;
            result.unexpectedPixels += vaddvq_u32(vshrq_n_u32(unexpected, 31));
            ledgerRow |= l != 0;
            if (n) {
                uint32_t lanes[4]; vst1q_u32(lanes, dot);
                size_t first = 0, last = 3;
                while (!lanes[first]) first++;
                while (!lanes[last]) last--;
                include_dot(&result.dots, y, x + first, x + last);
            }
        }
        for (; x < width; x++) {
            size_t i = row + x * 4;
            uint32_t a = load_rgba(blank+i), b = load_rgba(dots+i);
            uint32_t c = load_rgba(ledger+i), d = load_rgba(combined+i);
            int dot = a != b, line = a != c;
            if (dot) { result.dots.count++; include_dot(&result.dots, y, x, x); }
            if (line) { result.ledgerCount++; ledgerRow = 1; }
            if ((dot && line) || d != (dot ? b : c)) result.unexpectedPixels++;
        }
        result.ledgerRows += ledgerRow;
        result.ledgerBands += ledgerRow && !previousLedgerRow;
        previousLedgerRow = ledgerRow;
    }
    return result;
}

VectorPrintPaperInk vector_print_paper(const uint8_t *bytes, size_t width, size_t height, size_t *lineStarts) {
    VectorPrintPaperInk result = {0};
    const uint8_t lanes[16] = {0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15};
    uint8x16_t indices = vld1q_u8(lanes);
    uint8x16_t even = vceqq_u8(vandq_u8(indices, vdupq_n_u8(1)), vdupq_n_u8(0));
    uint8x16_t threshold = vdupq_n_u8(30);
    int previousLine = 0;
    for (size_t y = 0; y < height; y++) {
        const uint8_t *row = bytes + y * width * 4;
        size_t x = 0, lineInk = 0;
        for (; width - x >= 16; x += 16) {
            uint8x16x4_t p = vld4q_u8(row + x * 4);
            uint8x16_t r = p.val[0], g = p.val[1], b = p.val[2];
            uint8x16_t red = vandq_u8(even, vcgtq_u8(vqsubq_u8(r, vmaxq_u8(g,b)), threshold));
            uint8x16_t blue = vandq_u8(even, vcgtq_u8(vqsubq_u8(b, vmaxq_u8(r,g)), threshold));
            uint8x16_t dark = vandq_u8(even, vcltq_u8(vmaxq_u8(r, vmaxq_u8(g,b)), vdupq_n_u8(245)));
            size_t rc = vaddlvq_u8(vshrq_n_u8(red,7));
            size_t bc = vaddlvq_u8(vshrq_n_u8(blue,7));
            lineInk += vaddlvq_u8(vshrq_n_u8(dark,7));
            result.red += rc;
            result.blue += bc;
            result.redX += rc*x + vaddlvq_u8(vandq_u8(red, indices));
            result.redY += rc*y;
            result.blueX += bc*x + vaddlvq_u8(vandq_u8(blue, indices));
            result.blueY += bc*y;
        }
        for (; x < width; x += 2) {
            const uint8_t *p = row + x*4;
            int r = p[0], g = p[1], b = p[2];
            if (r < 245 && g < 245 && b < 245) lineInk++;
            if (r > g+30 && r > b+30) { result.red++; result.redX += x; result.redY += y; }
            if (b > r+30 && b > g+30) { result.blue++; result.blueX += x; result.blueY += y; }
        }
        result.dark += lineInk;
        int isLine = lineInk > width / 10;
        if (isLine && !previousLine) lineStarts[result.lineCount++] = y;
        previousLine = isLine;
    }
    return result;
}
