#include "px_ring_buffer.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct px_ring_buffer {
    int16_t *data;       /* capacity_frames * 2 */
    size_t capacity;     /* power of two, in stereo frames */
    size_t mask;
    _Atomic size_t head; /* producer write index */
    _Atomic size_t tail; /* consumer read index */
};

static size_t next_pow2(size_t v) {
    if (v < 256) return 256;
    v--;
    v |= v >> 1;
    v |= v >> 2;
    v |= v >> 4;
    v |= v >> 8;
    v |= v >> 16;
    if (sizeof(size_t) > 4) {
        v |= v >> 32;
    }
    return v + 1;
}

px_ring_buffer_t *px_ring_create(size_t capacity_frames) {
    px_ring_buffer_t *rb = (px_ring_buffer_t *)calloc(1, sizeof(px_ring_buffer_t));
    if (!rb) return NULL;
    rb->capacity = next_pow2(capacity_frames);
    rb->mask = rb->capacity - 1;
    rb->data = (int16_t *)calloc(rb->capacity * 2, sizeof(int16_t));
    if (!rb->data) {
        free(rb);
        return NULL;
    }
    atomic_init(&rb->head, 0);
    atomic_init(&rb->tail, 0);
    return rb;
}

void px_ring_destroy(px_ring_buffer_t *rb) {
    if (!rb) return;
    free(rb->data);
    free(rb);
}

void px_ring_clear(px_ring_buffer_t *rb) {
    if (!rb) return;
    size_t h = atomic_load_explicit(&rb->head, memory_order_acquire);
    atomic_store_explicit(&rb->tail, h, memory_order_release);
}

size_t px_ring_available_read(const px_ring_buffer_t *rb) {
    if (!rb) return 0;
    size_t h = atomic_load_explicit(&rb->head, memory_order_acquire);
    size_t t = atomic_load_explicit(&rb->tail, memory_order_relaxed);
    return h - t;
}

size_t px_ring_available_write(const px_ring_buffer_t *rb) {
    if (!rb) return 0;
    size_t h = atomic_load_explicit(&rb->head, memory_order_relaxed);
    size_t t = atomic_load_explicit(&rb->tail, memory_order_acquire);
    return rb->capacity - (h - t);
}

size_t px_ring_write(px_ring_buffer_t *rb, const int16_t *stereo_samples, size_t frames) {
    if (!rb || !stereo_samples || frames == 0) return 0;
    size_t h = atomic_load_explicit(&rb->head, memory_order_relaxed);
    size_t t = atomic_load_explicit(&rb->tail, memory_order_acquire);
    size_t free_frames = rb->capacity - (h - t);
    size_t to_write = frames < free_frames ? frames : free_frames;
    if (to_write == 0) return 0;

    size_t idx = h & rb->mask;
    size_t first = rb->capacity - idx;
    if (first > to_write) first = to_write;

    memcpy(&rb->data[idx * 2], stereo_samples, first * 2 * sizeof(int16_t));
    if (to_write > first) {
        memcpy(&rb->data[0], &stereo_samples[first * 2], (to_write - first) * 2 * sizeof(int16_t));
    }

    atomic_store_explicit(&rb->head, h + to_write, memory_order_release);
    return to_write;
}

size_t px_ring_read_int16(px_ring_buffer_t *rb, int16_t *out_stereo, size_t frames) {
    if (!rb || !out_stereo || frames == 0) return 0;
    size_t h = atomic_load_explicit(&rb->head, memory_order_acquire);
    size_t t = atomic_load_explicit(&rb->tail, memory_order_relaxed);
    size_t avail = h - t;
    size_t to_read = frames < avail ? frames : avail;
    if (to_read == 0) return 0;

    size_t idx = t & rb->mask;
    size_t first = rb->capacity - idx;
    if (first > to_read) first = to_read;

    memcpy(out_stereo, &rb->data[idx * 2], first * 2 * sizeof(int16_t));
    if (to_read > first) {
        memcpy(&out_stereo[first * 2], &rb->data[0], (to_read - first) * 2 * sizeof(int16_t));
    }

    atomic_store_explicit(&rb->tail, t + to_read, memory_order_release);
    return to_read;
}

static void read_planar_span(const int16_t *samples, float *left, float *right,
                             size_t frames, float scale) {
    for (size_t i = 0; i < frames; ++i) {
        left[i] = samples[2 * i] * scale;
        right[i] = samples[2 * i + 1] * scale;
    }
}

size_t px_ring_read_float_planar(
    px_ring_buffer_t *rb,
    float *out_left,
    float *out_right,
    size_t frames,
    float gain
) {
    if (!rb || !out_left || !out_right || frames == 0) return 0;
    size_t h = atomic_load_explicit(&rb->head, memory_order_acquire);
    size_t t = atomic_load_explicit(&rb->tail, memory_order_relaxed);
    size_t avail = h - t;
    size_t to_read = frames < avail ? frames : avail;

    const float scale = (1.0f / 32768.0f) * gain;
    size_t start = t & rb->mask;
    size_t first = rb->capacity - start;
    if (first > to_read) first = to_read;
    read_planar_span(rb->data + 2 * start, out_left, out_right, first, scale);
    if (to_read > first)
        read_planar_span(rb->data, out_left + first, out_right + first, to_read - first, scale);
    if (frames > to_read) {
        memset(out_left + to_read, 0, (frames - to_read) * sizeof(float));
        memset(out_right + to_read, 0, (frames - to_read) * sizeof(float));
    }

    atomic_store_explicit(&rb->tail, t + to_read, memory_order_release);
    return to_read;
}
