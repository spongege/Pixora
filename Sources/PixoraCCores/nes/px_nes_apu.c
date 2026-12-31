#include "nes_internal.h"
#include <string.h>

static const uint8_t k_length_table[32] = {
    10, 254, 20,  2, 40,  4, 80,  6, 160,  8, 60, 10, 14, 12, 26, 14,
    12,  16, 24, 18, 48, 20, 96, 22, 192, 24, 72, 26, 16, 28, 32, 30
};

static const uint8_t k_duty_seq[4][8] = {
    { 0, 1, 0, 0, 0, 0, 0, 0 },
    { 0, 1, 1, 0, 0, 0, 0, 0 },
    { 0, 1, 1, 1, 1, 0, 0, 0 },
    { 1, 0, 0, 1, 1, 1, 1, 1 }
};

static const uint8_t k_tri_seq[32] = {
    15, 14, 13, 12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1,  0,
     0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
};

static const uint16_t k_noise_period[16] = {
    4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068
};

void nes_apu_reset(px_nes_t *emu) {
    memset(&emu->s.apu, 0, sizeof(emu->s.apu));
    emu->s.apu.noise.lfsr = 1u;
}

uint8_t nes_apu_read_status(px_nes_t *emu) {
    nes_apu_state_t *a = &emu->s.apu;
    uint8_t st = 0;
    if (a->pulse1.length_counter > 0) st |= 0x01u;
    if (a->pulse2.length_counter > 0) st |= 0x02u;
    if (a->triangle.length_counter > 0) st |= 0x04u;
    if (a->noise.length_counter > 0) st |= 0x08u;
    if (a->frame_irq) st |= 0x40u;
    a->frame_irq = false;
    return st;
}

static void write_pulse(nes_pulse_t *p, uint16_t reg, uint8_t val) {
    switch (reg & 3u) {
    case 0:
        p->duty = (val >> 6) & 3u;
        p->halt_loop = (val & 0x20u) != 0;
        p->const_vol = (val & 0x10u) != 0;
        p->volume = val & 0x0Fu;
        break;
    case 1:
        p->sweep_enable = (val & 0x80u) != 0;
        p->sweep_period = (val >> 4) & 7u;
        p->sweep_negate = (val & 0x08u) != 0;
        p->sweep_shift  = val & 7u;
        p->sweep_reload = true;
        break;
    case 2:
        p->timer_period = (uint16_t)((p->timer_period & 0x0700u) | val);
        break;
    case 3:
        p->timer_period = (uint16_t)((p->timer_period & 0x00FFu) | ((uint16_t)(val & 7u) << 8));
        if (p->enabled) p->length_counter = k_length_table[val >> 3];
        p->duty_pos = 0;
        p->env_start = true;
        break;
    }
}

void nes_apu_write_reg(px_nes_t *emu, uint16_t addr, uint8_t val) {
    nes_apu_state_t *a = &emu->s.apu;
    if (addr >= 0x4000u && addr <= 0x4003u) { write_pulse(&a->pulse1, addr, val); return; }
    if (addr >= 0x4004u && addr <= 0x4007u) { write_pulse(&a->pulse2, addr, val); return; }

    switch (addr) {
    case 0x4008:
        a->triangle.control_flag = (val & 0x80u) != 0;
        a->triangle.linear_load = val & 0x7Fu;
        break;
    case 0x400A:
        a->triangle.timer_period = (uint16_t)((a->triangle.timer_period & 0x0700u) | val);
        break;
    case 0x400B:
        a->triangle.timer_period = (uint16_t)((a->triangle.timer_period & 0x00FFu) | ((uint16_t)(val & 7u) << 8));
        if (a->triangle.enabled) a->triangle.length_counter = k_length_table[val >> 3];
        a->triangle.linear_reload = true;
        break;

    case 0x400C:
        a->noise.halt_loop = (val & 0x20u) != 0;
        a->noise.const_vol = (val & 0x10u) != 0;
        a->noise.volume = val & 0x0Fu;
        break;
    case 0x400E:
        a->noise.mode = (val & 0x80u) != 0;
        a->noise.timer_period = k_noise_period[val & 0x0Fu];
        break;
    case 0x400F:
        if (a->noise.enabled) a->noise.length_counter = k_length_table[val >> 3];
        a->noise.env_start = true;
        break;

    case 0x4011:
        a->dmc_level = val & 0x7Fu;
        break;

    case 0x4015:
        a->pulse1.enabled   = (val & 0x01u) != 0;
        a->pulse2.enabled   = (val & 0x02u) != 0;
        a->triangle.enabled = (val & 0x04u) != 0;
        a->noise.enabled    = (val & 0x08u) != 0;
        if (!a->pulse1.enabled)   a->pulse1.length_counter = 0;
        if (!a->pulse2.enabled)   a->pulse2.length_counter = 0;
        if (!a->triangle.enabled) a->triangle.length_counter = 0;
        if (!a->noise.enabled)    a->noise.length_counter = 0;
        break;

    case 0x4017:
        a->frame_mode = (val & 0x80u) ? 5u : 4u;
        a->irq_inhibit = (val & 0x40u) != 0;
        if (a->irq_inhibit) a->frame_irq = false;
        a->frame_step = 0;
        a->frame_step_acc = 0;
        break;
    default:
        break;
    }
}

