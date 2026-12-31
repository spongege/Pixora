#include "gb_internal.h"
#include <string.h>

static const uint8_t k_duty_table[4][8] = {
    { 0, 0, 0, 0, 0, 0, 0, 1 }, /* 12.5% */
    { 1, 0, 0, 0, 0, 0, 0, 1 }, /* 25%   */
    { 1, 0, 0, 0, 0, 1, 1, 1 }, /* 50%   */
    { 0, 1, 1, 1, 1, 1, 1, 0 }  /* 75%   */
};

static const uint8_t k_noise_divisors[8] = { 8, 16, 32, 48, 64, 80, 96, 112 };

void gb_apu_reset(px_gb_t *emu) {
    memset(&emu->s.apu, 0, sizeof(emu->s.apu));
    emu->s.apu.power = true;
    emu->s.apu.nr50 = 0x77u;
    emu->s.apu.nr51 = 0xF3u;
    emu->s.apu.ch4.lfsr = 0x7FFFu;
}

static uint16_t sweep_calc(gb_pulse_ch_t *ch) {
    uint16_t delta = (uint16_t)(ch->sweep_shadow >> ch->sweep_shift);
    uint16_t next = ch->sweep_negate ? (uint16_t)(ch->sweep_shadow - delta) : (uint16_t)(ch->sweep_shadow + delta);
    if (next > 2047u) ch->enabled = false;
    return next;
}

static void step_envelope_pulse(gb_pulse_ch_t *ch) {
    if (!ch->enabled || ch->env_period == 0) return;
    if (ch->env_timer > 0) ch->env_timer--;
    if (ch->env_timer == 0) {
        ch->env_timer = ch->env_period;
        if (ch->env_add && ch->volume < 15u) ch->volume++;
        else if (!ch->env_add && ch->volume > 0u) ch->volume--;
    }
}

static void step_envelope_noise(gb_noise_ch_t *ch) {
    if (!ch->enabled || ch->env_period == 0) return;
    if (ch->env_timer > 0) ch->env_timer--;
    if (ch->env_timer == 0) {
        ch->env_timer = ch->env_period;
        if (ch->env_add && ch->volume < 15u) ch->volume++;
        else if (!ch->env_add && ch->volume > 0u) ch->volume--;
    }
}

static void step_frame_sequencer(gb_apu_state_t *a) {
    /* Length counters at steps 0, 2, 4, 6 */
    if ((a->frame_seq_step & 1u) == 0) {
        if (a->ch1.length_enable && a->ch1.length_counter > 0 && --a->ch1.length_counter == 0) a->ch1.enabled = false;
        if (a->ch2.length_enable && a->ch2.length_counter > 0 && --a->ch2.length_counter == 0) a->ch2.enabled = false;
        if (a->ch3.length_enable && a->ch3.length_counter > 0 && --a->ch3.length_counter == 0) a->ch3.enabled = false;
        if (a->ch4.length_enable && a->ch4.length_counter > 0 && --a->ch4.length_counter == 0) a->ch4.enabled = false;
    }
    /* Sweep at steps 2, 6 */
    if (a->frame_seq_step == 2u || a->frame_seq_step == 6u) {
        gb_pulse_ch_t *ch = &a->ch1;
        if (ch->sweep_timer > 0) ch->sweep_timer--;
        if (ch->sweep_timer == 0) {
            ch->sweep_timer = ch->sweep_period ? ch->sweep_period : 8u;
            if (ch->sweep_enabled && ch->sweep_period > 0) {
                uint16_t nf = sweep_calc(ch);
                if (nf <= 2047u && ch->sweep_shift > 0) {
                    ch->sweep_shadow = nf;
                    ch->freq = nf;
                    (void)sweep_calc(ch);
                }
            }
        }
    }
    /* Volume envelopes at step 7 */
    if (a->frame_seq_step == 7u) {
        step_envelope_pulse(&a->ch1);
        step_envelope_pulse(&a->ch2);
        step_envelope_noise(&a->ch4);
    }
    a->frame_seq_step = (uint8_t)((a->frame_seq_step + 1u) & 7u);
}

