#include "px_chip8.h"
#include "PixoraCCores.h"
#include <stdlib.h>
#include <string.h>

#define CHIP8_STATE_MAGIC 0x38504843u /* "CHP8" */
#define CHIP8_STATE_VER   1u
#define CHIP8_AUDIO_RATE  44100
#define CHIP8_FRAME_SAMPLES (CHIP8_AUDIO_RATE / 60)

static const uint8_t k_chip8_font[80] = {
    0xF0, 0x90, 0x90, 0x90, 0xF0, /* 0 */
    0x20, 0x60, 0x20, 0x20, 0x70, /* 1 */
    0xF0, 0x10, 0xF0, 0x80, 0xF0, /* 2 */
    0xF0, 0x10, 0xF0, 0x10, 0xF0, /* 3 */
    0x90, 0x90, 0xF0, 0x10, 0x10, /* 4 */
    0xF0, 0x80, 0xF0, 0x10, 0xF0, /* 5 */
    0xF0, 0x80, 0xF0, 0x90, 0xF0, /* 6 */
    0xF0, 0x10, 0x20, 0x40, 0x40, /* 7 */
    0xF0, 0x90, 0xF0, 0x90, 0xF0, /* 8 */
    0xF0, 0x90, 0xF0, 0x10, 0xF0, /* 9 */
    0xF0, 0x90, 0xF0, 0x90, 0x90, /* A */
    0xE0, 0x90, 0xE0, 0x90, 0xE0, /* B */
    0xF0, 0x80, 0x80, 0x80, 0xF0, /* C */
    0xE0, 0x90, 0x90, 0x90, 0xE0, /* D */
    0xF0, 0x80, 0xF0, 0x80, 0xF0, /* E */
    0xF0, 0x80, 0xF0, 0x80, 0x80  /* F */
};

typedef struct {
    uint32_t magic;
    uint32_t version;
    uint8_t memory[4096];
    uint8_t v[16];
    uint8_t rpl[8];
    uint16_t reg_i;
    uint16_t pc;
    uint16_t stack[16];
    uint8_t sp;
    uint8_t delay_timer;
    uint8_t sound_timer;
    uint8_t hires;
    uint8_t pixels[PX_CHIP8_WIDTH * PX_CHIP8_HEIGHT];
    uint32_t rng_state;
    uint32_t tone_phase;
} chip8_core_state_t;

struct px_chip8 {
    chip8_core_state_t s;
    uint8_t rom_backup[4096 - 0x200];
    size_t rom_size;
    uint8_t keys[16];
    uint32_t framebuffer[PX_CHIP8_WIDTH * PX_CHIP8_HEIGHT];
};

static uint8_t chip8_rand(px_chip8_t *emu) {
    uint32_t x = emu->s.rng_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    emu->s.rng_state = x;
    return (uint8_t)(x & 0xFF);
}

static void chip8_render_fb(px_chip8_t *emu) {
    /* Warm retro amber/phosphor palette in BGRA8888 (little-endian 0xAARRGGBB) */
    const uint32_t bg_col = 0xFF121619u;
    const uint32_t fg_col = 0xFFF5C542u;

    if (emu->s.hires) {
        for (int i = 0; i < PX_CHIP8_WIDTH * PX_CHIP8_HEIGHT; ++i) {
            emu->framebuffer[i] = emu->s.pixels[i] ? fg_col : bg_col;
        }
    } else {
        for (int y = 0; y < 32; ++y) {
            for (int x = 0; x < 64; ++x) {
                uint32_t c = emu->s.pixels[y * PX_CHIP8_WIDTH + x] ? fg_col : bg_col;
                int dy = y * 2;
                int dx = x * 2;
                emu->framebuffer[dy * PX_CHIP8_WIDTH + dx] = c;
                emu->framebuffer[dy * PX_CHIP8_WIDTH + dx + 1] = c;
                emu->framebuffer[(dy + 1) * PX_CHIP8_WIDTH + dx] = c;
                emu->framebuffer[(dy + 1) * PX_CHIP8_WIDTH + dx + 1] = c;
            }
        }
    }
}

