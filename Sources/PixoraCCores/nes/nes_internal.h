#ifndef PX_NES_INTERNAL_H
#define PX_NES_INTERNAL_H

#include "px_nes.h"
#include "PixoraCCores.h"
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#define NES_STATE_MAGIC   0x53454E50u /* "PNES" */
#define NES_STATE_VERSION 1u
#define NES_CPU_CLOCK     1789773.0
#define NES_SRAM_SIZE     8192u

/* 6502 Status flags */
#define NES_FLAG_C 0x01u
#define NES_FLAG_Z 0x02u
#define NES_FLAG_I 0x04u
#define NES_FLAG_D 0x08u
#define NES_FLAG_B 0x10u
#define NES_FLAG_U 0x20u
#define NES_FLAG_V 0x40u
#define NES_FLAG_N 0x80u

/* Nametable mirroring modes */
typedef enum {
    NES_MIRROR_HORIZONTAL = 0,
    NES_MIRROR_VERTICAL   = 1,
    NES_MIRROR_SINGLE_0   = 2,
    NES_MIRROR_SINGLE_1   = 3,
    NES_MIRROR_FOUR       = 4
} nes_mirror_t;

typedef struct {
    bool enabled;
    uint8_t duty;
    uint8_t duty_pos;
    bool halt_loop;
    bool const_vol;
    uint8_t volume;
    bool env_start;
    uint8_t env_divider;
    uint8_t env_decay;
    bool sweep_enable;
    uint8_t sweep_period;
    bool sweep_negate;
    uint8_t sweep_shift;
    bool sweep_reload;
    uint8_t sweep_divider;
    uint16_t timer_period;
    uint16_t timer_val;
    uint8_t length_counter;
} nes_pulse_t;

typedef struct {
    bool enabled;
    bool control_flag;
    bool linear_reload;
    uint8_t linear_load;
    uint8_t linear_counter;
    uint16_t timer_period;
    uint16_t timer_val;
    uint8_t seq_pos;
    uint8_t length_counter;
} nes_triangle_t;

typedef struct {
    bool enabled;
    bool halt_loop;
    bool const_vol;
    uint8_t volume;
    bool env_start;
    uint8_t env_divider;
    uint8_t env_decay;
    bool mode;
    uint16_t timer_period;
    uint16_t timer_val;
    uint16_t lfsr;
    uint8_t length_counter;
} nes_noise_t;

typedef struct {
    nes_pulse_t pulse1;
    nes_pulse_t pulse2;
    nes_triangle_t triangle;
    nes_noise_t noise;
    uint8_t dmc_level;
    uint8_t frame_mode;
    bool irq_inhibit;
    bool frame_irq;
    uint32_t cpu_cycle_acc;
    uint32_t frame_step_acc;
    uint8_t frame_step;
    double sample_accum;
    float hp_prev_in;
    float hp_prev_out;
} nes_apu_state_t;

typedef struct {
    uint8_t ctrl;       /* $2000 */
    uint8_t mask;       /* $2001 */
    uint8_t status;     /* $2002 */
    uint8_t oam_addr;   /* $2003 */
    uint16_t v;         /* Current VRAM address (15 bits) */
    uint16_t t;         /* Temp VRAM address (15 bits) */
    uint8_t fine_x;     /* Fine X scroll (3 bits) */
    bool w;             /* First/second write toggle */
    uint8_t data_buf;   /* Delayed $2007 read buffer */
    int16_t scanline;   /* 0..261 (261 = pre-render) */
    int16_t cycle;      /* 0..340 */
    bool frame_done;
    uint8_t nametables[0x1000]; /* Up to 4-screen */
    uint8_t palette_ram[32];
    uint8_t oam[256];
} nes_ppu_state_t;

typedef struct {
    uint8_t mapper_id;
    uint8_t mirror_mode;

    /* MMC1 (Mapper 1) */
    uint8_t mmc1_shift;
    uint8_t mmc1_ctrl;
    uint8_t mmc1_chr0;
    uint8_t mmc1_chr1;
    uint8_t mmc1_prg;

    /* UxROM / CNROM / AxROM */
    uint8_t prg_bank;
    uint8_t chr_bank;

    /* MMC3 (Mapper 4) */
    uint8_t mmc3_bank_select;
    uint8_t mmc3_regs[8];
    uint8_t mmc3_irq_latch;
    uint8_t mmc3_irq_counter;
    bool mmc3_irq_reload;
    bool mmc3_irq_enable;
    bool mmc3_irq_pending;
} nes_mapper_state_t;

typedef struct {
    uint32_t magic;
    uint32_t version;

    /* 6502 registers */
    uint8_t a, x, y, sp, status;
    uint16_t pc;
    bool nmi_pending;
    bool irq_pending;
    uint32_t stall_cycles;

    /* Internal RAM + Battery PRG-RAM + CHR-RAM (if cart uses CHR-RAM) */
    uint8_t ram[0x0800];
    uint8_t sram[NES_SRAM_SIZE];
    uint8_t chr_ram[0x2000];

    /* Controllers */
    uint8_t ctrl_strobe;
    uint8_t ctrl_shift[2];

    nes_ppu_state_t ppu;
    nes_apu_state_t apu;
    nes_mapper_state_t mapper;
} nes_state_t;

struct px_nes {
    nes_state_t s;

    uint8_t *prg_rom;
    size_t prg_size;
    uint8_t *chr_rom;
    size_t chr_size;
    bool has_chr_ram;
    bool has_battery;
    bool sram_dirty;

    uint32_t buttons[2];
    uint32_t framebuffer[PX_NES_WIDTH * PX_NES_HEIGHT];

    int16_t audio_buf[1024 * 2];
    size_t audio_frames;
};

/* Mapper functions (px_nes_mappers.c) */
bool nes_load_ines(px_nes_t *emu, const uint8_t *data, size_t size);
void nes_mapper_reset(px_nes_t *emu);
uint8_t nes_mapper_cpu_read(px_nes_t *emu, uint16_t addr);
void nes_mapper_cpu_write(px_nes_t *emu, uint16_t addr, uint8_t val);
uint8_t nes_mapper_chr_read(px_nes_t *emu, uint16_t addr);
void nes_mapper_chr_write(px_nes_t *emu, uint16_t addr, uint8_t val);
void nes_mapper_scanline_tick(px_nes_t *emu);

/* CPU functions (px_nes_cpu.c) */
void nes_cpu_reset(px_nes_t *emu);
uint8_t nes_cpu_read(px_nes_t *emu, uint16_t addr);
void nes_cpu_write(px_nes_t *emu, uint16_t addr, uint8_t val);
uint32_t nes_cpu_step(px_nes_t *emu);

/* PPU functions (px_nes_ppu.c) */
void nes_ppu_reset(px_nes_t *emu);
uint8_t nes_ppu_reg_read(px_nes_t *emu, uint16_t reg);
void nes_ppu_reg_write(px_nes_t *emu, uint16_t reg, uint8_t val);
void nes_ppu_step_cycles(px_nes_t *emu, uint32_t ppu_cycles);

/* APU functions (px_nes_apu.c) */
void nes_apu_reset(px_nes_t *emu);
uint8_t nes_apu_read_status(px_nes_t *emu);
void nes_apu_write_reg(px_nes_t *emu, uint16_t addr, uint8_t val);
void nes_apu_step(px_nes_t *emu, uint32_t cpu_cycles);

#endif /* PX_NES_INTERNAL_H */