uint8_t gb_apu_read(px_gb_t *emu, uint8_t reg) {
    gb_apu_state_t *a = &emu->s.apu;
    if (reg >= 0x30u && reg <= 0x3Fu) {
        return a->ch3.wave_ram[reg - 0x30u];
    }
    if (reg == 0x26u) {
        uint8_t st = a->power ? 0x80u : 0x00u;
        if (a->ch1.enabled) st |= 0x01u;
        if (a->ch2.enabled) st |= 0x02u;
        if (a->ch3.enabled) st |= 0x04u;
        if (a->ch4.enabled) st |= 0x08u;
        return (uint8_t)(st | 0x70u);
    }
    if (reg == 0x24u) return a->nr50;
    if (reg == 0x25u) return a->nr51;
    return emu->s.io[reg];
}

void gb_apu_write(px_gb_t *emu, uint8_t reg, uint8_t val) {
    gb_apu_state_t *a = &emu->s.apu;
    emu->s.io[reg] = val;

    if (reg >= 0x30u && reg <= 0x3Fu) {
        a->ch3.wave_ram[reg - 0x30u] = val;
        return;
    }
    if (reg == 0x26u) {
        bool on = (val & 0x80u) != 0;
        if (!on && a->power) {
            uint8_t saved_wave[16];
            memcpy(saved_wave, a->ch3.wave_ram, 16);
            memset(a, 0, sizeof(*a));
            memcpy(a->ch3.wave_ram, saved_wave, 16);
        }
        a->power = on;
        return;
    }
    if (!a->power) return;

    switch (reg) {
    /* Channel 1 */
    case 0x10:
        a->ch1.sweep_period = (val >> 4) & 7u;
        a->ch1.sweep_negate = (val & 0x08u) != 0;
        a->ch1.sweep_shift  = val & 7u;
        break;
    case 0x11:
        a->ch1.duty = (val >> 6) & 3u;
        a->ch1.length_counter = (uint8_t)(64u - (val & 0x3Fu));
        break;
    case 0x12:
        a->ch1.init_volume = (val >> 4) & 0x0Fu;
        a->ch1.env_add = (val & 0x08u) != 0;
        a->ch1.env_period = val & 7u;
        a->ch1.dac_enabled = (val & 0xF8u) != 0;
        if (!a->ch1.dac_enabled) a->ch1.enabled = false;
        break;
    case 0x13:
        a->ch1.freq = (uint16_t)((a->ch1.freq & 0x700u) | val);
        break;
    case 0x14:
        a->ch1.freq = (uint16_t)((a->ch1.freq & 0x0FFu) | ((uint16_t)(val & 7u) << 8));
        a->ch1.length_enable = (val & 0x40u) != 0;
        if (val & 0x80u) {
            a->ch1.enabled = a->ch1.dac_enabled;
            if (a->ch1.length_counter == 0) a->ch1.length_counter = 64u;
            a->ch1.timer = (int32_t)((2048u - a->ch1.freq) * 4u);
            a->ch1.volume = a->ch1.init_volume;
            a->ch1.env_timer = a->ch1.env_period;
            a->ch1.sweep_shadow = a->ch1.freq;
            a->ch1.sweep_timer = a->ch1.sweep_period ? a->ch1.sweep_period : 8u;
            a->ch1.sweep_enabled = (a->ch1.sweep_period != 0 || a->ch1.sweep_shift != 0);
            if (a->ch1.sweep_shift != 0) (void)sweep_calc(&a->ch1);
        }
        break;

    /* Channel 2 */
    case 0x16:
        a->ch2.duty = (val >> 6) & 3u;
        a->ch2.length_counter = (uint8_t)(64u - (val & 0x3Fu));
        break;
    case 0x17:
        a->ch2.init_volume = (val >> 4) & 0x0Fu;
        a->ch2.env_add = (val & 0x08u) != 0;
        a->ch2.env_period = val & 7u;
        a->ch2.dac_enabled = (val & 0xF8u) != 0;
        if (!a->ch2.dac_enabled) a->ch2.enabled = false;
        break;
    case 0x18:
        a->ch2.freq = (uint16_t)((a->ch2.freq & 0x700u) | val);
        break;
    case 0x19:
        a->ch2.freq = (uint16_t)((a->ch2.freq & 0x0FFu) | ((uint16_t)(val & 7u) << 8));
        a->ch2.length_enable = (val & 0x40u) != 0;
        if (val & 0x80u) {
            a->ch2.enabled = a->ch2.dac_enabled;
            if (a->ch2.length_counter == 0) a->ch2.length_counter = 64u;
            a->ch2.timer = (int32_t)((2048u - a->ch2.freq) * 4u);
            a->ch2.volume = a->ch2.init_volume;
            a->ch2.env_timer = a->ch2.env_period;
        }
        break;

    /* Channel 3 (Wave) */
    case 0x1A:
        a->ch3.dac_enabled = (val & 0x80u) != 0;
        if (!a->ch3.dac_enabled) a->ch3.enabled = false;
        break;
    case 0x1B:
        a->ch3.length_counter = (uint16_t)(256u - val);
        break;
    case 0x1C:
        a->ch3.output_level = (val >> 5) & 3u;
        break;
    case 0x1D:
        a->ch3.freq = (uint16_t)((a->ch3.freq & 0x700u) | val);
        break;
    case 0x1E:
        a->ch3.freq = (uint16_t)((a->ch3.freq & 0x0FFu) | ((uint16_t)(val & 7u) << 8));
        a->ch3.length_enable = (val & 0x40u) != 0;
        if (val & 0x80u) {
            a->ch3.enabled = a->ch3.dac_enabled;
            if (a->ch3.length_counter == 0) a->ch3.length_counter = 256u;
            a->ch3.timer = (int32_t)((2048u - a->ch3.freq) * 2u);
            a->ch3.pos = 0;
        }
        break;

    /* Channel 4 (Noise) */
    case 0x20:
        a->ch4.length_counter = (uint8_t)(64u - (val & 0x3Fu));
        break;
    case 0x21:
        a->ch4.init_volume = (val >> 4) & 0x0Fu;
        a->ch4.env_add = (val & 0x08u) != 0;
        a->ch4.env_period = val & 7u;
        a->ch4.dac_enabled = (val & 0xF8u) != 0;
        if (!a->ch4.dac_enabled) a->ch4.enabled = false;
        break;
    case 0x22:
        a->ch4.clock_shift = (val >> 4) & 0x0Fu;
        a->ch4.width_mode = (val & 0x08u) != 0;
        a->ch4.divisor_code = val & 7u;
        break;
    case 0x23:
        a->ch4.length_enable = (val & 0x40u) != 0;
        if (val & 0x80u) {
            a->ch4.enabled = a->ch4.dac_enabled;
            if (a->ch4.length_counter == 0) a->ch4.length_counter = 64u;
            a->ch4.timer = (int32_t)((uint32_t)k_noise_divisors[a->ch4.divisor_code] << a->ch4.clock_shift);
            a->ch4.volume = a->ch4.init_volume;
            a->ch4.env_timer = a->ch4.env_period;
            a->ch4.lfsr = 0x7FFFu;
        }
        break;

    case 0x24: a->nr50 = val; break;
    case 0x25: a->nr51 = val; break;
    default: break;
    }
}

