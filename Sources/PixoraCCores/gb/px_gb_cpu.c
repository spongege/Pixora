#include "gb_internal.h"

static inline uint16_t get_af(const gb_state_t *s) { return (uint16_t)(((uint16_t)s->a << 8) | (s->f & 0xF0u)); }
static inline uint16_t get_bc(const gb_state_t *s) { return (uint16_t)(((uint16_t)s->b << 8) | s->c); }
static inline uint16_t get_de(const gb_state_t *s) { return (uint16_t)(((uint16_t)s->d << 8) | s->e); }
static inline uint16_t get_hl(const gb_state_t *s) { return (uint16_t)(((uint16_t)s->h << 8) | s->l); }

static inline void set_af(gb_state_t *s, uint16_t v) { s->a = (uint8_t)(v >> 8); s->f = (uint8_t)(v & 0xF0u); }
static inline void set_bc(gb_state_t *s, uint16_t v) { s->b = (uint8_t)(v >> 8); s->c = (uint8_t)(v & 0xFFu); }
static inline void set_de(gb_state_t *s, uint16_t v) { s->d = (uint8_t)(v >> 8); s->e = (uint8_t)(v & 0xFFu); }
static inline void set_hl(gb_state_t *s, uint16_t v) { s->h = (uint8_t)(v >> 8); s->l = (uint8_t)(v & 0xFFu); }

static inline uint8_t fetch8(px_gb_t *emu) {
    return gb_read8(emu, emu->s.pc++);
}

static inline uint16_t fetch16(px_gb_t *emu) {
    uint16_t lo = fetch8(emu);
    uint16_t hi = fetch8(emu);
    return (uint16_t)(lo | (hi << 8));
}

static inline void push16(px_gb_t *emu, uint16_t v) {
    emu->s.sp = (uint16_t)(emu->s.sp - 2u);
    gb_write16(emu, emu->s.sp, v);
}

static inline uint16_t pop16(px_gb_t *emu) {
    uint16_t v = gb_read16(emu, emu->s.sp);
    emu->s.sp = (uint16_t)(emu->s.sp + 2u);
    return v;
}

static uint8_t get_r8(px_gb_t *emu, uint8_t idx) {
    gb_state_t *s = &emu->s;
    switch (idx & 7u) {
    case 0: return s->b;
    case 1: return s->c;
    case 2: return s->d;
    case 3: return s->e;
    case 4: return s->h;
    case 5: return s->l;
    case 6: return gb_read8(emu, get_hl(s));
    default: return s->a;
    }
}

static void set_r8(px_gb_t *emu, uint8_t idx, uint8_t val) {
    gb_state_t *s = &emu->s;
    switch (idx & 7u) {
    case 0: s->b = val; break;
    case 1: s->c = val; break;
    case 2: s->d = val; break;
    case 3: s->e = val; break;
    case 4: s->h = val; break;
    case 5: s->l = val; break;
    case 6: gb_write8(emu, get_hl(s), val); break;
    default: s->a = val; break;
    }
}

static uint16_t get_r16(const gb_state_t *s, uint8_t idx) {
    switch (idx & 3u) {
    case 0: return get_bc(s);
    case 1: return get_de(s);
    case 2: return get_hl(s);
    default: return s->sp;
    }
}

static void set_r16(gb_state_t *s, uint8_t idx, uint16_t val) {
    switch (idx & 3u) {
    case 0: set_bc(s, val); break;
    case 1: set_de(s, val); break;
    case 2: set_hl(s, val); break;
    default: s->sp = val; break;
    }
}

static bool check_cc(const gb_state_t *s, uint8_t cc) {
    switch (cc & 3u) {
    case 0: return (s->f & GB_FLAG_Z) == 0;
    case 1: return (s->f & GB_FLAG_Z) != 0;
    case 2: return (s->f & GB_FLAG_C) == 0;
    default: return (s->f & GB_FLAG_C) != 0;
    }
}

