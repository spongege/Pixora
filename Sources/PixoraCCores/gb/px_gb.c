#include "gb_internal.h"
#include <stdlib.h>
#include <string.h>

static void gb_parse_cart_header(px_gb_t *emu) {
    uint8_t cart_type = (emu->rom_size > 0x147u) ? emu->rom[0x147u] : 0u;
    uint8_t ram_code  = (emu->rom_size > 0x149u) ? emu->rom[0x149u] : 0u;
    uint8_t cgb_flag  = (emu->rom_size > 0x143u) ? emu->rom[0x143u] : 0u;

    emu->s.is_cgb = (cgb_flag == 0x80u || cgb_flag == 0xC0u);
    emu->has_battery = false;

    switch (cart_type) {
    case 0x01: case 0x02:
        emu->s.mbc_type = GB_MBC_1; break;
    case 0x03:
        emu->s.mbc_type = GB_MBC_1; emu->has_battery = true; break;
    case 0x05:
        emu->s.mbc_type = GB_MBC_2; break;
    case 0x06:
        emu->s.mbc_type = GB_MBC_2; emu->has_battery = true; break;
    case 0x0F: case 0x10: case 0x13:
        emu->s.mbc_type = GB_MBC_3; emu->has_battery = true; break;
    case 0x11: case 0x12:
        emu->s.mbc_type = GB_MBC_3; break;
    case 0x19: case 0x1A: case 0x1C: case 0x1D:
        emu->s.mbc_type = GB_MBC_5; break;
    case 0x1B: case 0x1E:
        emu->s.mbc_type = GB_MBC_5; emu->has_battery = true; break;
    default:
        emu->s.mbc_type = GB_MBC_NONE; break;
    }

    size_t ram_bytes = 0;
    if (emu->s.mbc_type == GB_MBC_2) {
        ram_bytes = 512u;
    } else {
        switch (ram_code) {
        case 0x01: ram_bytes = 2048u; break;
        case 0x02: ram_bytes = 8192u; break;
        case 0x03: ram_bytes = 32768u; break;
        case 0x04: ram_bytes = 131072u; break;
        case 0x05: ram_bytes = 65536u; break;
        default:   ram_bytes = 0; break;
        }
    }

    free(emu->sram);
    emu->sram = NULL;
    emu->sram_size = 0;
    if (ram_bytes > 0) {
        emu->sram = (uint8_t *)calloc(1, ram_bytes);
        if (emu->sram) {
            emu->sram_size = ram_bytes;
        }
    }
    emu->sram_dirty = false;
}

px_gb_t *px_gb_create(void) {
    px_gb_t *emu = (px_gb_t *)calloc(1, sizeof(px_gb_t));
    if (!emu) return NULL;
    px_gb_reset(emu);
    return emu;
}

void px_gb_destroy(px_gb_t *emu) {
    if (!emu) return;
    free(emu->rom);
    free(emu->sram);
    free(emu);
}

bool px_gb_load_rom(px_gb_t *emu, const uint8_t *data, size_t size) {
    if (!emu || !data || size < 0x150u) return false;

    size_t aligned_size = ((size + 0x3FFFu) / 0x4000u) * 0x4000u;
    if (aligned_size < 0x8000u) aligned_size = 0x8000u;

    uint8_t *buf = (uint8_t *)malloc(aligned_size);
    if (!buf) return false;
    memset(buf, 0xFF, aligned_size);
    memcpy(buf, data, size);

    free(emu->rom);
    emu->rom = buf;
    emu->rom_size = aligned_size;
    emu->rom_bank_count = (uint16_t)(aligned_size / 0x4000u);

    gb_parse_cart_header(emu);
    px_gb_reset(emu);
    return true;
}

void px_gb_reset(px_gb_t *emu) {
    if (!emu) return;
    bool is_cgb = emu->s.is_cgb;
    uint8_t mbc_type = emu->s.mbc_type;

    memset(&emu->s, 0, sizeof(emu->s));
    emu->s.magic = GB_STATE_MAGIC;
    emu->s.version = GB_STATE_VERSION;
    emu->s.is_cgb = is_cgb;
    emu->s.mbc_type = mbc_type;

    /* Post-boot-ROM register state (DMG vs CGB) */
    emu->s.a = is_cgb ? 0x11u : 0x01u;
    emu->s.f = 0xB0u;
    emu->s.b = 0x00u;
    emu->s.c = 0x13u;
    emu->s.d = 0x00u;
    emu->s.e = 0xD8u;
    emu->s.h = 0x01u;
    emu->s.l = 0x4Du;
    emu->s.sp = 0xFFFEu;
    emu->s.pc = 0x0100u;

    emu->s.rom_bank = 1u;
    emu->s.wram_bank = 1u;
    emu->s.io[0x00] = 0xCFu; /* JOYP */
    emu->s.io[0x05] = 0x00u; /* TIMA */
    emu->s.io[0x06] = 0x00u; /* TMA */
    emu->s.io[0x07] = 0xF8u; /* TAC */
    emu->s.io[0x40] = 0x91u; /* LCDC */
    emu->s.io[0x41] = 0x85u; /* STAT */
    emu->s.io[0x47] = 0xFCu; /* BGP */
    emu->s.io[0x48] = 0xFFu; /* OBP0 */
    emu->s.io[0x49] = 0xFFu; /* OBP1 */

    /* Initialize CGB default white BG palettes */
    memset(emu->s.bg_pal_raw, 0xFF, sizeof(emu->s.bg_pal_raw));
    memset(emu->s.obj_pal_raw, 0xFF, sizeof(emu->s.obj_pal_raw));
    gb_apu_reset(emu);

    for (size_t i = 0; i < PX_GB_WIDTH * PX_GB_HEIGHT; ++i) {
        emu->framebuffer[i] = 0xFFE0F0D0u;
    }
}

