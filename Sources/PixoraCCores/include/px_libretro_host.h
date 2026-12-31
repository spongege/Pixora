#ifndef PX_LIBRETRO_HOST_H
#define PX_LIBRETRO_HOST_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "px_ring_buffer.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct px_libretro_host px_libretro_host_t;

typedef struct {
    char library_name[128];
    char library_version[64];
    char valid_extensions[256];
    bool need_fullpath;
    uint32_t video_width;
    uint32_t video_height;
    double fps;
    double sample_rate;
    double aspect_ratio;
} px_libretro_info_t;

px_libretro_host_t *px_libretro_create(const char *system_dir, const char *save_dir);
void px_libretro_destroy(px_libretro_host_t *host);

bool px_libretro_load_core(px_libretro_host_t *host, const char *dylib_path, char *err_buf, size_t err_size);
bool px_libretro_load_game(px_libretro_host_t *host, const char *rom_path, const uint8_t *data, size_t size);
void px_libretro_unload_game(px_libretro_host_t *host);
void px_libretro_reset(px_libretro_host_t *host);

void px_libretro_set_buttons(px_libretro_host_t *host, int player, uint32_t button_mask);
void px_libretro_step_frame(px_libretro_host_t *host, px_ring_buffer_t *audio_ring);

const uint32_t *px_libretro_framebuffer(const px_libretro_host_t *host, uint32_t *out_width, uint32_t *out_height);
void px_libretro_get_info(const px_libretro_host_t *host, px_libretro_info_t *out_info);

/* Battery SRAM */
const uint8_t *px_libretro_sram_data(const px_libretro_host_t *host);
size_t px_libretro_sram_size(const px_libretro_host_t *host);
bool px_libretro_load_sram(px_libretro_host_t *host, const uint8_t *data, size_t size);

/* Save states */
size_t px_libretro_state_size(const px_libretro_host_t *host);
bool px_libretro_save_state(const px_libretro_host_t *host, uint8_t *out_buf, size_t buf_size);
bool px_libretro_load_state(px_libretro_host_t *host, const uint8_t *in_buf, size_t buf_size);

/* Pure helper exposed for unit testing pixel conversion */
void px_libretro_convert_pixels(
    int pixel_format,
    const void *src,
    uint32_t width,
    uint32_t height,
    size_t pitch,
    uint32_t *dst_bgra
);

#ifdef __cplusplus
}
#endif

#endif /* PX_LIBRETRO_HOST_H */