static void alu_op(gb_state_t *s, uint8_t op, uint8_t val) {
    uint8_t a = s->a;
    uint8_t c_in = (s->f & GB_FLAG_C) ? 1u : 0u;
    switch (op & 7u) {
    case 0: { /* ADD */
        uint16_t r = (uint16_t)a + val;
        s->a = (uint8_t)r;
        s->f = (uint8_t)((s->a == 0 ? GB_FLAG_Z : 0) |
                         (((a & 0x0Fu) + (val & 0x0Fu) > 0x0Fu) ? GB_FLAG_H : 0) |
                         ((r > 0xFFu) ? GB_FLAG_C : 0));
        break;
    }
    case 1: { /* ADC */
        uint16_t r = (uint16_t)a + val + c_in;
        s->a = (uint8_t)r;
        s->f = (uint8_t)((s->a == 0 ? GB_FLAG_Z : 0) |
                         (((a & 0x0Fu) + (val & 0x0Fu) + c_in > 0x0Fu) ? GB_FLAG_H : 0) |
                         ((r > 0xFFu) ? GB_FLAG_C : 0));
        break;
    }
    case 2: { /* SUB */
        uint8_t r = (uint8_t)(a - val);
        s->a = r;
        s->f = (uint8_t)(GB_FLAG_N | (r == 0 ? GB_FLAG_Z : 0) |
                         (((a & 0x0Fu) < (val & 0x0Fu)) ? GB_FLAG_H : 0) |
                         ((a < val) ? GB_FLAG_C : 0));
        break;
    }
    case 3: { /* SBC */
        int r = (int)a - (int)val - (int)c_in;
        s->a = (uint8_t)r;
        s->f = (uint8_t)(GB_FLAG_N | (s->a == 0 ? GB_FLAG_Z : 0) |
                         ((((int)(a & 0x0Fu) - (int)(val & 0x0Fu) - (int)c_in) < 0) ? GB_FLAG_H : 0) |
                         ((r < 0) ? GB_FLAG_C : 0));
        break;
    }
    case 4: /* AND */
        s->a &= val;
        s->f = (uint8_t)((s->a == 0 ? GB_FLAG_Z : 0) | GB_FLAG_H);
        break;
    case 5: /* XOR */
        s->a ^= val;
        s->f = (s->a == 0) ? GB_FLAG_Z : 0;
        break;
    case 6: /* OR */
        s->a |= val;
        s->f = (s->a == 0) ? GB_FLAG_Z : 0;
        break;
    default: { /* CP */
        uint8_t r = (uint8_t)(a - val);
        s->f = (uint8_t)(GB_FLAG_N | (r == 0 ? GB_FLAG_Z : 0) |
                         (((a & 0x0Fu) < (val & 0x0Fu)) ? GB_FLAG_H : 0) |
                         ((a < val) ? GB_FLAG_C : 0));
        break;
    }
    }
}

