#include "gb_internal.h"
#include <string.h>

void gb_request_irq(px_gb_t *emu, uint8_t mask) {
    emu->s.io[0x0F] |= mask;
}

static uint8_t gb_read_joyp(const px_gb_t *emu) {
    uint8_t select = emu->s.io[0x00] & 0x30u;
    uint8_t low = 0x0Fu;
    uint32_t b = emu->buttons;

    if ((select & 0x10u) == 0) { /* D-Pad selected */
        if (b & PX_BTN_RIGHT) low &= ~0x01u;
        if (b & PX_BTN_LEFT)  low &= ~0x02u;
        if (b & PX_BTN_UP)    low &= ~0x04u;
        if (b & PX_BTN_DOWN)  low &= ~0x08u;
    }
    if ((select & 0x20u) == 0) { /* Action buttons selected */
        if (b & PX_BTN_A)      low &= ~0x01u;
        if (b & PX_BTN_B)      low &= ~0x02u;
        if (b & PX_BTN_SELECT) low &= ~0x04u;
        if (b & PX_BTN_START)  low &= ~0x08u;
    }
    return (uint8_t)(0xC0u | select | low);
}

static size_t gb_effective_rom_bank0(const px_gb_t *emu) {
    if (emu->s.mbc_type == GB_MBC_1 && emu->s.mbc_mode == 1) {
        size_t bank = ((size_t)(emu->s.ram_bank & 0x03u) << 5);
        return bank % (emu->rom_bank_count ? emu->rom_bank_count : 1);
    }
    return 0;
}

static size_t gb_effective_rom_bank1(const px_gb_t *emu) {
    size_t bank = emu->s.rom_bank;
    if (emu->s.mbc_type == GB_MBC_NONE) {
        bank = 1;
    } else if (emu->s.mbc_type == GB_MBC_1) {
        bank = (size_t)(emu->s.rom_bank & 0x1Fu);
        if (bank == 0) bank = 1;
        bank |= ((size_t)(emu->s.ram_bank & 0x03u) << 5);
    } else if (emu->s.mbc_type == GB_MBC_2) {
        bank = emu->s.rom_bank & 0x0Fu;
        if (bank == 0) bank = 1;
    } else if (emu->s.mbc_type == GB_MBC_3) {
        bank = emu->s.rom_bank & 0x7Fu;
        if (bank == 0) bank = 1;
    } else if (emu->s.mbc_type == GB_MBC_5) {
        bank = emu->s.rom_bank & 0x1FFu;
    }
    if (emu->rom_bank_count == 0) return 0;
    return bank % emu->rom_bank_count;
}

static size_t gb_effective_ram_offset(const px_gb_t *emu, uint16_t addr) {
    if (!emu->sram || emu->sram_size == 0) return 0;
    if (emu->s.mbc_type == GB_MBC_2) {
        return (size_t)(addr & 0x01FFu) % emu->sram_size;
    }
    size_t bank = 0;
    if (emu->s.mbc_type == GB_MBC_1) {
        bank = (emu->s.mbc_mode == 1) ? (size_t)(emu->s.ram_bank & 0x03u) : 0;
    } else if (emu->s.mbc_type == GB_MBC_3) {
        bank = (size_t)(emu->s.ram_bank & 0x03u);
    } else if (emu->s.mbc_type == GB_MBC_5) {
        bank = (size_t)(emu->s.ram_bank & 0x0Fu);
    }
    return (bank * 0x2000u + (size_t)(addr - 0xA000u)) % emu->sram_size;
}

