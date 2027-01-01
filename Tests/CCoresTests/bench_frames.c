/* Build with px_libretro_host.c and px_ring_buffer.c. Define PX_SEQUENTIAL for a pre-batch host. */
#define _POSIX_C_SOURCE 200809L
#include "px_libretro_host.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static double seconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec * 1e-9;
}

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    unsigned batch = (unsigned)atoi(argv[2]);
    if (batch != 1 && batch != 8) return 2;
    uint8_t rom[32768] = {0};
    rom[0x100] = 0xc3; rom[0x101] = 0x50; rom[0x102] = 0x01;
    memcpy(rom + 0x134, "PIXORA BENCH", 12);
    for (unsigned i = 0x134; i <= 0x14c; ++i) rom[0x14d] -= rom[i] + 1;
    /* Increment the background palette once per VBlank on a DMG. */
    const uint8_t loop[] = {
        0xf0,0x44, 0xfe,0x90, 0x20,0xfa, 0x04, 0x78, 0xe0,0x47,
        0xf0,0x44, 0xfe,0x90, 0x28,0xfa, 0x18,0xee
    };
    memcpy(rom + 0x150, loop, sizeof(loop));
    px_libretro_host_t *host = px_libretro_create(".", ".");
    px_ring_buffer_t *ring = px_ring_create(16384);
    char error[256] = {0};
    assert(host && ring && px_libretro_load_core(host, argv[1], error, sizeof(error)));
    assert(px_libretro_load_game(host, "bench.gb", rom, sizeof(rom)));
    uint32_t checksum = 0;
    unsigned changes = 0;
    uint32_t previous = 0;
    float left[1024], right[1024];
    for (int i = 0; i < 128; ++i) px_libretro_step_frame(host, NULL);
    const unsigned frames = 8192;
    double start = seconds();
    for (unsigned i = 0; i < frames; i += batch) {
#ifdef PX_SEQUENTIAL
        for (unsigned j = 0; j < batch; ++j) px_libretro_step_frame(host, j + 1 == batch ? ring : NULL);
#else
        px_libretro_step_frames(host, batch, ring);
#endif
        uint32_t w, h;
        const uint32_t *pixels = px_libretro_framebuffer(host, &w, &h);
        assert(pixels && w == 160 && h == 144);
        uint32_t pixel = pixels[(i * 11) % (w * h)];
        checksum = checksum * 33 + pixel;
        changes += pixel != previous;
        previous = pixel;
        while (px_ring_available_read(ring)) {
            size_t count = px_ring_read_float_planar(ring, left, right, 1024, 0.85f);
            checksum += (uint32_t)(int)(left[count - 1] * 32768);
        }
    }
    printf("%u frames, %u per batch: %.3f ms, checksum %08x, %u color changes\n",
           frames, batch, (seconds() - start) * 1000, checksum, changes);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
    return 0;
}