void px_gb_set_buttons(px_gb_t *emu, uint32_t button_mask) {
    if (!emu) return;
    uint32_t newly_pressed = button_mask & ~emu->buttons;
    emu->buttons = button_mask;
    if (newly_pressed & (PX_BTN_UP | PX_BTN_DOWN | PX_BTN_LEFT | PX_BTN_RIGHT |
                         PX_BTN_A | PX_BTN_B | PX_BTN_START | PX_BTN_SELECT)) {
        gb_request_irq(emu, GB_IRQ_JOYPAD);
    }
}

void px_gb_step_frame(px_gb_t *emu, px_ring_buffer_t *audio_ring) {
    if (!emu || !emu->rom) return;
    emu->audio_frames = 0;

    uint32_t elapsed = 0;
    while (elapsed < GB_CYCLES_PER_FRAME) {
        uint32_t cpu_cycles = gb_cpu_step(emu);
        gb_timer_step(emu, cpu_cycles);

        /* PPU and APU always run at base 4.194MHz clock */
        uint32_t base_cycles = emu->s.double_speed ? (cpu_cycles >> 1) : cpu_cycles;
        if (base_cycles == 0) base_cycles = 2;

        gb_ppu_step(emu, base_cycles);
        gb_apu_step(emu, base_cycles);
        elapsed += base_cycles;
    }

    if (audio_ring && emu->audio_frames > 0) {
        px_ring_write(audio_ring, emu->audio_buf, emu->audio_frames);
    }
}

const uint32_t *px_gb_framebuffer(const px_gb_t *emu) {
    return emu ? emu->framebuffer : NULL;
}

bool px_gb_is_cgb(const px_gb_t *emu) {
    return emu ? emu->s.is_cgb : false;
}

const uint8_t *px_gb_sram_data(const px_gb_t *emu) {
    return emu ? emu->sram : NULL;
}

size_t px_gb_sram_size(const px_gb_t *emu) {
    return emu ? emu->sram_size : 0;
}

bool px_gb_load_sram(px_gb_t *emu, const uint8_t *data, size_t size) {
    if (!emu || !emu->sram || !data || size == 0) return false;
    size_t n = size < emu->sram_size ? size : emu->sram_size;
    memcpy(emu->sram, data, n);
    emu->sram_dirty = false;
    return true;
}

bool px_gb_sram_dirty(const px_gb_t *emu) {
    return emu ? emu->sram_dirty : false;
}

void px_gb_clear_sram_dirty(px_gb_t *emu) {
    if (emu) emu->sram_dirty = false;
}

size_t px_gb_state_size(const px_gb_t *emu) {
    if (!emu) return 0;
    return sizeof(gb_state_t) + sizeof(uint32_t) + emu->sram_size;
}

bool px_gb_save_state(const px_gb_t *emu, uint8_t *out_buf, size_t buf_size) {
    if (!emu || !out_buf) return false;
    size_t needed = px_gb_state_size(emu);
    if (buf_size < needed) return false;

    memcpy(out_buf, &emu->s, sizeof(gb_state_t));
    uint32_t sram_len = (uint32_t)emu->sram_size;
    memcpy(out_buf + sizeof(gb_state_t), &sram_len, sizeof(uint32_t));
    if (emu->sram && emu->sram_size > 0) {
        memcpy(out_buf + sizeof(gb_state_t) + sizeof(uint32_t), emu->sram, emu->sram_size);
    }
    return true;
}

bool px_gb_load_state(px_gb_t *emu, const uint8_t *in_buf, size_t buf_size) {
    if (!emu || !in_buf || buf_size < sizeof(gb_state_t) + sizeof(uint32_t)) return false;

    gb_state_t tmp;
    memcpy(&tmp, in_buf, sizeof(gb_state_t));
    if (tmp.magic != GB_STATE_MAGIC || tmp.version != GB_STATE_VERSION) return false;

    uint32_t sram_len = 0;
    memcpy(&sram_len, in_buf + sizeof(gb_state_t), sizeof(uint32_t));
    if (buf_size < sizeof(gb_state_t) + sizeof(uint32_t) + (size_t)sram_len) return false;

    emu->s = tmp;
    if (emu->sram && emu->sram_size > 0 && sram_len > 0) {
        size_t n = (size_t)sram_len < emu->sram_size ? (size_t)sram_len : emu->sram_size;
        memcpy(emu->sram, in_buf + sizeof(gb_state_t) + sizeof(uint32_t), n);
        emu->sram_dirty = true;
    }
    return true;
}
