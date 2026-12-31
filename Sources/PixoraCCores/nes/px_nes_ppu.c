#include "nes_internal.h"
#include <string.h>

/* Standard 2C02 NTSC 64-color palette in BGRA8888 (0xAARRGGBB little-endian) */
static const uint32_t k_nes_palette[64] = {
    0xFF666666u, 0xFF002A88u, 0xFF1412A7u, 0xFF3B00A4u, 0xFF5C007Eu, 0xFF6E0040u, 0xFF6C0600u, 0xFF561D00u,
    0xFF333500u, 0xFF0B4800u, 0xFF005200u, 0xFF004F08u, 0xFF00404Du, 0xFF000000u, 0xFF000000u, 0xFF000000u,
    0xFFADADADu, 0xFF155FD9u, 0xFF4240FFu, 0xFF7527FEu, 0xFFA01ACCu, 0xFFB71E7Bu, 0xFFB53120u, 0xFF994E00u,
    0xFF6B6D00u, 0xFF388700u, 0xFF0C9300u, 0xFF008F32u, 0xFF007C8Du, 0xFF000000u, 0xFF000000u, 0xFF000000u,
    0xFFFFFEFFu, 0xFF64B0FFu, 0xFF9290FFu, 0xFFC676FFu, 0xFFF36AFFu, 0xFFFE6ECCu, 0xFFFE8170u, 0xFFEA9E22u,
    0xFFBCBE00u, 0xFF88D800u, 0xFF5CE430u, 0xFF45E082u, 0xFF48CDDEu, 0xFF4F4F4Fu, 0xFF000000u, 0xFF000000u,
    0xFFFFFEFFu, 0xFFC0DFFFu, 0xFFD3D2FFu, 0xFFE8C8FFu, 0xFFFBC2FFu, 0xFFFEC4EAu, 0xFFFECCC5u, 0xFFF7D8A5u,
    0xFFE4E594u, 0xFFCFEF96u, 0xFFBDF4ABu, 0xFFB3F3CCu, 0xFFB5EBF2u, 0xFFB8B8B8u, 0xFF000000u, 0xFF000000u
};

static uint16_t mirror_nametable_addr(const px_nes_t *emu, uint16_t addr) {
    uint16_t v = (uint16_t)((addr - 0x2000u) & 0x0FFFu);
    uint16_t table = v >> 10;
    uint16_t off = v & 0x03FFu;
    switch (emu->s.mapper.mirror_mode) {
    case NES_MIRROR_HORIZONTAL:
        return (uint16_t)(((table >> 1) << 10) | off);
    case NES_MIRROR_VERTICAL:
        return (uint16_t)(((table & 1u) << 10) | off);
    case NES_MIRROR_SINGLE_0:
        return off;
    case NES_MIRROR_SINGLE_1:
        return (uint16_t)(0x0400u | off);
    default: /* FOUR */
        return v;
    }
}

static uint8_t mirror_palette_idx(uint16_t addr) {
    uint8_t idx = (uint8_t)(addr & 0x1Fu);
    if ((idx & 0x13u) == 0x10u) idx &= ~0x10u; /* $3F10/$14/$18/$1C mirror $3F00/$04/$08/$0C */
    return idx;
}

static uint8_t ppu_vram_read(px_nes_t *emu, uint16_t addr) {
    addr &= 0x3FFFu;
    if (addr < 0x2000u) {
        return nes_mapper_chr_read(emu, addr);
    }
    if (addr < 0x3F00u) {
        return emu->s.ppu.nametables[mirror_nametable_addr(emu, addr)];
    }
    return emu->s.ppu.palette_ram[mirror_palette_idx(addr)];
}

static void ppu_vram_write(px_nes_t *emu, uint16_t addr, uint8_t val) {
    addr &= 0x3FFFu;
    if (addr < 0x2000u) {
        nes_mapper_chr_write(emu, addr, val);
        return;
    }
    if (addr < 0x3F00u) {
        emu->s.ppu.nametables[mirror_nametable_addr(emu, addr)] = val;
        return;
    }
    emu->s.ppu.palette_ram[mirror_palette_idx(addr)] = (uint8_t)(val & 0x3Fu);
}

void nes_ppu_reset(px_nes_t *emu) {
    memset(&emu->s.ppu, 0, sizeof(emu->s.ppu));
    emu->s.ppu.scanline = 0;
    emu->s.ppu.cycle = 0;
}

uint8_t nes_ppu_reg_read(px_nes_t *emu, uint16_t reg) {
    nes_ppu_state_t *p = &emu->s.ppu;
    switch (reg & 7u) {
    case 2: { /* PPUSTATUS */
        uint8_t st = p->status;
        p->status &= ~0x80u;
        p->w = false;
        return st;
    }
    case 4: /* OAMDATA */
        return p->oam[p->oam_addr];
    case 7: { /* PPUDATA */
        uint16_t addr = p->v & 0x3FFFu;
        uint8_t val = ppu_vram_read(emu, addr);
        uint8_t ret;
        if (addr < 0x3F00u) {
            ret = p->data_buf;
            p->data_buf = val;
        } else {
            ret = val;
            p->data_buf = emu->s.ppu.nametables[mirror_nametable_addr(emu, (uint16_t)(addr - 0x1000u))];
        }
        p->v = (uint16_t)((p->v + ((p->ctrl & 0x04u) ? 32u : 1u)) & 0x7FFFu);
        return ret;
    }
    default:
        return 0;
    }
}

