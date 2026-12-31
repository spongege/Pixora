#ifndef PX_RING_BUFFER_H
#define PX_RING_BUFFER_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct px_ring_buffer px_ring_buffer_t;

/* Creates a lock-free SPSC stereo Int16 ring buffer. capacity_frames is rounded up to power of 2. */
px_ring_buffer_t *px_ring_create(size_t capacity_frames);
void px_ring_destroy(px_ring_buffer_t *rb);
void px_ring_clear(px_ring_buffer_t *rb);

/* Writes up to `frames` interleaved stereo (L,R) int16 samples. Returns frames written. */
size_t px_ring_write(px_ring_buffer_t *rb, const int16_t *stereo_samples, size_t frames);

/* Reads up to `frames` stereo frames as deinterleaved Float32 (-1..1) with volume gain. Returns frames read. */
size_t px_ring_read_float_planar(
    px_ring_buffer_t *rb,
    float *out_left,
    float *out_right,
    size_t frames,
    float gain
);

/* Reads up to `frames` interleaved stereo int16 samples. Returns frames read. */
size_t px_ring_read_int16(px_ring_buffer_t *rb, int16_t *out_stereo, size_t frames);

size_t px_ring_available_read(const px_ring_buffer_t *rb);
size_t px_ring_available_write(const px_ring_buffer_t *rb);

#ifdef __cplusplus
}
#endif

#endif /* PX_RING_BUFFER_H */
