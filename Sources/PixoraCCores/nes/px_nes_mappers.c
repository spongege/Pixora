#include "nes_internal.h"
#include <stdlib.h>
#include <string.h>

bool nes_load_ines(px_nes_t *emu, const uint8_t *data, size_t size) {
    if (!emu || !data || size < 16u) return false;
    if (data[0] != 0x4Eu || data[1] != 0x45u || data[2] != 0x53u || data[3] != 0x1Au) {
        return false;
    }

    size_t prg_banks = data[4];
    size_t chr_banks = data[5];
    uint8_t flags6 = data[6];
    uint8_t flags7 = data[7];

    uint8_t mapper = (uint8_t)((flags6 >> 4) | (flags7 & 0xF0u));
    /* Support iNES 2.0 upper bank bits if present */
    if ((flags7 & 0x0Cu) == 0x08u && size >= 16u) {
        prg_banks |= ((size_t)(data[9] & 0x0Fu) << 8);
        chr_banks |= ((size_t)(data[9] >> 4) << 8);
    }

    if (prg_banks == 0) return false;

    size_t offset = 16u + ((flags6 & 0x04u) ? 512u : 0u); /* Skip optional trainer */
    size_t prg_bytes = prg_banks * 16384u;
    size_t chr_bytes = chr_banks * 8192u;
    if (offset + prg_bytes > size) return false;

    uint8_t *prg = (uint8_t *)malloc(prg_bytes);
    if (!prg) return false;
    memcpy(prg, data + offset, prg_bytes);

    uint8_t *chr = NULL;
    bool has_chr_ram = (chr_bytes == 0);
    if (!has_chr_ram) {
        size_t avail = (offset + prg_bytes < size) ? (size - (offset + prg_bytes)) : 0;
        chr = (uint8_t *)calloc(1, chr_bytes);
        if (!chr) {
            free(prg);
            return false;
        }
        size_t copy_n = avail < chr_bytes ? avail : chr_bytes;
        if (copy_n > 0) memcpy(chr, data + offset + prg_bytes, copy_n);
    }

    free(emu->prg_rom);
    free(emu->chr_rom);
    emu->prg_rom = prg;
    emu->prg_size = prg_bytes;
    emu->chr_rom = chr;
    emu->chr_size = chr_bytes;
    emu->has_chr_ram = has_chr_ram;
    emu->has_battery = (flags6 & 0x02u) != 0;
    emu->sram_dirty = false;

    emu->s.mapper.mapper_id = mapper;
    if (flags6 & 0x08u) {
        emu->s.mapper.mirror_mode = NES_MIRROR_FOUR;
    } else {
        emu->s.mapper.mirror_mode = (flags6 & 0x01u) ? NES_MIRROR_VERTICAL : NES_MIRROR_HORIZONTAL;
    }

    return true;
}

void nes_mapper_reset(px_nes_t *emu) {
    nes_mapper_state_t *m = &emu->s.mapper;
    uint8_t id = m->mapper_id;
    uint8_t mirror = m->mirror_mode;
    memset(m, 0, sizeof(*m));
    m->mapper_id = id;
    m->mirror_mode = mirror;
    m->mmc1_shift = 0x10u;
    m->mmc1_ctrl = 0x0Cu; /* Fix last bank at $C000 */
}

static size_t prg_bank16_count(const px_nes_t *emu) {
    return emu->prg_size >= 16384u ? (emu->prg_size / 16384u) : 1u;
}

static size_t prg_bank8_count(const px_nes_t *emu) {
    return emu->prg_size >= 8192u ? (emu->prg_size / 8192u) : 1u;
}

static uint8_t read_prg_byte(const px_nes_t *emu, size_t offset) {
    if (!emu->prg_rom || emu->prg_size == 0) return 0xFFu;
    return emu->prg_rom[offset % emu->prg_size];
}

