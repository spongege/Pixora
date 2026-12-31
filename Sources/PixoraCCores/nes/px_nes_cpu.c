#include "nes_internal.h"

static uint8_t pack_nes_buttons(uint32_t m) {
    /* NES standard order: A, B, Select, Start, Up, Down, Left, Right */
    uint8_t r = 0;
    if (m & PX_BTN_A)      r |= 0x01u;
    if (m & PX_BTN_B)      r |= 0x02u;
    if (m & PX_BTN_SELECT) r |= 0x04u;
    if (m & PX_BTN_START)  r |= 0x08u;
    if (m & PX_BTN_UP)     r |= 0x10u;
    if (m & PX_BTN_DOWN)   r |= 0x20u;
    if (m & PX_BTN_LEFT)   r |= 0x40u;
    if (m & PX_BTN_RIGHT)  r |= 0x80u;
    return r;
}

uint8_t nes_cpu_read(px_nes_t *emu, uint16_t addr) {
    if (addr < 0x2000u) {
        return emu->s.ram[addr & 0x07FFu];
    }
    if (addr < 0x4000u) {
        return nes_ppu_reg_read(emu, (uint16_t)(addr & 7u));
    }
    if (addr == 0x4015u) {
        return nes_apu_read_status(emu);
    }
    if (addr == 0x4016u || addr == 0x4017u) {
        int idx = (addr == 0x4017u) ? 1 : 0;
        if (emu->s.ctrl_strobe & 1u) {
            return (uint8_t)((pack_nes_buttons(emu->buttons[idx]) & 1u) | 0x40u);
        }
        uint8_t bit = emu->s.ctrl_shift[idx] & 1u;
        emu->s.ctrl_shift[idx] = (uint8_t)((emu->s.ctrl_shift[idx] >> 1) | 0x80u);
        return (uint8_t)(bit | 0x40u);
    }
    if (addr < 0x4020u) {
        return 0x00u;
    }
    return nes_mapper_cpu_read(emu, addr);
}

void nes_cpu_write(px_nes_t *emu, uint16_t addr, uint8_t val) {
    if (addr < 0x2000u) {
        emu->s.ram[addr & 0x07FFu] = val;
        return;
    }
    if (addr < 0x4000u) {
        nes_ppu_reg_write(emu, (uint16_t)(addr & 7u), val);
        return;
    }
    if (addr == 0x4014u) {
        /* OAM DMA */
        uint16_t base = (uint16_t)val << 8;
        for (uint16_t i = 0; i < 256u; ++i) {
            emu->s.ppu.oam[(uint8_t)(emu->s.ppu.oam_addr + i)] = nes_cpu_read(emu, (uint16_t)(base + i));
        }
        emu->s.stall_cycles += 513u;
        return;
    }
    if (addr == 0x4016u) {
        uint8_t prev = emu->s.ctrl_strobe;
        emu->s.ctrl_strobe = val & 1u;
        if ((prev & 1u) && !(val & 1u)) {
            emu->s.ctrl_shift[0] = pack_nes_buttons(emu->buttons[0]);
            emu->s.ctrl_shift[1] = pack_nes_buttons(emu->buttons[1]);
        } else if (val & 1u) {
            emu->s.ctrl_shift[0] = pack_nes_buttons(emu->buttons[0]);
            emu->s.ctrl_shift[1] = pack_nes_buttons(emu->buttons[1]);
        }
        return;
    }
    if (addr < 0x4018u) {
        nes_apu_write_reg(emu, addr, val);
        return;
    }
    if (addr < 0x4020u) return;
    nes_mapper_cpu_write(emu, addr, val);
}

static inline uint16_t read16(px_nes_t *emu, uint16_t addr) {
    return (uint16_t)nes_cpu_read(emu, addr) | ((uint16_t)nes_cpu_read(emu, (uint16_t)(addr + 1u)) << 8);
}

static inline uint16_t read16_bug(px_nes_t *emu, uint16_t addr) {
    /* 6502 indirect JMP page-boundary bug */
    uint16_t hi_addr = (uint16_t)((addr & 0xFF00u) | ((addr + 1u) & 0x00FFu));
    return (uint16_t)nes_cpu_read(emu, addr) | ((uint16_t)nes_cpu_read(emu, hi_addr) << 8);
}