static void gb_mbc_write(px_gb_t *emu, uint16_t addr, uint8_t val) {
    gb_state_t *s = &emu->s;
    switch (s->mbc_type) {
    case GB_MBC_NONE:
        break;
    case GB_MBC_1:
        if (addr < 0x2000u) {
            s->ram_enabled = ((val & 0x0Fu) == 0x0Au);
        } else if (addr < 0x4000u) {
            uint8_t bank = val & 0x1Fu;
            s->rom_bank = (bank == 0) ? 1 : bank;
        } else if (addr < 0x6000u) {
            s->ram_bank = val & 0x03u;
        } else {
            s->mbc_mode = val & 0x01u;
        }
        break;
    case GB_MBC_2:
        if (addr < 0x4000u) {
            if ((addr & 0x0100u) == 0) {
                s->ram_enabled = ((val & 0x0Fu) == 0x0Au);
            } else {
                uint8_t bank = val & 0x0Fu;
                s->rom_bank = (bank == 0) ? 1 : bank;
            }
        }
        break;
    case GB_MBC_3:
        if (addr < 0x2000u) {
            s->ram_enabled = ((val & 0x0Fu) == 0x0Au);
        } else if (addr < 0x4000u) {
            uint8_t bank = val & 0x7Fu;
            s->rom_bank = (bank == 0) ? 1 : bank;
        } else if (addr < 0x6000u) {
            s->ram_bank = val;
        } else {
            if (s->rtc_latch_prev == 0x00u && val == 0x01u) {
                memcpy(s->rtc_latched, s->rtc_regs, sizeof(s->rtc_regs));
            }
            s->rtc_latch_prev = val;
        }
        break;
    case GB_MBC_5:
        if (addr < 0x2000u) {
            s->ram_enabled = ((val & 0x0Fu) == 0x0Au);
        } else if (addr < 0x3000u) {
            s->rom_bank = (uint16_t)((s->rom_bank & 0x100u) | val);
        } else if (addr < 0x4000u) {
            s->rom_bank = (uint16_t)((s->rom_bank & 0x0FFu) | ((uint16_t)(val & 0x01u) << 8));
        } else if (addr < 0x6000u) {
            s->ram_bank = val & 0x0Fu;
        }
        break;
    default:
        break;
    }
}

void gb_hdma_hblank_step(px_gb_t *emu) {
    gb_state_t *s = &emu->s;
    if (!s->is_cgb || !s->hdma_active) return;

    for (uint16_t i = 0; i < 16; ++i) {
        uint8_t b = gb_read8(emu, s->hdma_src++);
        s->vram[s->vram_bank & 1u][s->hdma_dst & 0x1FFFu] = b;
        s->hdma_dst++;
    }
    if (s->hdma_blocks == 0) {
        s->hdma_active = false;
        s->io[0x55] = 0xFFu;
    } else {
        s->hdma_blocks--;
        s->io[0x55] = s->hdma_blocks;
    }
}

uint8_t gb_read8(px_gb_t *emu, uint16_t addr) {
    gb_state_t *s = &emu->s;

    if (addr < 0x4000u) {
        if (!emu->rom) return 0xFFu;
        size_t off = gb_effective_rom_bank0(emu) * 0x4000u + addr;
        return (off < emu->rom_size) ? emu->rom[off] : 0xFFu;
    }
    if (addr < 0x8000u) {
        if (!emu->rom) return 0xFFu;
        size_t off = gb_effective_rom_bank1(emu) * 0x4000u + (size_t)(addr - 0x4000u);
        return (off < emu->rom_size) ? emu->rom[off] : 0xFFu;
    }
    if (addr < 0xA000u) {
        return s->vram[s->is_cgb ? (s->vram_bank & 1u) : 0][addr - 0x8000u];
    }
    if (addr < 0xC000u) {
        if (!s->ram_enabled) return 0xFFu;
        if (s->mbc_type == GB_MBC_3 && s->ram_bank >= 0x08u && s->ram_bank <= 0x0Cu) {
            return s->rtc_latched[s->ram_bank - 0x08u];
        }
        if (!emu->sram || emu->sram_size == 0) return 0xFFu;
        uint8_t v = emu->sram[gb_effective_ram_offset(emu, addr)];
        return (s->mbc_type == GB_MBC_2) ? (uint8_t)(v | 0xF0u) : v;
    }
    if (addr < 0xD000u) {
        return s->wram[0][addr - 0xC000u];
    }
    if (addr < 0xE000u) {
        uint8_t bank = s->is_cgb ? (s->wram_bank & 0x07u) : 1u;
        if (bank == 0) bank = 1;
        return s->wram[bank][addr - 0xD000u];
    }
    if (addr < 0xFE00u) {
        return gb_read8(emu, (uint16_t)(addr - 0x2000u));
    }
    if (addr < 0xFEA0u) {
        return s->oam[addr - 0xFE00u];
    }
    if (addr < 0xFF00u) {
        return 0xFFu;
    }
    if (addr < 0xFF80u) {
        uint8_t reg = (uint8_t)(addr & 0x7Fu);
        if (reg == 0x00u) return gb_read_joyp(emu);
        if (reg == 0x04u) return (uint8_t)(s->div_counter >> 8);
        if (reg == 0x0Fu) return (uint8_t)(s->io[0x0F] | 0xE0u);
        if (reg >= 0x10u && reg <= 0x3Fu) return gb_apu_read(emu, reg);
        if (reg == 0x41u) return (uint8_t)(s->io[0x41] | 0x80u);
        if (reg == 0x4Du && s->is_cgb) {
            return (uint8_t)((s->double_speed ? 0x80u : 0x00u) |
                             (s->speed_switch_armed ? 0x01u : 0x00u) | 0x7Eu);
        }
        if (reg == 0x4Fu && s->is_cgb) return (uint8_t)(0xFEu | (s->vram_bank & 1u));
        if (reg == 0x55u && s->is_cgb) {
            return s->hdma_active ? s->hdma_blocks : 0xFFu;
        }
        if (reg == 0x68u && s->is_cgb) return (uint8_t)(s->bcps | 0x40u);
        if (reg == 0x69u && s->is_cgb) return s->bg_pal_raw[s->bcps & 0x3Fu];
        if (reg == 0x6Au && s->is_cgb) return (uint8_t)(s->ocps | 0x40u);
        if (reg == 0x6Bu && s->is_cgb) return s->obj_pal_raw[s->ocps & 0x3Fu];
        if (reg == 0x70u && s->is_cgb) return (uint8_t)(0xF8u | (s->wram_bank & 0x07u));
        return s->io[reg];
    }
    if (addr < 0xFFFFu) {
        return s->hram[addr - 0xFF80u];
    }
    return s->ie;
}