static void clock_pulse_env(nes_pulse_t *p) {
    if (p->env_start) {
        p->env_start = false;
        p->env_decay = 15u;
        p->env_divider = p->volume;
    } else if (p->env_divider > 0) {
        p->env_divider--;
    } else {
        p->env_divider = p->volume;
        if (p->env_decay > 0) p->env_decay--;
        else if (p->halt_loop) p->env_decay = 15u;
    }
}

static void clock_noise_env(nes_noise_t *n) {
    if (n->env_start) {
        n->env_start = false;
        n->env_decay = 15u;
        n->env_divider = n->volume;
    } else if (n->env_divider > 0) {
        n->env_divider--;
    } else {
        n->env_divider = n->volume;
        if (n->env_decay > 0) n->env_decay--;
        else if (n->halt_loop) n->env_decay = 15u;
    }
}

static void clock_pulse_sweep(nes_pulse_t *p, bool is_ch1) {
    uint16_t delta = (uint16_t)(p->timer_period >> p->sweep_shift);
    int32_t target = (int32_t)p->timer_period + (p->sweep_negate ? -(int32_t)delta - (is_ch1 ? 1 : 0) : (int32_t)delta);
    bool mute = (p->timer_period < 8u) || (target > 0x7FF);

    if (p->sweep_divider == 0 && p->sweep_enable && p->sweep_shift > 0 && !mute && target >= 0) {
        p->timer_period = (uint16_t)target;
    }
    if (p->sweep_divider == 0 || p->sweep_reload) {
        p->sweep_divider = p->sweep_period;
        p->sweep_reload = false;
    } else {
        p->sweep_divider--;
    }
}

static void clock_quarter_frame(nes_apu_state_t *a) {
    clock_pulse_env(&a->pulse1);
    clock_pulse_env(&a->pulse2);
    clock_noise_env(&a->noise);

    if (a->triangle.linear_reload) {
        a->triangle.linear_counter = a->triangle.linear_load;
    } else if (a->triangle.linear_counter > 0) {
        a->triangle.linear_counter--;
    }
    if (!a->triangle.control_flag) {
        a->triangle.linear_reload = false;
    }
}

static void clock_half_frame(nes_apu_state_t *a) {
    if (!a->pulse1.halt_loop && a->pulse1.length_counter > 0) a->pulse1.length_counter--;
    if (!a->pulse2.halt_loop && a->pulse2.length_counter > 0) a->pulse2.length_counter--;
    if (!a->triangle.control_flag && a->triangle.length_counter > 0) a->triangle.length_counter--;
    if (!a->noise.halt_loop && a->noise.length_counter > 0) a->noise.length_counter--;
    clock_pulse_sweep(&a->pulse1, true);
    clock_pulse_sweep(&a->pulse2, false);
}

static uint8_t sample_pulse(const nes_pulse_t *p) {
    if (!p->enabled || p->length_counter == 0 || p->timer_period < 8u || p->timer_period > 0x7FFu) return 0;
    if (k_duty_seq[p->duty][p->duty_pos] == 0) return 0;
    return p->const_vol ? p->volume : p->env_decay;
}