static inline void push8(px_nes_t *emu, uint8_t v) {
    nes_cpu_write(emu, (uint16_t)(0x0100u | emu->s.sp--), v);
}

static inline uint8_t pop8(px_nes_t *emu) {
    return nes_cpu_read(emu, (uint16_t)(0x0100u | (++emu->s.sp)));
}

static inline void push16(px_nes_t *emu, uint16_t v) {
    push8(emu, (uint8_t)(v >> 8));
    push8(emu, (uint8_t)(v & 0xFFu));
}

static inline uint16_t pop16(px_nes_t *emu) {
    uint16_t lo = pop8(emu);
    uint16_t hi = pop8(emu);
    return (uint16_t)(lo | (hi << 8));
}

static inline void set_zn(nes_state_t *s, uint8_t v) {
    s->status = (uint8_t)((s->status & ~(NES_FLAG_Z | NES_FLAG_N)) |
                          (v == 0 ? NES_FLAG_Z : 0u) |
                          (v & NES_FLAG_N));
}

static inline uint8_t fetch8(px_nes_t *emu) {
    return nes_cpu_read(emu, emu->s.pc++);
}

static inline uint16_t fetch16(px_nes_t *emu) {
    uint16_t lo = fetch8(emu);
    uint16_t hi = fetch8(emu);
    return (uint16_t)(lo | (hi << 8));
}

/* Addressing mode helpers */
static inline uint16_t am_zp(px_nes_t *e)  { return fetch8(e); }
static inline uint16_t am_zpx(px_nes_t *e) { return (uint8_t)(fetch8(e) + e->s.x); }
static inline uint16_t am_zpy(px_nes_t *e) { return (uint8_t)(fetch8(e) + e->s.y); }
static inline uint16_t am_abs(px_nes_t *e) { return fetch16(e); }
static inline uint16_t am_abx(px_nes_t *e, bool *page_cross) {
    uint16_t base = fetch16(e);
    uint16_t res = (uint16_t)(base + e->s.x);
    if (page_cross) *page_cross = ((base & 0xFF00u) != (res & 0xFF00u));
    return res;
}
static inline uint16_t am_aby(px_nes_t *e, bool *page_cross) {
    uint16_t base = fetch16(e);
    uint16_t res = (uint16_t)(base + e->s.y);
    if (page_cross) *page_cross = ((base & 0xFF00u) != (res & 0xFF00u));
    return res;
}
static inline uint16_t am_izx(px_nes_t *e) {
    uint8_t p = (uint8_t)(fetch8(e) + e->s.x);
    uint16_t lo = nes_cpu_read(e, p);
    uint16_t hi = nes_cpu_read(e, (uint8_t)(p + 1u));
    return (uint16_t)(lo | (hi << 8));
}
static inline uint16_t am_izy(px_nes_t *e, bool *page_cross) {
    uint8_t p = fetch8(e);
    uint16_t lo = nes_cpu_read(e, p);
    uint16_t hi = nes_cpu_read(e, (uint8_t)(p + 1u));
    uint16_t base = (uint16_t)(lo | (hi << 8));
    uint16_t res = (uint16_t)(base + e->s.y);
    if (page_cross) *page_cross = ((base & 0xFF00u) != (res & 0xFF00u));
    return res;
}

static void op_adc(nes_state_t *s, uint8_t v) {
    uint16_t c = (s->status & NES_FLAG_C) ? 1u : 0u;
    uint16_t sum = (uint16_t)s->a + v + c;
    uint8_t res = (uint8_t)sum;
    bool overflow = ((~(s->a ^ v) & (s->a ^ res)) & 0x80u) != 0;
    s->status = (uint8_t)((s->status & ~(NES_FLAG_C | NES_FLAG_V)) |
                          (sum > 0xFFu ? NES_FLAG_C : 0u) |
                          (overflow ? NES_FLAG_V : 0u));
    s->a = res;
    set_zn(s, s->a);
}

