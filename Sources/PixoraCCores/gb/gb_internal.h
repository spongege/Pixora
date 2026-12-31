#ifndef PX_GB_INTERNAL_H
#define PX_GB_INTERNAL_H

#include "px_gb.h"
#include "PixoraCCores.h"
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#define GB_STATE_MAGIC   0x42475850u /* "PXGB" */
#define GB_STATE_VERSION 1u

#define GB_CYCLES_PER_LINE  456
#define GB_LINES_PER_FRAME  154
#define GB_CYCLES_PER_FRAME (GB_CYCLES_PER_LINE * GB_LINES_PER_FRAME) /* 70224 */
#define GB_CPU_CLOCK        4194304u

/* CPU Flag bits in F */
#define GB_FLAG_Z 0x80u
#define GB_FLAG_N 0x40u
#define GB_FLAG_H 0x20u
#define GB_FLAG_C 0x10u

/* Interrupt bits in IE / IF */
#define GB_IRQ_VBLANK 0x01u
#define GB_IRQ_STAT   0x02u
#define GB_IRQ_TIMER  0x04u
#define GB_IRQ_SERIAL 0x08u
#define GB_IRQ_JOYPAD 0x10u

/* MBC types */
typedef enum {
    GB_MBC_NONE = 0,
    GB_MBC_1    = 1,
    GB_MBC_2    = 2,
    GB_MBC_3    = 3,
    GB_MBC_5    = 5
} gb_mbc_type_t;

typedef struct {
    bool enabled;
    bool dac_enabled;
    uint8_t duty;
    uint8_t duty_pos;
    uint8_t length_counter;
    bool length_enable;
    uint8_t volume;
    uint8_t init_volume;
    bool env_add;
    uint8_t env_period;
    uint8_t env_timer;
    uint16_t freq;
    int32_t timer;
    /* Sweep (Ch1 only) */
    bool sweep_enabled;
    uint8_t sweep_period;
    bool sweep_negate;
    uint8_t sweep_shift;
    uint8_t sweep_timer;
    uint16_t sweep_shadow;
} gb_pulse_ch_t;

typedef struct {
    bool enabled;
    bool dac_enabled;
    uint16_t length_counter;
    bool length_enable;
    uint8_t output_level;
    uint16_t freq;
    int32_t timer;
    uint8_t pos;
    uint8_t wave_ram[16];
} gb_wave_ch_t;

typedef struct {
    bool enabled;
    bool dac_enabled;
    uint8_t length_counter;
    bool length_enable;
    uint8_t volume;
    uint8_t init_volume;
    bool env_add;
    uint8_t env_period;
    uint8_t env_timer;
    uint8_t clock_shift;
    bool width_mode;
    uint8_t divisor_code;
    int32_t timer;
    uint16_t lfsr;
} gb_noise_ch_t;

typedef struct {
    bool power;
    uint8_t nr50;
    uint8_t nr51;
    uint32_t frame_seq_cycles;
    uint8_t frame_seq_step;
    double sample_accum;
    gb_pulse_ch_t ch1;
    gb_pulse_ch_t ch2;
    gb_wave_ch_t ch3;
    gb_noise_ch_t ch4;
} gb_apu_state_t;

typedef struct {
    uint32_t magic;
    uint32_t version;

    /* CPU registers */
    uint8_t a, f, b, c, d, e, h, l;
    uint16_t sp, pc;
    bool ime;
    bool ime_pending;
    bool halted;
    bool stopped;
    bool double_speed;
    bool speed_switch_armed;

    /* Memory */
    uint8_t vram[2][0x2000];
    uint8_t wram[8][0x1000];
    uint8_t oam[0xA0];
    uint8_t hram[0x7F];
    uint8_t io[0x80];
    uint8_t ie;
    uint8_t vram_bank;
    uint8_t wram_bank;

    /* CGB palettes */
    bool is_cgb;
    uint8_t bg_pal_raw[64];
    uint8_t obj_pal_raw[64];
    uint8_t bcps;
    uint8_t ocps;

    /* CGB HDMA */
    uint16_t hdma_src;
    uint16_t hdma_dst;
    uint8_t hdma_blocks;
    bool hdma_active;

    /* MBC state */
    uint8_t mbc_type;
    bool ram_enabled;
    uint16_t rom_bank;
    uint8_t ram_bank;
    uint8_t mbc_mode;
    uint8_t rtc_regs[5];
    uint8_t rtc_latched[5];
    uint8_t rtc_latch_prev;

    /* Timer */
    uint16_t div_counter;
    uint16_t tima_cycles;

    /* PPU */
    uint16_t ppu_cycles;
    uint8_t ppu_mode;
    uint8_t window_line;
    bool stat_irq_line;

    /* APU */
    gb_apu_state_t apu;
} gb_state_t;

struct px_gb {
    gb_state_t s;

    uint8_t *rom;
    size_t rom_size;
    uint16_t rom_bank_count;

    uint8_t *sram;
    size_t sram_size;
    bool has_battery;
    bool sram_dirty;

    uint32_t buttons; /* PX_BTN_* */
    uint32_t framebuffer[PX_GB_WIDTH * PX_GB_HEIGHT];

    /* Audio output staging buffer for current frame */
    int16_t audio_buf[1024 * 2];
    size_t audio_frames;
};

/* MMU functions (px_gb_mmu.c) */
uint8_t gb_read8(px_gb_t *emu, uint16_t addr);
void gb_write8(px_gb_t *emu, uint16_t addr, uint8_t val);
uint16_t gb_read16(px_gb_t *emu, uint16_t addr);
void gb_write16(px_gb_t *emu, uint16_t addr, uint16_t val);
void gb_request_irq(px_gb_t *emu, uint8_t mask);
void gb_hdma_hblank_step(px_gb_t *emu);
void gb_timer_step(px_gb_t *emu, uint32_t cycles);

/* CPU functions (px_gb_cpu.c) */
uint32_t gb_cpu_step(px_gb_t *emu);

/* PPU functions (px_gb_ppu.c) */
void gb_ppu_step(px_gb_t *emu, uint32_t cycles);

/* APU functions (px_gb_apu.c) */
void gb_apu_reset(px_gb_t *emu);
uint8_t gb_apu_read(px_gb_t *emu, uint8_t reg);
void gb_apu_write(px_gb_t *emu, uint8_t reg, uint8_t val);
void gb_apu_step(px_gb_t *emu, uint32_t cycles);

#endif /* PX_GB_INTERNAL_H */