px_chip8_t *px_chip8_create(void) {
    px_chip8_t *emu = (px_chip8_t *)calloc(1, sizeof(px_chip8_t));
    if (!emu) return NULL;
    emu->s.magic = CHIP8_STATE_MAGIC;
    emu->s.version = CHIP8_STATE_VER;
    emu->s.rng_state = 0x24635342u;
    px_chip8_reset(emu);
    return emu;
}

void px_chip8_destroy(px_chip8_t *emu) {
    free(emu);
}

void px_chip8_reset(px_chip8_t *emu) {
    if (!emu) return;
    memset(&emu->s, 0, sizeof(emu->s));
    emu->s.magic = CHIP8_STATE_MAGIC;
    emu->s.version = CHIP8_STATE_VER;
    emu->s.pc = 0x200;
    emu->s.rng_state = 0x24635342u;
    memcpy(&emu->s.memory[0x50], k_chip8_font, sizeof(k_chip8_font));
    if (emu->rom_size > 0) {
        memcpy(&emu->s.memory[0x200], emu->rom_backup, emu->rom_size);
    }
    chip8_render_fb(emu);
}

bool px_chip8_load_rom(px_chip8_t *emu, const uint8_t *data, size_t size) {
    if (!emu || !data || size == 0 || size > (4096 - 0x200)) {
        return false;
    }
    memcpy(emu->rom_backup, data, size);
    emu->rom_size = size;
    px_chip8_reset(emu);
    return true;
}

void px_chip8_set_key(px_chip8_t *emu, uint8_t hex_key, bool pressed) {
    if (!emu || hex_key >= 16) return;
    emu->keys[hex_key] = pressed ? 1 : 0;
}

void px_chip8_set_buttons(px_chip8_t *emu, uint32_t m) {
    if (!emu) return;
    memset(emu->keys, 0, sizeof(emu->keys));
    if (m & PX_BTN_UP)     { emu->keys[0x2] = 1; emu->keys[0x1] = 1; }
    if (m & PX_BTN_DOWN)   { emu->keys[0x8] = 1; emu->keys[0x4] = 1; }
    if (m & PX_BTN_LEFT)   { emu->keys[0x4] = 1; emu->keys[0x7] = 1; }
    if (m & PX_BTN_RIGHT)  { emu->keys[0x6] = 1; emu->keys[0x9] = 1; }
    if (m & PX_BTN_A)      { emu->keys[0x5] = 1; emu->keys[0xE] = 1; }
    if (m & PX_BTN_B)      { emu->keys[0x0] = 1; emu->keys[0xF] = 1; }
    if (m & PX_BTN_START)  { emu->keys[0xA] = 1; }
    if (m & PX_BTN_SELECT) { emu->keys[0xB] = 1; }
}