static void op_cmp(nes_state_t *s, uint8_t reg, uint8_t val) {
    uint8_t diff = (uint8_t)(reg - val);
    if (reg >= val) s->status |= NES_FLAG_C;
    else s->status &= ~NES_FLAG_C;
    set_zn(s, diff);
}

static uint32_t op_branch(px_nes_t *emu, bool cond) {
    int8_t off = (int8_t)fetch8(emu);
    if (!cond) return 2u;
    uint16_t old_pc = emu->s.pc;
    emu->s.pc = (uint16_t)(emu->s.pc + off);
    return ((old_pc & 0xFF00u) != (emu->s.pc & 0xFF00u)) ? 4u : 3u;
}

void nes_cpu_reset(px_nes_t *emu) {
    nes_state_t *s = &emu->s;
    s->a = 0;
    s->x = 0;
    s->y = 0;
    s->sp = 0xFDu;
    s->status = (uint8_t)(NES_FLAG_I | NES_FLAG_U);
    s->nmi_pending = false;
    s->irq_pending = false;
    s->stall_cycles = 0;
    s->pc = read16(emu, 0xFFFCu);
}

uint32_t nes_cpu_step(px_nes_t *emu) {
    nes_state_t *s = &emu->s;

    if (s->stall_cycles > 0) {
        uint32_t c = s->stall_cycles;
        s->stall_cycles = 0;
        return c;
    }

    if (s->nmi_pending) {
        s->nmi_pending = false;
        push16(emu, s->pc);
        push8(emu, (uint8_t)((s->status & ~NES_FLAG_B) | NES_FLAG_U));
        s->status |= NES_FLAG_I;
        s->pc = read16(emu, 0xFFFAu);
        return 7u;
    }

    if ((s->irq_pending || s->mapper.mmc3_irq_pending || s->apu.frame_irq) && !(s->status & NES_FLAG_I)) {
        s->irq_pending = false;
        push16(emu, s->pc);
        push8(emu, (uint8_t)((s->status & ~NES_FLAG_B) | NES_FLAG_U));
        s->status |= NES_FLAG_I;
        s->pc = read16(emu, 0xFFFEu);
        return 7u;
    }

    uint8_t op = fetch8(emu);
    bool pcx = false;
    uint16_t addr = 0;
    uint8_t val = 0;

    switch (op) {
    /* LDA */
    case 0xA9: s->a = fetch8(emu); set_zn(s, s->a); return 2;
    case 0xA5: s->a = nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->a); return 3;
    case 0xB5: s->a = nes_cpu_read(emu, am_zpx(emu)); set_zn(s, s->a); return 4;
    case 0xAD: s->a = nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->a); return 4;
    case 0xBD: s->a = nes_cpu_read(emu, am_abx(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0xB9: s->a = nes_cpu_read(emu, am_aby(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0xA1: s->a = nes_cpu_read(emu, am_izx(emu)); set_zn(s, s->a); return 6;
    case 0xB1: s->a = nes_cpu_read(emu, am_izy(emu, &pcx)); set_zn(s, s->a); return pcx ? 6 : 5;

    /* LDX */
    case 0xA2: s->x = fetch8(emu); set_zn(s, s->x); return 2;
    case 0xA6: s->x = nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->x); return 3;
    case 0xB6: s->x = nes_cpu_read(emu, am_zpy(emu)); set_zn(s, s->x); return 4;
    case 0xAE: s->x = nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->x); return 4;
    case 0xBE: s->x = nes_cpu_read(emu, am_aby(emu, &pcx)); set_zn(s, s->x); return pcx ? 5 : 4;

    /* LDY */
    case 0xA0: s->y = fetch8(emu); set_zn(s, s->y); return 2;
    case 0xA4: s->y = nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->y); return 3;
    case 0xB4: s->y = nes_cpu_read(emu, am_zpx(emu)); set_zn(s, s->y); return 4;
    case 0xAC: s->y = nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->y); return 4;
    case 0xBC: s->y = nes_cpu_read(emu, am_abx(emu, &pcx)); set_zn(s, s->y); return pcx ? 5 : 4;

    /* STA */
    case 0x85: nes_cpu_write(emu, am_zp(emu), s->a); return 3;
    case 0x95: nes_cpu_write(emu, am_zpx(emu), s->a); return 4;
    case 0x8D: nes_cpu_write(emu, am_abs(emu), s->a); return 4;
    case 0x9D: nes_cpu_write(emu, am_abx(emu, NULL), s->a); return 5;
    case 0x99: nes_cpu_write(emu, am_aby(emu, NULL), s->a); return 5;
    case 0x81: nes_cpu_write(emu, am_izx(emu), s->a); return 6;
    case 0x91: nes_cpu_write(emu, am_izy(emu, NULL), s->a); return 6;

    /* STX */
    case 0x86: nes_cpu_write(emu, am_zp(emu), s->x); return 3;
    case 0x96: nes_cpu_write(emu, am_zpy(emu), s->x); return 4;
    case 0x8E: nes_cpu_write(emu, am_abs(emu), s->x); return 4;

    /* STY */
    case 0x84: nes_cpu_write(emu, am_zp(emu), s->y); return 3;
    case 0x94: nes_cpu_write(emu, am_zpx(emu), s->y); return 4;
    case 0x8C: nes_cpu_write(emu, am_abs(emu), s->y); return 4;

    /* Transfers */
    case 0xAA: s->x = s->a; set_zn(s, s->x); return 2;
    case 0xA8: s->y = s->a; set_zn(s, s->y); return 2;
    case 0x8A: s->a = s->x; set_zn(s, s->a); return 2;
    case 0x98: s->a = s->y; set_zn(s, s->a); return 2;
    case 0xBA: s->x = s->sp; set_zn(s, s->x); return 2;
    case 0x9A: s->sp = s->x; return 2;

    /* Stack */
    case 0x48: push8(emu, s->a); return 3;
    case 0x68: s->a = pop8(emu); set_zn(s, s->a); return 4;
    case 0x08: push8(emu, (uint8_t)(s->status | NES_FLAG_B | NES_FLAG_U)); return 3;
    case 0x28: s->status = (uint8_t)((pop8(emu) & ~NES_FLAG_B) | NES_FLAG_U); return 4;

    /* Logical AND */
    case 0x29: s->a &= fetch8(emu); set_zn(s, s->a); return 2;
    case 0x25: s->a &= nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->a); return 3;
    case 0x35: s->a &= nes_cpu_read(emu, am_zpx(emu)); set_zn(s, s->a); return 4;
    case 0x2D: s->a &= nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->a); return 4;
    case 0x3D: s->a &= nes_cpu_read(emu, am_abx(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x39: s->a &= nes_cpu_read(emu, am_aby(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x21: s->a &= nes_cpu_read(emu, am_izx(emu)); set_zn(s, s->a); return 6;
    case 0x31: s->a &= nes_cpu_read(emu, am_izy(emu, &pcx)); set_zn(s, s->a); return pcx ? 6 : 5;

    /* ORA */
    case 0x09: s->a |= fetch8(emu); set_zn(s, s->a); return 2;
    case 0x05: s->a |= nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->a); return 3;
    case 0x15: s->a |= nes_cpu_read(emu, am_zpx(emu)); set_zn(s, s->a); return 4;
    case 0x0D: s->a |= nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->a); return 4;
    case 0x1D: s->a |= nes_cpu_read(emu, am_abx(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x19: s->a |= nes_cpu_read(emu, am_aby(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x01: s->a |= nes_cpu_read(emu, am_izx(emu)); set_zn(s, s->a); return 6;
    case 0x11: s->a |= nes_cpu_read(emu, am_izy(emu, &pcx)); set_zn(s, s->a); return pcx ? 6 : 5;

    /* EOR */
    case 0x49: s->a ^= fetch8(emu); set_zn(s, s->a); return 2;
    case 0x45: s->a ^= nes_cpu_read(emu, am_zp(emu)); set_zn(s, s->a); return 3;
    case 0x55: s->a ^= nes_cpu_read(emu, am_zpx(emu)); set_zn(s, s->a); return 4;
    case 0x4D: s->a ^= nes_cpu_read(emu, am_abs(emu)); set_zn(s, s->a); return 4;
    case 0x5D: s->a ^= nes_cpu_read(emu, am_abx(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x59: s->a ^= nes_cpu_read(emu, am_aby(emu, &pcx)); set_zn(s, s->a); return pcx ? 5 : 4;
    case 0x41: s->a ^= nes_cpu_read(emu, am_izx(emu)); set_zn(s, s->a); return 6;
    case 0x51: s->a ^= nes_cpu_read(emu, am_izy(emu, &pcx)); set_zn(s, s->a); return pcx ? 6 : 5;

    /* BIT */
    case 0x24:
        val = nes_cpu_read(emu, am_zp(emu));
        s->status = (uint8_t)((s->status & ~(NES_FLAG_Z | NES_FLAG_V | NES_FLAG_N)) |
                              ((s->a & val) == 0 ? NES_FLAG_Z : 0u) | (val & (NES_FLAG_V | NES_FLAG_N)));
        return 3;
    case 0x2C:
        val = nes_cpu_read(emu, am_abs(emu));
        s->status = (uint8_t)((s->status & ~(NES_FLAG_Z | NES_FLAG_V | NES_FLAG_N)) |
                              ((s->a & val) == 0 ? NES_FLAG_Z : 0u) | (val & (NES_FLAG_V | NES_FLAG_N)));
        return 4;

    /* ADC */
    case 0x69: op_adc(s, fetch8(emu)); return 2;
    case 0x65: op_adc(s, nes_cpu_read(emu, am_zp(emu))); return 3;
    case 0x75: op_adc(s, nes_cpu_read(emu, am_zpx(emu))); return 4;
    case 0x6D: op_adc(s, nes_cpu_read(emu, am_abs(emu))); return 4;
    case 0x7D: op_adc(s, nes_cpu_read(emu, am_abx(emu, &pcx))); return pcx ? 5 : 4;
    case 0x79: op_adc(s, nes_cpu_read(emu, am_aby(emu, &pcx))); return pcx ? 5 : 4;
    case 0x61: op_adc(s, nes_cpu_read(emu, am_izx(emu))); return 6;
    case 0x71: op_adc(s, nes_cpu_read(emu, am_izy(emu, &pcx))); return pcx ? 6 : 5;

    /* SBC */
    case 0xE9: case 0xEB: op_adc(s, (uint8_t)~fetch8(emu)); return 2;
    case 0xE5: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_zp(emu))); return 3;
    case 0xF5: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_zpx(emu))); return 4;
    case 0xED: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_abs(emu))); return 4;
    case 0xFD: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_abx(emu, &pcx))); return pcx ? 5 : 4;
    case 0xF9: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_aby(emu, &pcx))); return pcx ? 5 : 4;
    case 0xE1: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_izx(emu))); return 6;
    case 0xF1: op_adc(s, (uint8_t)~nes_cpu_read(emu, am_izy(emu, &pcx))); return pcx ? 6 : 5;

    /* CMP / CPX / CPY */
    case 0xC9: op_cmp(s, s->a, fetch8(emu)); return 2;
    case 0xC5: op_cmp(s, s->a, nes_cpu_read(emu, am_zp(emu))); return 3;
    case 0xD5: op_cmp(s, s->a, nes_cpu_read(emu, am_zpx(emu))); return 4;
    case 0xCD: op_cmp(s, s->a, nes_cpu_read(emu, am_abs(emu))); return 4;
    case 0xDD: op_cmp(s, s->a, nes_cpu_read(emu, am_abx(emu, &pcx))); return pcx ? 5 : 4;
    case 0xD9: op_cmp(s, s->a, nes_cpu_read(emu, am_aby(emu, &pcx))); return pcx ? 5 : 4;
    case 0xC1: op_cmp(s, s->a, nes_cpu_read(emu, am_izx(emu))); return 6;
    case 0xD1: op_cmp(s, s->a, nes_cpu_read(emu, am_izy(emu, &pcx))); return pcx ? 6 : 5;

    case 0xE0: op_cmp(s, s->x, fetch8(emu)); return 2;
    case 0xE4: op_cmp(s, s->x, nes_cpu_read(emu, am_zp(emu))); return 3;
    case 0xEC: op_cmp(s, s->x, nes_cpu_read(emu, am_abs(emu))); return 4;

    case 0xC0: op_cmp(s, s->y, fetch8(emu)); return 2;
    case 0xC4: op_cmp(s, s->y, nes_cpu_read(emu, am_zp(emu))); return 3;
    case 0xCC: op_cmp(s, s->y, nes_cpu_read(emu, am_abs(emu))); return 4;

    /* INC / DEC / INX / DEX / INY / DEY */
    case 0xE6: addr = am_zp(emu); val = (uint8_t)(nes_cpu_read(emu, addr) + 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 5;
    case 0xF6: addr = am_zpx(emu); val = (uint8_t)(nes_cpu_read(emu, addr) + 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 6;
    case 0xEE: addr = am_abs(emu); val = (uint8_t)(nes_cpu_read(emu, addr) + 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 6;
    case 0xFE: addr = am_abx(emu, NULL); val = (uint8_t)(nes_cpu_read(emu, addr) + 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 7;

    case 0xC6: addr = am_zp(emu); val = (uint8_t)(nes_cpu_read(emu, addr) - 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 5;
    case 0xD6: addr = am_zpx(emu); val = (uint8_t)(nes_cpu_read(emu, addr) - 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 6;
    case 0xCE: addr = am_abs(emu); val = (uint8_t)(nes_cpu_read(emu, addr) - 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 6;
    case 0xDE: addr = am_abx(emu, NULL); val = (uint8_t)(nes_cpu_read(emu, addr) - 1u); nes_cpu_write(emu, addr, val); set_zn(s, val); return 7;

    case 0xE8: s->x++; set_zn(s, s->x); return 2;
    case 0xCA: s->x--; set_zn(s, s->x); return 2;
    case 0xC8: s->y++; set_zn(s, s->y); return 2;
    case 0x88: s->y--; set_zn(s, s->y); return 2;

    /* Shifts & Rotates */
    case 0x0A: if (s->a & 0x80u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C; s->a <<= 1; set_zn(s, s->a); return 2;
    case 0x06: case 0x16: case 0x0E: case 0x1E: {
        uint32_t cyc = (op == 0x06) ? 5 : (op == 0x1E ? 7 : 6);
        addr = (op == 0x06) ? am_zp(emu) : (op == 0x16 ? am_zpx(emu) : (op == 0x0E ? am_abs(emu) : am_abx(emu, NULL)));
        val = nes_cpu_read(emu, addr);
        if (val & 0x80u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        val <<= 1; nes_cpu_write(emu, addr, val); set_zn(s, val); return cyc;
    }

    case 0x4A: if (s->a & 1u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C; s->a >>= 1; set_zn(s, s->a); return 2;
    case 0x46: case 0x56: case 0x4E: case 0x5E: {
        uint32_t cyc = (op == 0x46) ? 5 : (op == 0x5E ? 7 : 6);
        addr = (op == 0x46) ? am_zp(emu) : (op == 0x56 ? am_zpx(emu) : (op == 0x4E ? am_abs(emu) : am_abx(emu, NULL)));
        val = nes_cpu_read(emu, addr);
        if (val & 1u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        val >>= 1; nes_cpu_write(emu, addr, val); set_zn(s, val); return cyc;
    }

    case 0x2A: {
        uint8_t c = (s->status & NES_FLAG_C) ? 1u : 0u;
        if (s->a & 0x80u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        s->a = (uint8_t)((s->a << 1) | c); set_zn(s, s->a); return 2;
    }
    case 0x26: case 0x36: case 0x2E: case 0x3E: {
        uint32_t cyc = (op == 0x26) ? 5 : (op == 0x3E ? 7 : 6);
        addr = (op == 0x26) ? am_zp(emu) : (op == 0x36 ? am_zpx(emu) : (op == 0x2E ? am_abs(emu) : am_abx(emu, NULL)));
        val = nes_cpu_read(emu, addr);
        uint8_t c = (s->status & NES_FLAG_C) ? 1u : 0u;
        if (val & 0x80u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        val = (uint8_t)((val << 1) | c); nes_cpu_write(emu, addr, val); set_zn(s, val); return cyc;
    }

    case 0x6A: {
        uint8_t c = (s->status & NES_FLAG_C) ? 0x80u : 0u;
        if (s->a & 1u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        s->a = (uint8_t)((s->a >> 1) | c); set_zn(s, s->a); return 2;
    }
    case 0x66: case 0x76: case 0x6E: case 0x7E: {
        uint32_t cyc = (op == 0x66) ? 5 : (op == 0x7E ? 7 : 6);
        addr = (op == 0x66) ? am_zp(emu) : (op == 0x76 ? am_zpx(emu) : (op == 0x6E ? am_abs(emu) : am_abx(emu, NULL)));
        val = nes_cpu_read(emu, addr);
        uint8_t c = (s->status & NES_FLAG_C) ? 0x80u : 0u;
        if (val & 1u) s->status |= NES_FLAG_C; else s->status &= ~NES_FLAG_C;
        val = (uint8_t)((val >> 1) | c); nes_cpu_write(emu, addr, val); set_zn(s, val); return cyc;
    }

    /* Branches */
    case 0x10: return op_branch(emu, (s->status & NES_FLAG_N) == 0);
    case 0x30: return op_branch(emu, (s->status & NES_FLAG_N) != 0);
    case 0x50: return op_branch(emu, (s->status & NES_FLAG_V) == 0);
    case 0x70: return op_branch(emu, (s->status & NES_FLAG_V) != 0);
    case 0x90: return op_branch(emu, (s->status & NES_FLAG_C) == 0);
    case 0xB0: return op_branch(emu, (s->status & NES_FLAG_C) != 0);
    case 0xD0: return op_branch(emu, (s->status & NES_FLAG_Z) == 0);
    case 0xF0: return op_branch(emu, (s->status & NES_FLAG_Z) != 0);

    /* Jumps & Calls */
    case 0x4C: s->pc = fetch16(emu); return 3;
    case 0x6C: s->pc = read16_bug(emu, fetch16(emu)); return 5;
    case 0x20: addr = fetch16(emu); push16(emu, (uint16_t)(s->pc - 1u)); s->pc = addr; return 6;
    case 0x60: s->pc = (uint16_t)(pop16(emu) + 1u); return 6;
    case 0x40: s->status = (uint8_t)((pop8(emu) & ~NES_FLAG_B) | NES_FLAG_U); s->pc = pop16(emu); return 6;
    case 0x00: /* BRK */
        s->pc++;
        push16(emu, s->pc);
        push8(emu, (uint8_t)(s->status | NES_FLAG_B | NES_FLAG_U));
        s->status |= NES_FLAG_I;
        s->pc = read16(emu, 0xFFFEu);
        return 7;

    /* Status flags */
    case 0x18: s->status &= ~NES_FLAG_C; return 2;
    case 0x38: s->status |= NES_FLAG_C; return 2;
    case 0x58: s->status &= ~NES_FLAG_I; return 2;
    case 0x78: s->status |= NES_FLAG_I; return 2;
    case 0xB8: s->status &= ~NES_FLAG_V; return 2;
    case 0xD8: s->status &= ~NES_FLAG_D; return 2;
    case 0xF8: s->status |= NES_FLAG_D; return 2;

    /* NOP + common multi-byte unofficial NOPs */
    case 0xEA: case 0x1A: case 0x3A: case 0x5A: case 0x7A: case 0xDA: case 0xFA: return 2;
    case 0x80: case 0x82: case 0x89: case 0xC2: case 0xE2: (void)fetch8(emu); return 2;
    case 0x04: case 0x44: case 0x64: (void)fetch8(emu); return 3;
    case 0x14: case 0x34: case 0x54: case 0x74: case 0xD4: case 0xF4: (void)fetch8(emu); return 4;
    case 0x0C: (void)fetch16(emu); return 4;
    case 0x1C: case 0x3C: case 0x5C: case 0x7C: case 0xDC: case 0xFC: (void)am_abx(emu, &pcx); return pcx ? 5 : 4;

    default:
        return 2;
    }
}