void gb_write8(px_gb_t *emu, uint16_t addr, uint8_t val) {
    gb_state_t *s = &emu->s;

    if (addr < 0x8000u) {
        gb_mbc_write(emu, addr, val);
        return;
    }
    if (addr < 0xA000u) {
        s->vram[s->is_cgb ? (s->vram_bank & 1u) : 0][addr - 0x8000u] = val;
        return;
    }
    if (addr < 0xC000u) {
        if (!s->ram_enabled) return;
        if (s->mbc_type == GB_MBC_3 && s->ram_bank >= 0x08u && s->ram_bank <= 0x0Cu) {
            s->rtc_regs[s->ram_bank - 0x08u] = val;
            return;
        }
        if (!emu->sram || emu->sram_size == 0) return;
        size_t off = gb_effective_ram_offset(emu, addr);
        uint8_t stored = (s->mbc_type == GB_MBC_2) ? (uint8_t)(val & 0x0Fu) : val;
        if (emu->sram[off] != stored) {
            emu->sram[off] = stored;
            emu->sram_dirty = true;
        }
        return;
    }
    if (addr < 0xD000u) {
        s->wram[0][addr - 0xC000u] = val;
        return;
    }
    if (addr < 0xE000u) {
        uint8_t bank = s->is_cgb ? (s->wram_bank & 0x07u) : 1u;
        if (bank == 0) bank = 1;
        s->wram[bank][addr - 0xD000u] = val;
        return;
    }
    if (addr < 0xFE00u) {
        gb_write8(emu, (uint16_t)(addr - 0x2000u), val);
        return;
    }
    if (addr < 0xFEA0u) {
        s->oam[addr - 0xFE00u] = val;
        return;
    }
    if (addr < 0xFF00u) {
        return;
    }
    if (addr < 0xFF80u) {
        uint8_t reg = (uint8_t)(addr & 0x7Fu);
        if (reg == 0x00u) {
            s->io[0x00] = (uint8_t)(val & 0x30u);
            return;
        }
        if (reg == 0x04u) {
            s->div_counter = 0;
            s->io[0x04] = 0;
            return;
        }
        if (reg == 0x0Fu) {
            s->io[0x0F] = (uint8_t)(val & 0x1Fu);
            return;
        }
        if (reg >= 0x10u && reg <= 0x3Fu) {
            gb_apu_write(emu, reg, val);
            return;
        }
        if (reg == 0x40u) {
            uint8_t prev = s->io[0x40];
            s->io[0x40] = val;
            if ((prev & 0x80u) && !(val & 0x80u)) {
                /* LCD turned off */
                s->io[0x44] = 0;
                s->ppu_cycles = 0;
                s->ppu_mode = 0;
                s->io[0x41] &= ~0x03u;
                s->window_line = 0;
            }
            return;
        }
        if (reg == 0x41u) {
            s->io[0x41] = (uint8_t)((s->io[0x41] & 0x07u) | (val & 0x78u));
            return;
        }
        if (reg == 0x44u) {
            return; /* LY is read-only */
        }
        if (reg == 0x46u) {
            /* OAM DMA transfer */
            s->io[0x46] = val;
            uint16_t src = (uint16_t)val << 8;
            for (uint16_t i = 0; i < 0xA0u; ++i) {
                s->oam[i] = gb_read8(emu, (uint16_t)(src + i));
            }
            return;
        }
        if (reg == 0x4Du && s->is_cgb) {
            s->speed_switch_armed = (val & 0x01u) != 0;
            return;
        }
        if (reg == 0x4Fu && s->is_cgb) {
            s->vram_bank = val & 0x01u;
            return;
        }
        if (reg == 0x51u && s->is_cgb) {
            s->hdma_src = (uint16_t)((s->hdma_src & 0x00F0u) | ((uint16_t)val << 8));
            return;
        }
        if (reg == 0x52u && s->is_cgb) {
            s->hdma_src = (uint16_t)((s->hdma_src & 0xFF00u) | (val & 0xF0u));
            return;
        }
        if (reg == 0x53u && s->is_cgb) {
            s->hdma_dst = (uint16_t)((s->hdma_dst & 0x00F0u) | ((uint16_t)(val & 0x1Fu) << 8));
            return;
        }
        if (reg == 0x54u && s->is_cgb) {
            s->hdma_dst = (uint16_t)((s->hdma_dst & 0x1F00u) | (val & 0xF0u));
            return;
        }
        if (reg == 0x55u && s->is_cgb) {
            if (s->hdma_active && (val & 0x80u) == 0) {
                s->hdma_active = false;
                s->io[0x55] = (uint8_t)(s->hdma_blocks | 0x80u);
                return;
            }
            uint8_t blocks = val & 0x7Fu;
            if ((val & 0x80u) == 0) {
                /* General-purpose immediate DMA */
                size_t len = ((size_t)blocks + 1u) * 16u;
                for (size_t i = 0; i < len; ++i) {
                    uint8_t b = gb_read8(emu, s->hdma_src++);
                    s->vram[s->vram_bank & 1u][s->hdma_dst & 0x1FFFu] = b;
                    s->hdma_dst++;
                }
                s->hdma_active = false;
                s->io[0x55] = 0xFFu;
            } else {
                /* HBlank DMA */
                s->hdma_blocks = blocks;
                s->hdma_active = true;
                s->io[0x55] = blocks;
            }
            return;
        }
        if (reg == 0x68u && s->is_cgb) {
            s->bcps = val;
            return;
        }
        if (reg == 0x69u && s->is_cgb) {
            s->bg_pal_raw[s->bcps & 0x3Fu] = val;
            if (s->bcps & 0x80u) {
                s->bcps = (uint8_t)((s->bcps & 0x80u) | ((s->bcps + 1u) & 0x3Fu));
            }
            return;
        }
        if (reg == 0x6Au && s->is_cgb) {
            s->ocps = val;
            return;
        }
        if (reg == 0x6Bu && s->is_cgb) {
            s->obj_pal_raw[s->ocps & 0x3Fu] = val;
            if (s->ocps & 0x80u) {
                s->ocps = (uint8_t)((s->ocps & 0x80u) | ((s->ocps + 1u) & 0x3Fu));
            }
            return;
        }
        if (reg == 0x70u && s->is_cgb) {
            s->wram_bank = val & 0x07u;
            if (s->wram_bank == 0) s->wram_bank = 1;
            return;
        }
        s->io[reg] = val;
        return;
    }
    if (addr < 0xFFFFu) {
        s->hram[addr - 0xFF80u] = val;
        return;
    }
    s->ie = val;
}