static void chip8_step_opcode(px_chip8_t *emu) {
    chip8_core_state_t *s = &emu->s;
    if (s->pc > 4094) s->pc = 0x200;
    uint16_t op = ((uint16_t)s->memory[s->pc] << 8) | s->memory[s->pc + 1];
    s->pc += 2;

    uint16_t nnn = op & 0x0FFFu;
    uint8_t nn = (uint8_t)(op & 0x00FFu);
    uint8_t n = (uint8_t)(op & 0x000Fu);
    uint8_t x = (uint8_t)((op >> 8) & 0x0Fu);
    uint8_t y = (uint8_t)((op >> 4) & 0x0Fu);

    switch (op & 0xF000u) {
    case 0x0000:
        if (op == 0x00E0) {
            memset(s->pixels, 0, sizeof(s->pixels));
        } else if (op == 0x00EE) {
            if (s->sp > 0) s->pc = s->stack[--s->sp];
        } else if (op == 0x00FE) {
            s->hires = 0;
        } else if (op == 0x00FF) {
            s->hires = 1;
        } else if ((op & 0xFFF0u) == 0x00C0u) {
            /* Scroll down N lines */
            int rows = n;
            int h = s->hires ? 64 : 32;
            for (int row = h - 1; row >= 0; --row) {
                for (int col = 0; col < PX_CHIP8_WIDTH; ++col) {
                    s->pixels[row * PX_CHIP8_WIDTH + col] =
                        (row >= rows) ? s->pixels[(row - rows) * PX_CHIP8_WIDTH + col] : 0;
                }
            }
        }
        break;
    case 0x1000: s->pc = nnn; break;
    case 0x2000:
        if (s->sp < 16) s->stack[s->sp++] = s->pc;
        s->pc = nnn;
        break;
    case 0x3000: if (s->v[x] == nn) s->pc += 2; break;
    case 0x4000: if (s->v[x] != nn) s->pc += 2; break;
    case 0x5000: if (s->v[x] == s->v[y]) s->pc += 2; break;
    case 0x6000: s->v[x] = nn; break;
    case 0x7000: s->v[x] = (uint8_t)(s->v[x] + nn); break;
    case 0x8000:
        switch (n) {
        case 0x0: s->v[x] = s->v[y]; break;
        case 0x1: s->v[x] |= s->v[y]; break;
        case 0x2: s->v[x] &= s->v[y]; break;
        case 0x3: s->v[x] ^= s->v[y]; break;
        case 0x4: {
            uint16_t sum = (uint16_t)s->v[x] + (uint16_t)s->v[y];
            s->v[x] = (uint8_t)sum;
            s->v[0xF] = sum > 0xFF ? 1 : 0;
            break;
        }
        case 0x5: {
            uint8_t borrow = s->v[x] >= s->v[y] ? 1 : 0;
            s->v[x] = (uint8_t)(s->v[x] - s->v[y]);
            s->v[0xF] = borrow;
            break;
        }
        case 0x6: {
            uint8_t lsb = s->v[x] & 1u;
            s->v[x] >>= 1;
            s->v[0xF] = lsb;
            break;
        }
        case 0x7: {
            uint8_t borrow = s->v[y] >= s->v[x] ? 1 : 0;
            s->v[x] = (uint8_t)(s->v[y] - s->v[x]);
            s->v[0xF] = borrow;
            break;
        }
        case 0xE: {
            uint8_t msb = (s->v[x] >> 7) & 1u;
            s->v[x] <<= 1;
            s->v[0xF] = msb;
            break;
        }
        default: break;
        }
        break;
    case 0x9000: if (s->v[x] != s->v[y]) s->pc += 2; break;
    case 0xA000: s->reg_i = nnn; break;
    case 0xB000: s->pc = (uint16_t)(nnn + s->v[0]); break;
    case 0xC000: s->v[x] = chip8_rand(emu) & nn; break;
    case 0xD000: {
        int w = s->hires ? 128 : 64;
        int h = s->hires ? 64 : 32;
        int vx = s->v[x] % w;
        int vy = s->v[y] % h;
        s->v[0xF] = 0;
        int rows = (n == 0 && s->hires) ? 16 : n;
        for (int row = 0; row < rows; ++row) {
            int py = vy + row;
            if (py >= h) break;
            if (n == 0 && s->hires) {
                uint16_t addr = (uint16_t)((s->reg_i + row * 2) & 0x0FFFu);
                uint16_t line = ((uint16_t)s->memory[addr] << 8) | s->memory[(addr + 1) & 0x0FFFu];
                for (int col = 0; col < 16; ++col) {
                    int px = vx + col;
                    if (px >= w) break;
                    if (line & (0x8000u >> col)) {
                        uint8_t *dst = &s->pixels[py * PX_CHIP8_WIDTH + px];
                        if (*dst) s->v[0xF] = 1;
                        *dst ^= 1;
                    }
                }
            } else {
                uint8_t sprite = s->memory[(s->reg_i + row) & 0x0FFFu];
                for (int col = 0; col < 8; ++col) {
                    int px = vx + col;
                    if (px >= w) break;
                    if (sprite & (0x80u >> col)) {
                        uint8_t *dst = &s->pixels[py * PX_CHIP8_WIDTH + px];
                        if (*dst) s->v[0xF] = 1;
                        *dst ^= 1;
                    }
                }
            }
        }
        break;
    }
    case 0xE000:
        if (nn == 0x9E) {
            if (emu->keys[s->v[x] & 0x0F]) s->pc += 2;
        } else if (nn == 0xA1) {
            if (!emu->keys[s->v[x] & 0x0F]) s->pc += 2;
        }
        break;
    case 0xF000:
        switch (nn) {
        case 0x07: s->v[x] = s->delay_timer; break;
        case 0x0A: {
            bool found = false;
            for (int k = 0; k < 16; ++k) {
                if (emu->keys[k]) {
                    s->v[x] = (uint8_t)k;
                    found = true;
                    break;
                }
            }
            if (!found) s->pc -= 2;
            break;
        }
        case 0x15: s->delay_timer = s->v[x]; break;
        case 0x18: s->sound_timer = s->v[x]; break;
        case 0x1E: s->reg_i = (uint16_t)(s->reg_i + s->v[x]); break;
        case 0x29: s->reg_i = (uint16_t)(0x50 + (s->v[x] & 0x0F) * 5); break;
        case 0x33: {
            uint8_t val = s->v[x];
            s->memory[(s->reg_i + 0) & 0x0FFF] = val / 100;
            s->memory[(s->reg_i + 1) & 0x0FFF] = (val / 10) % 10;
            s->memory[(s->reg_i + 2) & 0x0FFF] = val % 10;
            break;
        }
        case 0x55:
            for (int i = 0; i <= x; ++i) s->memory[(s->reg_i + i) & 0x0FFF] = s->v[i];
            break;
        case 0x65:
            for (int i = 0; i <= x; ++i) s->v[i] = s->memory[(s->reg_i + i) & 0x0FFF];
            break;
        case 0x75:
            for (int i = 0; i <= (x & 7); ++i) s->rpl[i] = s->v[i];
            break;
        case 0x85:
            for (int i = 0; i <= (x & 7); ++i) s->v[i] = s->rpl[i];
            break;
        default: break;
        }
        break;
    default:
        break;
    }
}