uint8_t nes_mapper_cpu_read(px_nes_t *emu, uint16_t addr) {
    nes_mapper_state_t *m = &emu->s.mapper;

    if (addr >= 0x6000u && addr < 0x8000u) {
        return emu->s.sram[addr - 0x6000u];
    }
    if (addr < 0x8000u) return 0x00u;

    size_t n16 = prg_bank16_count(emu);
    size_t n8  = prg_bank8_count(emu);

    switch (m->mapper_id) {
    case 0: /* NROM */
    case 3: /* CNROM */
        return read_prg_byte(emu, (size_t)(addr - 0x8000u));

    case 1: { /* MMC1 */
        uint8_t mode = (m->mmc1_ctrl >> 2) & 0x03u;
        size_t bank = m->mmc1_prg & 0x0Fu;
        if (mode <= 1u) {
            size_t b32 = (bank & ~1u) % n16;
            return read_prg_byte(emu, b32 * 16384u + (size_t)(addr - 0x8000u));
        } else if (mode == 2u) {
            if (addr < 0xC000u) return read_prg_byte(emu, (size_t)(addr - 0x8000u));
            return read_prg_byte(emu, (bank % n16) * 16384u + (size_t)(addr - 0xC000u));
        } else {
            if (addr < 0xC000u) return read_prg_byte(emu, (bank % n16) * 16384u + (size_t)(addr - 0x8000u));
            return read_prg_byte(emu, (n16 - 1u) * 16384u + (size_t)(addr - 0xC000u));
        }
    }

    case 2: { /* UxROM */
        if (addr < 0xC000u) {
            size_t b = (size_t)m->prg_bank % n16;
            return read_prg_byte(emu, b * 16384u + (size_t)(addr - 0x8000u));
        }
        return read_prg_byte(emu, (n16 - 1u) * 16384u + (size_t)(addr - 0xC000u));
    }

    case 4: { /* MMC3 */
        bool prg_mode = (m->mmc3_bank_select & 0x40u) != 0;
        size_t b6 = (size_t)(m->mmc3_regs[6] & 0x3Fu) % n8;
        size_t b7 = (size_t)(m->mmc3_regs[7] & 0x3Fu) % n8;
        size_t second_last = (n8 >= 2u) ? (n8 - 2u) : 0u;
        size_t last = n8 - 1u;
        size_t slot = (size_t)(addr - 0x8000u) >> 13;
        size_t bank = 0;
        if (slot == 0) bank = prg_mode ? second_last : b6;
        else if (slot == 1) bank = b7;
        else if (slot == 2) bank = prg_mode ? b6 : second_last;
        else bank = last;
        return read_prg_byte(emu, bank * 8192u + (size_t)(addr & 0x1FFFu));
    }

    case 7: { /* AxROM */
        size_t n32 = (emu->prg_size >= 32768u) ? (emu->prg_size / 32768u) : 1u;
        size_t b = (size_t)(m->prg_bank & 0x07u) % n32;
        return read_prg_byte(emu, b * 32768u + (size_t)(addr - 0x8000u));
    }

    default:
        return read_prg_byte(emu, (size_t)(addr - 0x8000u));
    }
}

void nes_mapper_cpu_write(px_nes_t *emu, uint16_t addr, uint8_t val) {
    nes_mapper_state_t *m = &emu->s.mapper;

    if (addr >= 0x6000u && addr < 0x8000u) {
        size_t off = addr - 0x6000u;
        if (emu->s.sram[off] != val) {
            emu->s.sram[off] = val;
            emu->sram_dirty = true;
        }
        return;
    }
    if (addr < 0x8000u) return;

    switch (m->mapper_id) {
    case 1: /* MMC1 serial shift register */
        if (val & 0x80u) {
            m->mmc1_shift = 0x10u;
            m->mmc1_ctrl |= 0x0Cu;
        } else {
            bool done = (m->mmc1_shift & 1u) != 0;
            m->mmc1_shift = (uint8_t)((m->mmc1_shift >> 1) | ((val & 1u) << 4));
            if (done) {
                uint8_t reg_val = m->mmc1_shift;
                if (addr < 0xA000u) {
                    m->mmc1_ctrl = reg_val;
                    switch (reg_val & 0x03u) {
                    case 0: m->mirror_mode = NES_MIRROR_SINGLE_0; break;
                    case 1: m->mirror_mode = NES_MIRROR_SINGLE_1; break;
                    case 2: m->mirror_mode = NES_MIRROR_VERTICAL; break;
                    default: m->mirror_mode = NES_MIRROR_HORIZONTAL; break;
                    }
                } else if (addr < 0xC000u) {
                    m->mmc1_chr0 = reg_val;
                } else if (addr < 0xE000u) {
                    m->mmc1_chr1 = reg_val;
                } else {
                    m->mmc1_prg = reg_val;
                }
                m->mmc1_shift = 0x10u;
            }
        }
        break;

    case 2: /* UxROM */
        m->prg_bank = val & 0x0Fu;
        break;

    case 3: /* CNROM */
        m->chr_bank = val & 0x03u;
        break;

    case 4: /* MMC3 */
        if (addr < 0xA000u) {
            if ((addr & 1u) == 0) m->mmc3_bank_select = val;
            else m->mmc3_regs[m->mmc3_bank_select & 7u] = val;
        } else if (addr < 0xC000u) {
            if ((addr & 1u) == 0 && m->mirror_mode != NES_MIRROR_FOUR) {
                m->mirror_mode = (val & 1u) ? NES_MIRROR_HORIZONTAL : NES_MIRROR_VERTICAL;
            }
        } else if (addr < 0xE000u) {
            if ((addr & 1u) == 0) m->mmc3_irq_latch = val;
            else m->mmc3_irq_reload = true;
        } else {
            if ((addr & 1u) == 0) {
                m->mmc3_irq_enable = false;
                m->mmc3_irq_pending = false;
            } else {
                m->mmc3_irq_enable = true;
            }
        }
        break;

    case 7: /* AxROM */
        m->prg_bank = val & 0x07u;
        m->mirror_mode = (val & 0x10u) ? NES_MIRROR_SINGLE_1 : NES_MIRROR_SINGLE_0;
        break;

    default:
        break;
    }
}

