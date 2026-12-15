#ifndef VECTOR_RASTER_H
#define VECTOR_RASTER_H
#include <stdint.h>
#include <stddef.h>

typedef struct {
    size_t red, blue, redCoverage;
    size_t minX, minY;
    ptrdiff_t maxX, maxY;
} VectorCanvasInk;

typedef struct {
    size_t red, greenBands, magentaBands;
} VectorPaperInk;

// Input is tightly packed RGBA8, width * height * 4 bytes.
typedef struct {
    size_t red, green, blue, blueOverGreen, yellow, cyan;
} VectorChromaticInk;

VectorChromaticInk vector_chromatic(const uint8_t *bytes, size_t pixelCount);
size_t vector_sampled_ink(const uint8_t *bytes, size_t pixelCount);
VectorCanvasInk vector_canvas(const uint8_t *bytes, size_t width, size_t height);
VectorPaperInk vector_paper(const uint8_t *bytes, size_t width, size_t height);
typedef enum {
    VectorPixelRedDominant,
    VectorPixelRedOverGreen,
    VectorPixelBlue,
    VectorPixelGreen,
    VectorPixelYellow,
    VectorPixelCyan,
    VectorPixelNeutralLight,
    VectorPixelNeutralDark
} VectorPixelPredicate;

typedef struct {
    size_t count, minX, minY;
    ptrdiff_t maxX, maxY;
} VectorPixelMatches;

// Scans only the logical pixels (not row padding). Optional indices have
// space for count entries and are returned in exact row-major pixel order.
VectorPixelMatches vector_pixel_matches(const uint8_t *bytes, size_t width,
    size_t height, size_t bytesPerRow, VectorPixelPredicate predicate, uint8_t contrast, size_t *indices);
typedef struct {
    VectorPixelMatches dots;
    size_t ledgerCount, ledgerRows, ledgerBands, unexpectedPixels;
} VectorLayerComparison;

// Exact RGBA equality against the blank and independent layer controls.
VectorLayerComparison vector_compare_layers(const uint8_t *blank, const uint8_t *dots,
    const uint8_t *ledger, const uint8_t *combined, size_t width, size_t height);
typedef struct {
    size_t red, blue, dark, redX, redY, blueX, blueY, lineCount;
} VectorPrintPaperInk;

// Preserve the print-layout probe's even-column sampling and exact thresholds.
// lineStarts has room for height entries.
VectorPrintPaperInk vector_print_paper(const uint8_t *bytes, size_t width, size_t height, size_t *lineStarts);
#include "MetronomeRaster.h"
#endif
