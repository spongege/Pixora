#ifndef PX_NES_H
#define PX_NES_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "px_ring_buffer.h"

#ifdef __cplusplus
extern "C" {
#endif

#define PX_NES_WIDTH      256
#define PX_NES_HEIGHT     240
#define PX_NES_AUDIO_RATE 44100

typedef struct px_nes px_nes_t;

px_nes_t *px_nes_create(void);
void px_nes_destroy(px_nes_t *emu);

bool px_nes_load_rom(px_nes_t *emu, const uint8_t *data, size_t size);
void px_nes_reset(px_nes_t *emu);

/* Sets controller button mask (PX_BTN_*) for player 0 or 1 */
void px_nes_set_buttons(px_nes_t *emu, int player, uint32_t button_mask);

/* Runs one full NTSC frame (~60.0988Hz), renders BGRA8888 framebuffer and pushes stereo PCM. */
void px_nes_step_frame(px_nes_t *emu, px_ring_buffer_t *audio_ring);

const uint32_t *px_nes_framebuffer(const px_nes_t *emu);
uint8_t px_nes_mapper_id(const px_nes_t *emu);

/* Battery-backed PRG-RAM (8KB) */
const uint8_t *px_nes_sram_data(const px_nes_t *emu);
size_t px_nes_sram_size(const px_nes_t *emu);
bool px_nes_load_sram(px_nes_t *emu, const uint8_t *data, size_t size);
bool px_nes_sram_dirty(const px_nes_t *emu);
void px_nes_clear_sram_dirty(px_nes_t *emu);

/* Instant Save State serialization */
size_t px_nes_state_size(const px_nes_t *emu);
bool px_nes_save_state(const px_nes_t *emu, uint8_t *out_buf, size_t buf_size);
bool px_nes_load_state(px_nes_t *emu, const uint8_t *in_buf, size_t buf_size);

#ifdef __cplusplus
}
#endif

#endif /* PX_NES_H */
