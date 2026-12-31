#ifndef PX_CHIP8_H
#define PX_CHIP8_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "px_ring_buffer.h"

#ifdef __cplusplus
extern "C" {
#endif

#define PX_CHIP8_WIDTH  128
#define PX_CHIP8_HEIGHT 64

typedef struct px_chip8 px_chip8_t;

px_chip8_t *px_chip8_create(void);
void px_chip8_destroy(px_chip8_t *emu);

bool px_chip8_load_rom(px_chip8_t *emu, const uint8_t *data, size_t size);
void px_chip8_reset(px_chip8_t *emu);

/* Maps standard Pixora button mask (PX_BTN_*) to CHIP-8 keypad */
void px_chip8_set_buttons(px_chip8_t *emu, uint32_t button_mask);
void px_chip8_set_key(px_chip8_t *emu, uint8_t hex_key, bool pressed);

/* Advances one 60Hz frame, updates BGRA8888 framebuffer and pushes audio to ring buffer. */
void px_chip8_step_frame(px_chip8_t *emu, px_ring_buffer_t *audio_ring);

const uint32_t *px_chip8_framebuffer(const px_chip8_t *emu);

size_t px_chip8_state_size(const px_chip8_t *emu);
bool px_chip8_save_state(const px_chip8_t *emu, uint8_t *out_buf, size_t buf_size);
bool px_chip8_load_state(px_chip8_t *emu, const uint8_t *in_buf, size_t buf_size);

#ifdef __cplusplus
}
#endif

#endif /* PX_CHIP8_H */