void nes_ppu_reg_write(px_nes_t *emu, uint16_t reg, uint8_t val) {
    nes_ppu_state_t *p = &emu->s.ppu;
    switch (reg & 7u) {
    case 0: { /* PPUCTRL */
        bool prev_nmi = (p->ctrl & 0x80u) != 0;
        p->ctrl = val;
        p->t = (uint16_t)((p->t & ~0x0C00u) | ((uint16_t)(val & 0x03u) << 10));
        if (!prev_nmi && (val & 0x80u) && (p->status & 0x80u)) {
            emu->s.nmi_pending = true;
        }
        break;
    }
    case 1: /* PPUMASK */
        p->mask = val;
        break;
    case 3: /* OAMADDR */
        p->oam_addr = val;
        break;
    case 4: /* OAMDATA */
        p->oam[p->oam_addr++] = val;
        break;
    case 5: /* PPUSCROLL */
        if (!p->w) {
            p->fine_x = val & 0x07u;
            p->t = (uint16_t)((p->t & ~0x001Fu) | (val >> 3));
            p->w = true;
        } else {
            p->t = (uint16_t)((p->t & ~0x73E0u) |
                              ((uint16_t)(val & 0x07u) << 12) |
                              ((uint16_t)(val & 0xF8u) << 2));
            p->w = false;
        }
        break;
    case 6: /* PPUADDR */
        if (!p->w) {
            p->t = (uint16_t)((p->t & 0x00FFu) | ((uint16_t)(val & 0x3Fu) << 8));
            p->w = true;
        } else {
            p->t = (uint16_t)((p->t & 0xFF00u) | val);
            p->v = p->t;
            p->w = false;
        }
        break;
    case 7: /* PPUDATA */
        ppu_vram_write(emu, p->v, val);
        p->v = (uint16_t)((p->v + ((p->ctrl & 0x04u) ? 32u : 1u)) & 0x7FFFu);
        break;
    default:
        break;
    }
}

static inline void ppu_inc_y(nes_ppu_state_t *p) {
    if ((p->v & 0x7000u) != 0x7000u) {
        p->v = (uint16_t)(p->v + 0x1000u);
    } else {
        p->v &= ~0x7000u;
        uint16_t y = (uint16_t)((p->v & 0x03E0u) >> 5);
        if (y == 29u) {
            y = 0u;
            p->v ^= 0x0800u;
        } else if (y == 31u) {
            y = 0u;
        } else {
            y++;
        }
        p->v = (uint16_t)((p->v & ~0x03E0u) | (y << 5));
    }
}

