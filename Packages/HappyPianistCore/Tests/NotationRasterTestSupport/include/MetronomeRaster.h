#ifndef METRONOME_RASTER_H
#define METRONOME_RASTER_H
#include <stddef.h>
#include <stdint.h>

typedef struct {
    size_t minX, minY;
    ptrdiff_t maxX, maxY;
} MetronomeRasterBounds;

typedef struct {
    size_t red;
    MetronomeRasterBounds redBounds, blueBounds;
} MetronomeRasterInk;

// Tightly packed RGBA8. Both row arrays contain height entries.
MetronomeRasterInk metronome_raster(const uint8_t *bytes, size_t width, size_t height,
                                    size_t *longestRuns, size_t *staffRows);
// Return the number of matching pixels, writing at most capacity row-major indices.
size_t metronome_red_indices(const uint8_t *bytes, size_t pixelCount,
                             size_t *indices, size_t capacity);
#endif