static uint32_t exec_cb(px_gb_t *emu) {
    gb_state_t *s = &emu->s;
    uint8_t op = fetch8(emu);
    uint8_t r_idx = op & 7u;
    uint8_t bit = (op >> 3) & 7u;
    uint8_t val = get_r8(emu, r_idx);
    uint32_t cycles = (r_idx == 6u) ? 16u : 8u;

    switch (op >> 6) {
    case 0: { /* Rotates & Shifts */
        uint8_t c_old = (s->f & GB_FLAG_C) ? 1u : 0u;
        uint8_t c_new = 0;
        switch (bit) {
        case 0: /* RLC */ c_new = (val >> 7) & 1u; val = (uint8_t)((val << 1) | c_new); break;
        case 1: /* RRC */ c_new = val & 1u; val = (uint8_t)((val >> 1) | (c_new << 7)); break;
        case 2: /* RL  */ c_new = (val >> 7) & 1u; val = (uint8_t)((val << 1) | c_old); break;
        case 3: /* RR  */ c_new = val & 1u; val = (uint8_t)((val >> 1) | (c_old << 7)); break;
        case 4: /* SLA */ c_new = (val >> 7) & 1u; val = (uint8_t)(val << 1); break;
        case 5: /* SRA */ c_new = val & 1u; val = (uint8_t)((val >> 1) | (val & 0x80u)); break;
        case 6: /* SWAP*/ c_new = 0; val = (uint8_t)((val >> 4) | (val << 4)); break;
        default:/* SRL */ c_new = val & 1u; val >>= 1; break;
        }
        s->f = (uint8_t)((val == 0 ? GB_FLAG_Z : 0) | (c_new ? GB_FLAG_C : 0));
        set_r8(emu, r_idx, val);
        return cycles;
    }
    case 1: /* BIT */
        s->f = (uint8_t)((s->f & GB_FLAG_C) | GB_FLAG_H |
                         (((val & (1u << bit)) == 0) ? GB_FLAG_Z : 0));
        return (r_idx == 6u) ? 12u : 8u;
    case 2: /* RES */
        set_r8(emu, r_idx, (uint8_t)(val & ~(1u << bit)));
        return cycles;
    default: /* SET */
        set_r8(emu, r_idx, (uint8_t)(val | (1u << bit)));
        return cycles;
    }
}

static uint16_t add_sp_e8(gb_state_t *s, int8_t offset) {
    uint16_t sp = s->sp;
    uint16_t u = (uint16_t)(uint8_t)offset;
    s->f = (uint8_t)((((sp & 0x0Fu) + (u & 0x0Fu) > 0x0Fu) ? GB_FLAG_H : 0) |
                     (((sp & 0xFFu) + (u & 0xFFu) > 0xFFu) ? GB_FLAG_C : 0));
    return (uint16_t)(sp + offset);
}

static uint32_t handle_interrupts(px_gb_t *emu) {
    gb_state_t *s = &emu->s;
    uint8_t pending = (uint8_t)(s->ie & s->io[0x0F] & 0x1Fu);
    if (pending == 0) return 0;

    s->halted = false;
    s->stopped = false;
    if (!s->ime) return 0;

    for (uint8_t i = 0; i < 5; ++i) {
        if (pending & (1u << i)) {
            s->ime = false;
            s->io[0x0F] &= (uint8_t)~(1u << i);
            push16(emu, s->pc);
            s->pc = (uint16_t)(0x0040u + i * 8u);
            return 20u;
        }
    }
    return 0;
}

