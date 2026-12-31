#ifndef PX_GB_H
#define PX_GB_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "px_ring_buffer.h"

#ifdef __cplusplus
extern "C" {
#endif

#define PX_GB_WIDTH      160
#define PX_GB_HEIGHT     144
#define PX_GB_AUDIO_RATE 44100

typedef struct px_gb px_gb_t;

px_gb_t *px_gb_create(void);
void px_gb_destroy(px_gb_t *emu);

bool px_gb_load_rom(px_gb_t *emu, const uint8_t *data, size_t size);
void px_gb_reset(px_gb_t *emu);

/* Sets Player 1 standard Pixora button mask (PX_BTN_*) */
void px_gb_set_buttons(px_gb_t *emu, uint32_t button_mask);

/* Runs one full LCD frame (~59.73Hz), renders BGRA8888 framebuffer and pushes stereo PCM. */
void px_gb_step_frame(px_gb_t *emu, px_ring_buffer_t *audio_ring);

const uint32_t *px_gb_framebuffer(const px_gb_t *emu);
bool px_gb_is_cgb(const px_gb_t *emu);

/* Battery-backed SRAM access */
const uint8_t *px_gb_sram_data(const px_gb_t *emu);
size_t px_gb_sram_size(const px_gb_t *emu);
bool px_gb_load_sram(px_gb_t *emu, const uint8_t *data, size_t size);
bool px_gb_sram_dirty(const px_gb_t *emu);
void px_gb_clear_sram_dirty(px_gb_t *emu);

/* Instant Save State serialization */
size_t px_gb_state_size(const px_gb_t *emu);
bool px_gb_save_state(const px_gb_t *emu, uint8_t *out_buf, size_t buf_size);
bool px_gb_load_state(px_gb_t *emu, const uint8_t *in_buf, size_t buf_size);

#ifdef __cplusplus
}
#endif

#endif /* PX_GB_H */
