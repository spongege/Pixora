#include "nes_internal.h"
#include <stdlib.h>
#include <string.h>

px_nes_t *px_nes_create(void) {
    px_nes_t *emu = (px_nes_t *)calloc(1, sizeof(px_nes_t));
    if (!emu) return NULL;
    emu->s.magic = NES_STATE_MAGIC;
    emu->s.version = NES_STATE_VERSION;
    return emu;
}

void px_nes_destroy(px_nes_t *emu) {
    if (!emu) return;
    free(emu->prg_rom);
    free(emu->chr_rom);
    free(emu);
}

bool px_nes_load_rom(px_nes_t *emu, const uint8_t *data, size_t size) {
    if (!nes_load_ines(emu, data, size)) return false;
    px_nes_reset(emu);
    return true;
}

void px_nes_reset(px_nes_t *emu) {
    if (!emu) return;
    uint8_t saved_sram[NES_SRAM_SIZE];
    memcpy(saved_sram, emu->s.sram, NES_SRAM_SIZE);
    uint8_t mapper_id = emu->s.mapper.mapper_id;
    uint8_t mirror_mode = emu->s.mapper.mirror_mode;

    memset(&emu->s, 0, sizeof(emu->s));
    emu->s.magic = NES_STATE_MAGIC;
    emu->s.version = NES_STATE_VERSION;
    memcpy(emu->s.sram, saved_sram, NES_SRAM_SIZE);
    emu->s.mapper.mapper_id = mapper_id;
    emu->s.mapper.mirror_mode = mirror_mode;

    nes_mapper_reset(emu);
    nes_ppu_reset(emu);
    nes_apu_reset(emu);
    if (emu->prg_rom) {
        nes_cpu_reset(emu);
    }

    for (size_t i = 0; i < PX_NES_WIDTH * PX_NES_HEIGHT; ++i) {
        emu->framebuffer[i] = 0xFF000000u;
    }
}

void px_nes_set_buttons(px_nes_t *emu, int player, uint32_t button_mask) {
    if (!emu || player < 0 || player > 1) return;
    emu->buttons[player] = button_mask;
}

void px_nes_step_frame(px_nes_t *emu, px_ring_buffer_t *audio_ring) {
    if (!emu || !emu->prg_rom) return;
    emu->audio_frames = 0;
    emu->s.ppu.frame_done = false;

    /* Safety bound: one NTSC frame is ~29780 CPU cycles (~89342 PPU cycles) */
    uint32_t cpu_budget = 35000u;
    uint32_t ran = 0;

    while (!emu->s.ppu.frame_done && ran < cpu_budget) {
        uint32_t cyc = nes_cpu_step(emu);
        nes_ppu_step_cycles(emu, cyc * 3u);
        nes_apu_step(emu, cyc);
        ran += cyc;
    }

    if (audio_ring && emu->audio_frames > 0) {
        px_ring_write(audio_ring, emu->audio_buf, emu->audio_frames);
    }
}

const uint32_t *px_nes_framebuffer(const px_nes_t *emu) {
    return emu ? emu->framebuffer : NULL;
}

uint8_t px_nes_mapper_id(const px_nes_t *emu) {
    return emu ? emu->s.mapper.mapper_id : 0u;
}

const uint8_t *px_nes_sram_data(const px_nes_t *emu) {
    return emu ? emu->s.sram : NULL;
}

size_t px_nes_sram_size(const px_nes_t *emu) {
    return (emu && emu->has_battery) ? NES_SRAM_SIZE : 0u;
}

bool px_nes_load_sram(px_nes_t *emu, const uint8_t *data, size_t size) {
    if (!emu || !data || size == 0) return false;
    size_t n = size < NES_SRAM_SIZE ? size : NES_SRAM_SIZE;
    memcpy(emu->s.sram, data, n);
    emu->sram_dirty = false;
    return true;
}

bool px_nes_sram_dirty(const px_nes_t *emu) {
    return emu ? emu->sram_dirty : false;
}

void px_nes_clear_sram_dirty(px_nes_t *emu) {
    if (emu) emu->sram_dirty = false;
}

size_t px_nes_state_size(const px_nes_t *emu) {
    (void)emu;
    return sizeof(nes_state_t);
}

bool px_nes_save_state(const px_nes_t *emu, uint8_t *out_buf, size_t buf_size) {
    if (!emu || !out_buf || buf_size < sizeof(nes_state_t)) return false;
    memcpy(out_buf, &emu->s, sizeof(nes_state_t));
    return true;
}

bool px_nes_load_state(px_nes_t *emu, const uint8_t *in_buf, size_t buf_size) {
    if (!emu || !in_buf || buf_size < sizeof(nes_state_t)) return false;
    nes_state_t tmp;
    memcpy(&tmp, in_buf, sizeof(nes_state_t));
    if (tmp.magic != NES_STATE_MAGIC || tmp.version != NES_STATE_VERSION) return false;
    emu->s = tmp;
    emu->sram_dirty = true;
    return true;
}