uint32_t gb_cpu_step(px_gb_t *emu) {
    gb_state_t *s = &emu->s;

    uint32_t irq_cycles = handle_interrupts(emu);
    if (irq_cycles > 0) return irq_cycles;

    if (s->halted || s->stopped) {
        return 4u;
    }

    bool enable_ime_after = s->ime_pending;
    s->ime_pending = false;

    uint8_t op = fetch8(emu);
    uint32_t cycles = 4u;

    /* Block 1: 0x40..0x7F (LD r8, r8 & HALT) */
    if (op >= 0x40u && op <= 0x7Fu) {
        if (op == 0x76u) {
            s->halted = true;
            cycles = 4u;
        } else {
            uint8_t dst = (op >> 3) & 7u;
            uint8_t src = op & 7u;
            set_r8(emu, dst, get_r8(emu, src));
            cycles = (dst == 6u || src == 6u) ? 8u : 4u;
        }
    }
    /* Block 2: 0x80..0xBF (ALU A, r8) */
    else if (op >= 0x80u && op <= 0xBFu) {
        uint8_t src = op & 7u;
        alu_op(s, (op >> 3) & 7u, get_r8(emu, src));
        cycles = (src == 6u) ? 8u : 4u;
    }
    else {
        switch (op) {
        case 0x00: cycles = 4; break; /* NOP */
        case 0x10: /* STOP (and CGB speed switch) */
            (void)fetch8(emu);
            if (s->is_cgb && s->speed_switch_armed) {
                s->double_speed = !s->double_speed;
                s->speed_switch_armed = false;
            } else {
                s->stopped = true;
            }
            cycles = 4;
            break;

        case 0x01: case 0x11: case 0x21: case 0x31:
            set_r16(s, (op >> 4) & 3u, fetch16(emu));
            cycles = 12;
            break;

        case 0x02: gb_write8(emu, get_bc(s), s->a); cycles = 8; break;
        case 0x12: gb_write8(emu, get_de(s), s->a); cycles = 8; break;
        case 0x22: { uint16_t hl = get_hl(s); gb_write8(emu, hl, s->a); set_hl(s, (uint16_t)(hl + 1u)); cycles = 8; break; }
        case 0x32: { uint16_t hl = get_hl(s); gb_write8(emu, hl, s->a); set_hl(s, (uint16_t)(hl - 1u)); cycles = 8; break; }

        case 0x0A: s->a = gb_read8(emu, get_bc(s)); cycles = 8; break;
        case 0x1A: s->a = gb_read8(emu, get_de(s)); cycles = 8; break;
        case 0x2A: { uint16_t hl = get_hl(s); s->a = gb_read8(emu, hl); set_hl(s, (uint16_t)(hl + 1u)); cycles = 8; break; }
        case 0x3A: { uint16_t hl = get_hl(s); s->a = gb_read8(emu, hl); set_hl(s, (uint16_t)(hl - 1u)); cycles = 8; break; }

        case 0x08: gb_write16(emu, fetch16(emu), s->sp); cycles = 20; break;

        case 0x03: case 0x13: case 0x23: case 0x33: {
            uint8_t idx = (op >> 4) & 3u;
            set_r16(s, idx, (uint16_t)(get_r16(s, idx) + 1u));
            cycles = 8;
            break;
        }
        case 0x0B: case 0x1B: case 0x2B: case 0x3B: {
            uint8_t idx = (op >> 4) & 3u;
            set_r16(s, idx, (uint16_t)(get_r16(s, idx) - 1u));
            cycles = 8;
            break;
        }

        case 0x04: case 0x0C: case 0x14: case 0x1C:
        case 0x24: case 0x2C: case 0x34: case 0x3C: { /* INC r8 */
            uint8_t idx = (op >> 3) & 7u;
            uint8_t v = get_r8(emu, idx);
            uint8_t r = (uint8_t)(v + 1u);
            set_r8(emu, idx, r);
            s->f = (uint8_t)((s->f & GB_FLAG_C) | (r == 0 ? GB_FLAG_Z : 0) |
                             (((v & 0x0Fu) == 0x0Fu) ? GB_FLAG_H : 0));
            cycles = (idx == 6u) ? 12u : 4u;
            break;
        }
        case 0x05: case 0x0D: case 0x15: case 0x1D:
        case 0x25: case 0x2D: case 0x35: case 0x3D: { /* DEC r8 */
            uint8_t idx = (op >> 3) & 7u;
            uint8_t v = get_r8(emu, idx);
            uint8_t r = (uint8_t)(v - 1u);
            set_r8(emu, idx, r);
            s->f = (uint8_t)((s->f & GB_FLAG_C) | GB_FLAG_N | (r == 0 ? GB_FLAG_Z : 0) |
                             (((v & 0x0Fu) == 0u) ? GB_FLAG_H : 0));
            cycles = (idx == 6u) ? 12u : 4u;
            break;
        }

        case 0x06: case 0x0E: case 0x16: case 0x1E:
        case 0x26: case 0x2E: case 0x36: case 0x3E: { /* LD r8, d8 */
            uint8_t idx = (op >> 3) & 7u;
            set_r8(emu, idx, fetch8(emu));
            cycles = (idx == 6u) ? 12u : 8u;
            break;
        }

        case 0x07: { /* RLCA */
            uint8_t c = (s->a >> 7) & 1u;
            s->a = (uint8_t)((s->a << 1) | c);
            s->f = c ? GB_FLAG_C : 0;
            cycles = 4;
            break;
        }
        case 0x0F: { /* RRCA */
            uint8_t c = s->a & 1u;
            s->a = (uint8_t)((s->a >> 1) | (c << 7));
            s->f = c ? GB_FLAG_C : 0;
            cycles = 4;
            break;
        }
        case 0x17: { /* RLA */
            uint8_t c = (s->a >> 7) & 1u;
            uint8_t old_c = (s->f & GB_FLAG_C) ? 1u : 0u;
            s->a = (uint8_t)((s->a << 1) | old_c);
            s->f = c ? GB_FLAG_C : 0;
            cycles = 4;
            break;
        }
        case 0x1F: { /* RRA */
            uint8_t c = s->a & 1u;
            uint8_t old_c = (s->f & GB_FLAG_C) ? 1u : 0u;
            s->a = (uint8_t)((s->a >> 1) | (old_c << 7));
            s->f = c ? GB_FLAG_C : 0;
            cycles = 4;
            break;
        }

        case 0x09: case 0x19: case 0x29: case 0x39: { /* ADD HL, r16 */
            uint16_t hl = get_hl(s);
            uint16_t v = get_r16(s, (op >> 4) & 3u);
            uint32_t r = (uint32_t)hl + v;
            set_hl(s, (uint16_t)r);
            s->f = (uint8_t)((s->f & GB_FLAG_Z) |
                             (((hl & 0x0FFFu) + (v & 0x0FFFu) > 0x0FFFu) ? GB_FLAG_H : 0) |
                             ((r > 0xFFFFu) ? GB_FLAG_C : 0));
            cycles = 8;
            break;
        }

        case 0x18: { /* JR e8 */
            int8_t off = (int8_t)fetch8(emu);
            s->pc = (uint16_t)(s->pc + off);
            cycles = 12;
            break;
        }
        case 0x20: case 0x28: case 0x30: case 0x38: { /* JR cc, e8 */
            int8_t off = (int8_t)fetch8(emu);
            if (check_cc(s, (op >> 3) & 3u)) {
                s->pc = (uint16_t)(s->pc + off);
                cycles = 12;
            } else {
                cycles = 8;
            }
            break;
        }

        case 0x27: { /* DAA */
            uint8_t adj = 0;
            bool set_c = (s->f & GB_FLAG_C) != 0;
            if (s->f & GB_FLAG_N) {
                if (s->f & GB_FLAG_H) adj |= 0x06u;
                if (set_c) adj |= 0x60u;
                s->a = (uint8_t)(s->a - adj);
            } else {
                if ((s->f & GB_FLAG_H) || (s->a & 0x0Fu) > 0x09u) adj |= 0x06u;
                if (set_c || s->a > 0x99u) { adj |= 0x60u; set_c = true; }
                s->a = (uint8_t)(s->a + adj);
            }
            s->f = (uint8_t)((s->f & GB_FLAG_N) | (s->a == 0 ? GB_FLAG_Z : 0) | (set_c ? GB_FLAG_C : 0));
            cycles = 4;
            break;
        }
        case 0x2F: /* CPL */
            s->a = (uint8_t)~s->a;
            s->f |= (uint8_t)(GB_FLAG_N | GB_FLAG_H);
            cycles = 4;
            break;
        case 0x37: /* SCF */
            s->f = (uint8_t)((s->f & GB_FLAG_Z) | GB_FLAG_C);
            cycles = 4;
            break;
        case 0x3F: /* CCF */
            s->f = (uint8_t)((s->f & GB_FLAG_Z) | ((s->f & GB_FLAG_C) ? 0u : GB_FLAG_C));
            cycles = 4;
            break;

        /* Block 3: 0xC0..0xFF */
        case 0xC0: case 0xC8: case 0xD0: case 0xD8: /* RET cc */
            if (check_cc(s, (op >> 3) & 3u)) { s->pc = pop16(emu); cycles = 20; }
            else { cycles = 8; }
            break;
        case 0xC9: s->pc = pop16(emu); cycles = 16; break; /* RET */
        case 0xD9: s->pc = pop16(emu); s->ime = true; cycles = 16; break; /* RETI */

        case 0xC1: set_bc(s, pop16(emu)); cycles = 12; break;
        case 0xD1: set_de(s, pop16(emu)); cycles = 12; break;
        case 0xE1: set_hl(s, pop16(emu)); cycles = 12; break;
        case 0xF1: set_af(s, pop16(emu)); cycles = 12; break;

        case 0xC5: push16(emu, get_bc(s)); cycles = 16; break;
        case 0xD5: push16(emu, get_de(s)); cycles = 16; break;
        case 0xE5: push16(emu, get_hl(s)); cycles = 16; break;
        case 0xF5: push16(emu, get_af(s)); cycles = 16; break;

        case 0xC2: case 0xCA: case 0xD2: case 0xDA: { /* JP cc, a16 */
            uint16_t addr = fetch16(emu);
            if (check_cc(s, (op >> 3) & 3u)) { s->pc = addr; cycles = 16; }
            else { cycles = 12; }
            break;
        }
        case 0xC3: s->pc = fetch16(emu); cycles = 16; break; /* JP a16 */
        case 0xE9: s->pc = get_hl(s); cycles = 4; break;     /* JP HL */

        case 0xC4: case 0xCC: case 0xD4: case 0xDC: { /* CALL cc, a16 */
            uint16_t addr = fetch16(emu);
            if (check_cc(s, (op >> 3) & 3u)) { push16(emu, s->pc); s->pc = addr; cycles = 24; }
            else { cycles = 12; }
            break;
        }
        case 0xCD: { uint16_t addr = fetch16(emu); push16(emu, s->pc); s->pc = addr; cycles = 24; break; }

        case 0xC6: case 0xCE: case 0xD6: case 0xDE:
        case 0xE6: case 0xEE: case 0xF6: case 0xFE: /* ALU A, d8 */
            alu_op(s, (op >> 3) & 7u, fetch8(emu));
            cycles = 8;
            break;

        case 0xC7: case 0xCF: case 0xD7: case 0xDF:
        case 0xE7: case 0xEF: case 0xF7: case 0xFF: /* RST */
            push16(emu, s->pc);
            s->pc = (uint16_t)(op & 0x38u);
            cycles = 16;
            break;

        case 0xCB: cycles = exec_cb(emu); break;

        case 0xE0: gb_write8(emu, (uint16_t)(0xFF00u | fetch8(emu)), s->a); cycles = 12; break;
        case 0xF0: s->a = gb_read8(emu, (uint16_t)(0xFF00u | fetch8(emu))); cycles = 12; break;
        case 0xE2: gb_write8(emu, (uint16_t)(0xFF00u | s->c), s->a); cycles = 8; break;
        case 0xF2: s->a = gb_read8(emu, (uint16_t)(0xFF00u | s->c)); cycles = 8; break;
        case 0xEA: gb_write8(emu, fetch16(emu), s->a); cycles = 16; break;
        case 0xFA: s->a = gb_read8(emu, fetch16(emu)); cycles = 16; break;

        case 0xE8: s->sp = add_sp_e8(s, (int8_t)fetch8(emu)); cycles = 16; break;
        case 0xF8: set_hl(s, add_sp_e8(s, (int8_t)fetch8(emu))); cycles = 12; break;
        case 0xF9: s->sp = get_hl(s); cycles = 8; break;

        case 0xF3: s->ime = false; s->ime_pending = false; cycles = 4; break; /* DI */
        case 0xFB: s->ime_pending = true; cycles = 4; break; /* EI (takes effect after next instruction) */

        default: /* Undefined opcodes behave as NOP */
            cycles = 4;
            break;
        }
    }

    if (enable_ime_after) {
        s->ime = true;
    }
    return cycles;
}
