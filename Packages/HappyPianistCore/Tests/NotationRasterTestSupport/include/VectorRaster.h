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
VectorCanvasInk vector_canvas(const uint8_t *bytes, size_t width, size_t height);
VectorPaperInk vector_paper(const uint8_t *bytes, size_t width, size_t height);
#endif