static int16_t nes_apu_mix(nes_apu_state_t *a) {
    uint8_t p1 = sample_pulse(&a->pulse1);
    uint8_t p2 = sample_pulse(&a->pulse2);
    uint8_t tri = (a->triangle.enabled && a->triangle.length_counter > 0 && a->triangle.linear_counter > 0 && a->triangle.timer_period >= 2u)
        ? k_tri_seq[a->triangle.seq_pos & 31u] : 0u;
    uint8_t noi = (a->noise.enabled && a->noise.length_counter > 0 && (a->noise.lfsr & 1u) == 0)
        ? (a->noise.const_vol ? a->noise.volume : a->noise.env_decay) : 0u;

    float pulse_out = (p1 + p2) ? (95.88f / ((8128.0f / (float)(p1 + p2)) + 100.0f)) : 0.0f;
    float tnd_sum = (tri ? (float)tri / 8227.0f : 0.0f)
                  + (noi ? (float)noi / 12241.0f : 0.0f)
                  + (a->dmc_level ? (float)a->dmc_level / 22638.0f : 0.0f);
    float tnd_out = (tnd_sum > 0.0f) ? (159.79f / ((1.0f / tnd_sum) + 100.0f)) : 0.0f;

    /* Simple DC-blocking high-pass filter */
    float x = pulse_out + tnd_out;
    float y = 0.996f * (a->hp_prev_out + x - a->hp_prev_in);
    a->hp_prev_in = x;
    a->hp_prev_out = y;

    float scaled = y * 24000.0f;
    if (scaled > 32767.0f) scaled = 32767.0f;
    if (scaled < -32768.0f) scaled = -32768.0f;
    return (int16_t)scaled;
}

void nes_apu_step(px_nes_t *emu, uint32_t cpu_cycles) {
    nes_apu_state_t *a = &emu->s.apu;
    const double cycles_per_sample = NES_CPU_CLOCK / (double)PX_NES_AUDIO_RATE;

    for (uint32_t c = 0; c < cpu_cycles; ++c) {
        /* Triangle ticks every CPU cycle */
        if (a->triangle.timer_val == 0) {
            a->triangle.timer_val = a->triangle.timer_period;
            if (a->triangle.length_counter > 0 && a->triangle.linear_counter > 0) {
                a->triangle.seq_pos = (uint8_t)((a->triangle.seq_pos + 1u) & 31u);
            }
        } else {
            a->triangle.timer_val--;
        }

        /* Pulse & Noise tick every 2 CPU cycles (APU clock) */
        a->cpu_cycle_acc++;
        if ((a->cpu_cycle_acc & 1u) == 0) {
            if (a->pulse1.timer_val == 0) {
                a->pulse1.timer_val = a->pulse1.timer_period;
                a->pulse1.duty_pos = (uint8_t)((a->pulse1.duty_pos + 1u) & 7u);
            } else a->pulse1.timer_val--;

            if (a->pulse2.timer_val == 0) {
                a->pulse2.timer_val = a->pulse2.timer_period;
                a->pulse2.duty_pos = (uint8_t)((a->pulse2.duty_pos + 1u) & 7u);
            } else a->pulse2.timer_val--;

            if (a->noise.timer_val == 0) {
                a->noise.timer_val = a->noise.timer_period ? a->noise.timer_period : 4u;
                uint16_t fb = (uint16_t)((a->noise.lfsr & 1u) ^ ((a->noise.lfsr >> (a->noise.mode ? 6u : 1u)) & 1u));
                a->noise.lfsr = (uint16_t)((a->noise.lfsr >> 1) | (fb << 14));
            } else a->noise.timer_val--;
        }

        /* Frame counter (~240 Hz quarter-frame ticks = 7457 CPU cycles) */
        a->frame_step_acc++;
        if (a->frame_step_acc >= 7457u) {
            a->frame_step_acc = 0;
            uint8_t mode = (a->frame_mode == 5u) ? 5u : 4u;
            if (mode == 4u) {
                clock_quarter_frame(a);
                if (a->frame_step == 1u || a->frame_step == 3u) clock_half_frame(a);
                if (a->frame_step == 3u && !a->irq_inhibit) a->frame_irq = true;
                a->frame_step = (uint8_t)((a->frame_step + 1u) & 3u);
            } else {
                if (a->frame_step != 3u) clock_quarter_frame(a);
                if (a->frame_step == 1u || a->frame_step == 4u) clock_half_frame(a);
                a->frame_step = (uint8_t)((a->frame_step + 1u) % 5u);
            }
        }

        a->sample_accum += 1.0;
        if (a->sample_accum >= cycles_per_sample) {
            a->sample_accum -= cycles_per_sample;
            if (emu->audio_frames < 1024u) {
                int16_t sample = nes_apu_mix(a);
                emu->audio_buf[emu->audio_frames * 2u] = sample;
                emu->audio_buf[emu->audio_frames * 2u + 1u] = sample;
                emu->audio_frames++;
            }
        }
    }
}