static void step_pulse_timer(gb_pulse_ch_t *ch, uint32_t cycles) {
    if (!ch->enabled) return;
    ch->timer -= (int32_t)cycles;
    while (ch->timer <= 0) {
        int32_t period = (int32_t)((2048u - ch->freq) * 4u);
        if (period <= 0) period = 4;
        ch->timer += period;
        ch->duty_pos = (uint8_t)((ch->duty_pos + 1u) & 7u);
    }
}

static void gb_apu_sample(px_gb_t *emu, int16_t *out_l, int16_t *out_r) {
    gb_apu_state_t *a = &emu->s.apu;
    if (!a->power) {
        *out_l = 0;
        *out_r = 0;
        return;
    }

    float s1 = (a->ch1.enabled && a->ch1.dac_enabled)
        ? ((k_duty_table[a->ch1.duty][a->ch1.duty_pos] ? (float)a->ch1.volume : 0.0f) / 7.5f - 1.0f)
        : 0.0f;
    float s2 = (a->ch2.enabled && a->ch2.dac_enabled)
        ? ((k_duty_table[a->ch2.duty][a->ch2.duty_pos] ? (float)a->ch2.volume : 0.0f) / 7.5f - 1.0f)
        : 0.0f;

    float s3 = 0.0f;
    if (a->ch3.enabled && a->ch3.dac_enabled && a->ch3.output_level != 0) {
        uint8_t byte = a->ch3.wave_ram[(a->ch3.pos >> 1) & 0x0Fu];
        uint8_t nib = (a->ch3.pos & 1u) ? (byte & 0x0Fu) : (byte >> 4);
        uint8_t shift = (uint8_t)(a->ch3.output_level - 1u);
        s3 = ((float)(nib >> shift) / 7.5f) - 1.0f;
    }

    float s4 = (a->ch4.enabled && a->ch4.dac_enabled)
        ? ((((a->ch4.lfsr & 1u) == 0) ? (float)a->ch4.volume : 0.0f) / 7.5f - 1.0f)
        : 0.0f;

    float left = 0.0f, right = 0.0f;
    if (a->nr51 & 0x10u) left  += s1;
    if (a->nr51 & 0x20u) left  += s2;
    if (a->nr51 & 0x40u) left  += s3;
    if (a->nr51 & 0x80u) left  += s4;
    if (a->nr51 & 0x01u) right += s1;
    if (a->nr51 & 0x02u) right += s2;
    if (a->nr51 & 0x04u) right += s3;
    if (a->nr51 & 0x08u) right += s4;

    float lvol = (float)(((a->nr50 >> 4) & 7u) + 1u) / 8.0f;
    float rvol = (float)((a->nr50 & 7u) + 1u) / 8.0f;
    float lf = left * lvol * 0.22f * 32767.0f;
    float rf = right * rvol * 0.22f * 32767.0f;
    if (lf > 32767.0f) lf = 32767.0f;
    if (lf < -32768.0f) lf = -32768.0f;
    if (rf > 32767.0f) rf = 32767.0f;
    if (rf < -32768.0f) rf = -32768.0f;
    *out_l = (int16_t)lf;
    *out_r = (int16_t)rf;
}