static size_t resolve_chr_offset(const px_nes_t *emu, uint16_t addr) {
    const nes_mapper_state_t *m = &emu->s.mapper;
    addr &= 0x1FFFu;
    if (emu->has_chr_ram || emu->chr_size == 0) return addr;

    switch (m->mapper_id) {
    case 1: {
        if (m->mmc1_ctrl & 0x10u) { /* 4KB CHR banks */
            size_t b = (addr < 0x1000u) ? m->mmc1_chr0 : m->mmc1_chr1;
            return (b * 4096u + (size_t)(addr & 0x0FFFu)) % emu->chr_size;
        } else { /* 8KB CHR bank */
            size_t b = (size_t)(m->mmc1_chr0 & ~1u);
            return (b * 4096u + addr) % emu->chr_size;
        }
    }
    case 3:
        return ((size_t)m->chr_bank * 8192u + addr) % emu->chr_size;

    case 4: {
        uint16_t a = (m->mmc3_bank_select & 0x80u) ? (uint16_t)(addr ^ 0x1000u) : addr;
        size_t bank1k = 0;
        if (a < 0x0800u)      bank1k = (size_t)(m->mmc3_regs[0] & 0xFEu) + (size_t)(a >> 10);
        else if (a < 0x1000u) bank1k = (size_t)(m->mmc3_regs[1] & 0xFEu) + (size_t)((a - 0x0800u) >> 10);
        else if (a < 0x1400u) bank1k = m->mmc3_regs[2];
        else if (a < 0x1800u) bank1k = m->mmc3_regs[3];
        else if (a < 0x1C00u) bank1k = m->mmc3_regs[4];
        else                  bank1k = m->mmc3_regs[5];
        return (bank1k * 1024u + (size_t)(a & 0x03FFu)) % emu->chr_size;
    }

    default:
        return addr % emu->chr_size;
    }
}

uint8_t nes_mapper_chr_read(px_nes_t *emu, uint16_t addr) {
    if (emu->has_chr_ram || !emu->chr_rom) {
        return emu->s.chr_ram[addr & 0x1FFFu];
    }
    return emu->chr_rom[resolve_chr_offset(emu, addr)];
}

void nes_mapper_chr_write(px_nes_t *emu, uint16_t addr, uint8_t val) {
    if (emu->has_chr_ram || !emu->chr_rom) {
        emu->s.chr_ram[addr & 0x1FFFu] = val;
    }
}

void nes_mapper_scanline_tick(px_nes_t *emu) {
    nes_mapper_state_t *m = &emu->s.mapper;
    if (m->mapper_id != 4u) return;

    if (m->mmc3_irq_counter == 0 || m->mmc3_irq_reload) {
        m->mmc3_irq_counter = m->mmc3_irq_latch;
        m->mmc3_irq_reload = false;
    } else {
        m->mmc3_irq_counter--;
    }

    if (m->mmc3_irq_counter == 0 && m->mmc3_irq_enable) {
        m->mmc3_irq_pending = true;
        emu->s.irq_pending = true;
    }
}