void px_chip8_step_frame(px_chip8_t *emu, px_ring_buffer_t *audio_ring) {
    if (!emu) return;
    /* ~720 instructions per second = 12 per 60Hz frame */
    const int cycles_per_frame = emu->s.hires ? 20 : 12;
    for (int i = 0; i < cycles_per_frame; ++i) {
        chip8_step_opcode(emu);
    }

    if (emu->s.delay_timer > 0) emu->s.delay_timer--;
    bool buzz = emu->s.sound_timer > 0;
    if (emu->s.sound_timer > 0) emu->s.sound_timer--;

    chip8_render_fb(emu);

    if (audio_ring) {
        int16_t pcm[CHIP8_FRAME_SAMPLES * 2];
        const uint32_t period = CHIP8_AUDIO_RATE / 440;
        for (int i = 0; i < CHIP8_FRAME_SAMPLES; ++i) {
            int16_t sample = 0;
            if (buzz) {
                sample = ((emu->s.tone_phase % period) < (period / 2)) ? 4500 : -4500;
                emu->s.tone_phase++;
            }
            pcm[i * 2] = sample;
            pcm[i * 2 + 1] = sample;
        }
        px_ring_write(audio_ring, pcm, CHIP8_FRAME_SAMPLES);
    }
}

const uint32_t *px_chip8_framebuffer(const px_chip8_t *emu) {
    return emu ? emu->framebuffer : NULL;
}

size_t px_chip8_state_size(const px_chip8_t *emu) {
    (void)emu;
    return sizeof(chip8_core_state_t);
}

bool px_chip8_save_state(const px_chip8_t *emu, uint8_t *out_buf, size_t buf_size) {
    if (!emu || !out_buf || buf_size < sizeof(chip8_core_state_t)) return false;
    memcpy(out_buf, &emu->s, sizeof(chip8_core_state_t));
    return true;
}

bool px_chip8_load_state(px_chip8_t *emu, const uint8_t *in_buf, size_t buf_size) {
    if (!emu || !in_buf || buf_size < sizeof(chip8_core_state_t)) return false;
    chip8_core_state_t tmp;
    memcpy(&tmp, in_buf, sizeof(tmp));
    if (tmp.magic != CHIP8_STATE_MAGIC || tmp.version != CHIP8_STATE_VER) return false;
    emu->s = tmp;
    chip8_render_fb(emu);
    return true;
}