void gb_apu_step(px_gb_t *emu, uint32_t cycles) {
    gb_apu_state_t *a = &emu->s.apu;

    a->frame_seq_cycles += cycles;
    while (a->frame_seq_cycles >= 8192u) { /* 512 Hz */
        a->frame_seq_cycles -= 8192u;
        if (a->power) step_frame_sequencer(a);
    }

    if (a->power) {
        step_pulse_timer(&a->ch1, cycles);
        step_pulse_timer(&a->ch2, cycles);

        if (a->ch3.enabled) {
            a->ch3.timer -= (int32_t)cycles;
            while (a->ch3.timer <= 0) {
                int32_t period = (int32_t)((2048u - a->ch3.freq) * 2u);
                if (period <= 0) period = 2;
                a->ch3.timer += period;
                a->ch3.pos = (uint8_t)((a->ch3.pos + 1u) & 31u);
            }
        }

        if (a->ch4.enabled) {
            a->ch4.timer -= (int32_t)cycles;
            while (a->ch4.timer <= 0) {
                int32_t period = (int32_t)((uint32_t)k_noise_divisors[a->ch4.divisor_code] << a->ch4.clock_shift);
                if (period <= 0) period = 8;
                a->ch4.timer += period;
                uint16_t x = (uint16_t)((a->ch4.lfsr & 1u) ^ ((a->ch4.lfsr >> 1) & 1u));
                a->ch4.lfsr = (uint16_t)((a->ch4.lfsr >> 1) | (x << 14));
                if (a->ch4.width_mode) {
                    a->ch4.lfsr = (uint16_t)((a->ch4.lfsr & ~(1u << 6)) | (x << 6));
                }
            }
        }
    }

    const double cycles_per_sample = (double)GB_CPU_CLOCK / (double)PX_GB_AUDIO_RATE;
    a->sample_accum += (double)cycles;
    while (a->sample_accum >= cycles_per_sample) {
        a->sample_accum -= cycles_per_sample;
        if (emu->audio_frames < 1024u) {
            int16_t l = 0, r = 0;
            gb_apu_sample(emu, &l, &r);
            emu->audio_buf[emu->audio_frames * 2u] = l;
            emu->audio_buf[emu->audio_frames * 2u + 1u] = r;
            emu->audio_frames++;
        }
    }
}