static void nes_render_scanline(px_nes_t *emu, int y) {
    nes_ppu_state_t *p = &emu->s.ppu;
    uint32_t *line = &emu->framebuffer[(size_t)y * PX_NES_WIDTH];
    uint8_t bg_opaque[PX_NES_WIDTH];
    memset(bg_opaque, 0, sizeof(bg_opaque));

    uint32_t backdrop = k_nes_palette[p->palette_ram[0] & 0x3Fu];
    for (int x = 0; x < PX_NES_WIDTH; ++x) line[x] = backdrop;

    bool show_bg = (p->mask & 0x08u) != 0;
    bool show_sp = (p->mask & 0x10u) != 0;
    if (!show_bg && !show_sp) return;

    /* Copy horizontal bits from t -> v at start of visible line */
    p->v = (uint16_t)((p->v & ~0x041Fu) | (p->t & 0x041Fu));

    /* Background */
    if (show_bg) {
        uint16_t v = p->v;
        uint16_t bg_pat = (p->ctrl & 0x10u) ? 0x1000u : 0x0000u;
        int fine_y = (v >> 12) & 7;
        int tile_x = 0;

        while (tile_x < 33) {
            uint16_t nt_addr = (uint16_t)(0x2000u | (v & 0x0FFFu));
            uint16_t attr_addr = (uint16_t)(0x23C0u | (v & 0x0C00u) | ((v >> 4) & 0x38u) | ((v >> 2) & 0x07u));
            uint8_t tile_id = ppu_vram_read(emu, nt_addr);
            uint8_t attr = ppu_vram_read(emu, attr_addr);
            uint8_t shift = (uint8_t)(((v & 0x40u) ? 4u : 0u) | ((v & 0x02u) ? 2u : 0u));
            uint8_t pal_hi = (uint8_t)(((attr >> shift) & 0x03u) << 2);

            uint16_t p_addr = (uint16_t)(bg_pat + (uint16_t)tile_id * 16u + (uint16_t)fine_y);
            uint8_t lo = nes_mapper_chr_read(emu, p_addr);
            uint8_t hi = nes_mapper_chr_read(emu, (uint16_t)(p_addr + 8u));

            for (int col = 0; col < 8; ++col) {
                int sx = tile_x * 8 + col - (int)p->fine_x;
                if (sx < 0 || sx >= PX_NES_WIDTH) continue;
                if (sx < 8 && (p->mask & 0x02u) == 0) continue;

                int bit = 7 - col;
                uint8_t px = (uint8_t)(((lo >> bit) & 1u) | (((hi >> bit) & 1u) << 1));
                if (px != 0) {
                    bg_opaque[sx] = 1u;
                    line[sx] = k_nes_palette[p->palette_ram[pal_hi | px] & 0x3Fu];
                }
            }

            /* Advance coarse X */
            if ((v & 0x001Fu) == 31u) {
                v &= ~0x001Fu;
                v ^= 0x0400u;
            } else {
                v++;
            }
            tile_x++;
        }
    }

    /* Sprites */
    if (show_sp) {
        int sprite_h = (p->ctrl & 0x20u) ? 16 : 8;
        uint16_t sp_pat = (p->ctrl & 0x08u) ? 0x1000u : 0x0000u;
        int found[8];
        int count = 0;

        for (int i = 0; i < 64; ++i) {
            int sy = (int)p->oam[i * 4] + 1;
            if (y >= sy && y < sy + sprite_h) {
                if (count < 8) found[count++] = i;
                else { p->status |= 0x20u; break; } /* Sprite overflow */
            }
        }

        /* Draw back-to-front so lower OAM index wins */
        for (int n = count - 1; n >= 0; --n) {
            int i = found[n];
            int sy = (int)p->oam[i * 4] + 1;
            uint8_t tile = p->oam[i * 4 + 1];
            uint8_t attr = p->oam[i * 4 + 2];
            int sx = (int)p->oam[i * 4 + 3];

            int row = y - sy;
            if (attr & 0x80u) row = sprite_h - 1 - row;

            uint16_t p_addr;
            if (sprite_h == 16) {
                uint16_t bank = (tile & 1u) ? 0x1000u : 0x0000u;
                uint8_t t = (uint8_t)((tile & 0xFEu) + ((row >= 8) ? 1u : 0u));
                p_addr = (uint16_t)(bank + (uint16_t)t * 16u + (uint16_t)(row & 7));
            } else {
                p_addr = (uint16_t)(sp_pat + (uint16_t)tile * 16u + (uint16_t)row);
            }

            uint8_t lo = nes_mapper_chr_read(emu, p_addr);
            uint8_t hi = nes_mapper_chr_read(emu, (uint16_t)(p_addr + 8u));
            uint8_t pal_base = (uint8_t)(0x10u | ((attr & 0x03u) << 2));
            bool behind = (attr & 0x20u) != 0;

            for (int col = 0; col < 8; ++col) {
                int px_x = sx + col;
                if (px_x < 0 || px_x >= PX_NES_WIDTH) continue;
                if (px_x < 8 && (p->mask & 0x04u) == 0) continue;

                int bit = (attr & 0x40u) ? col : (7 - col);
                uint8_t cidx = (uint8_t)(((lo >> bit) & 1u) | (((hi >> bit) & 1u) << 1));
                if (cidx == 0) continue;

                if (i == 0 && show_bg && bg_opaque[px_x] && px_x < 255) {
                    p->status |= 0x40u; /* Sprite 0 hit */
                }
                if (!behind || !bg_opaque[px_x]) {
                    line[px_x] = k_nes_palette[p->palette_ram[pal_base | cidx] & 0x3Fu];
                }
            }
        }
    }

    ppu_inc_y(p);
}

void nes_ppu_step_cycles(px_nes_t *emu, uint32_t ppu_cycles) {
    nes_ppu_state_t *p = &emu->s.ppu;
    bool rendering = (p->mask & 0x18u) != 0;

    p->cycle = (int16_t)(p->cycle + (int16_t)ppu_cycles);
    while (p->cycle >= 341) {
        p->cycle = (int16_t)(p->cycle - 341);

        if (p->scanline >= 0 && p->scanline < 240) {
            nes_render_scanline(emu, p->scanline);
            if (rendering) {
                nes_mapper_scanline_tick(emu);
            }
        } else if (p->scanline == 241) {
            p->status |= 0x80u; /* VBlank started */
            if (p->ctrl & 0x80u) {
                emu->s.nmi_pending = true;
            }
        } else if (p->scanline == 261) {
            /* Pre-render scanline */
            p->status &= (uint8_t)~(0x80u | 0x40u | 0x20u);
            if (rendering) {
                p->v = p->t;
            }
            p->frame_done = true;
        }

        p->scanline++;
        if (p->scanline > 261) {
            p->scanline = 0;
        }
    }
}