uint16_t gb_read16(px_gb_t *emu, uint16_t addr) {
    uint16_t lo = gb_read8(emu, addr);
    uint16_t hi = gb_read8(emu, (uint16_t)(addr + 1u));
    return (uint16_t)(lo | (hi << 8));
}

void gb_write16(px_gb_t *emu, uint16_t addr, uint16_t val) {
    gb_write8(emu, addr, (uint8_t)(val & 0xFFu));
    gb_write8(emu, (uint16_t)(addr + 1u), (uint8_t)(val >> 8));
}

void gb_timer_step(px_gb_t *emu, uint32_t cycles) {
    gb_state_t *s = &emu->s;
    s->div_counter = (uint16_t)(s->div_counter + cycles);
    s->io[0x04] = (uint8_t)(s->div_counter >> 8);

    uint8_t tac = s->io[0x07];
    if ((tac & 0x04u) == 0) return;

    static const uint16_t k_periods[4] = { 1024, 16, 64, 256 };
    uint16_t period = k_periods[tac & 0x03u];
    s->tima_cycles = (uint16_t)(s->tima_cycles + cycles);
    while (s->tima_cycles >= period) {
        s->tima_cycles = (uint16_t)(s->tima_cycles - period);
        if (s->io[0x05] == 0xFFu) {
            s->io[0x05] = s->io[0x06];
            gb_request_irq(emu, GB_IRQ_TIMER);
        } else {
            s->io[0x05]++;
        }
    }
}
