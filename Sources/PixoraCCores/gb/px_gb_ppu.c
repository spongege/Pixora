#include "gb_internal.h"
#include <string.h>

/* Classic warm DMG 4-shade palette in BGRA8888 (0xAARRGGBB little-endian) */
static const uint32_t k_dmg_palette[4] = {
    0xFFE0F0D0u, /* Shade 0: Lightest */
    0xFF88C070u, /* Shade 1: Light */
    0xFF346856u, /* Shade 2: Dark */
    0xFF081820u  /* Shade 3: Darkest */
};

static inline uint32_t rgb555_to_bgra(uint16_t raw) {
    uint32_t r5 = raw & 0x1Fu;
    uint32_t g5 = (raw >> 5) & 0x1Fu;
    uint32_t b5 = (raw >> 10) & 0x1Fu;
    uint32_t r = (r5 << 3) | (r5 >> 2);
    uint32_t g = (g5 << 3) | (g5 >> 2);
    uint32_t b = (b5 << 3) | (b5 >> 2);
    return 0xFF000000u | (r << 16) | (g << 8) | b;
}

static inline uint32_t cgb_palette_color(const uint8_t *raw_pal, uint8_t pal_idx, uint8_t color_idx) {
    size_t off = ((size_t)(pal_idx & 7u) * 4u + (size_t)(color_idx & 3u)) * 2u;
    uint16_t c = (uint16_t)raw_pal[off] | ((uint16_t)raw_pal[off + 1u] << 8);
    return rgb555_to_bgra(c);
}

static inline uint32_t dmg_palette_color(uint8_t pal_reg, uint8_t color_idx) {
    uint8_t shade = (uint8_t)((pal_reg >> ((color_idx & 3u) * 2u)) & 3u);
    return k_dmg_palette[shade];
}

static uint16_t tile_data_addr(uint8_t lcdc, uint8_t tile_id, uint8_t tile_y) {
    if (lcdc & 0x10u) {
        return (uint16_t)((uint16_t)tile_id * 16u + (uint16_t)tile_y * 2u);
    } else {
        int8_t signed_id = (int8_t)tile_id;
        return (uint16_t)(0x1000 + (int)signed_id * 16 + (int)tile_y * 2);
    }
}

static void gb_render_scanline(px_gb_t *emu) {
    gb_state_t *s = &emu->s;
    uint8_t ly = s->io[0x44];
    if (ly >= PX_GB_HEIGHT) return;

    uint8_t lcdc = s->io[0x40];
    uint32_t *line = &emu->framebuffer[(size_t)ly * PX_GB_WIDTH];

    if ((lcdc & 0x80u) == 0) {
        uint32_t blank = s->is_cgb ? 0xFFFFFFFFu : k_dmg_palette[0];
        for (int x = 0; x < PX_GB_WIDTH; ++x) line[x] = blank;
        return;
    }

    uint8_t bg_color_idx[PX_GB_WIDTH];
    uint8_t bg_priority[PX_GB_WIDTH];
    memset(bg_color_idx, 0, sizeof(bg_color_idx));
    memset(bg_priority, 0, sizeof(bg_priority));

    uint8_t scy = s->io[0x42];
    uint8_t scx = s->io[0x43];
    uint8_t wy  = s->io[0x4A];
    uint8_t wx  = s->io[0x4B];
    uint8_t bgp = s->io[0x47];

    bool bg_enable = s->is_cgb || ((lcdc & 0x01u) != 0);
    bool win_enable = ((lcdc & 0x20u) != 0) && (ly >= wy) && (wx <= 166u) && bg_enable;
    bool drew_window = false;

    /* Background & Window */
    for (int x = 0; x < PX_GB_WIDTH; ++x) {
        if (!bg_enable) {
            line[x] = k_dmg_palette[0];
            continue;
        }

        bool use_win = win_enable && ((x + 7) >= (int)wx);
        uint16_t map_base;
        uint8_t px, py;

        if (use_win) {
            drew_window = true;
            map_base = (lcdc & 0x40u) ? 0x1C00u : 0x1800u;
            px = (uint8_t)(x + 7 - (int)wx);
            py = s->window_line;
        } else {
            map_base = (lcdc & 0x08u) ? 0x1C00u : 0x1800u;
            px = (uint8_t)(x + scx);
            py = (uint8_t)(ly + scy);
        }

        uint16_t map_off = (uint16_t)(map_base + ((uint16_t)(py >> 3) * 32u) + (uint16_t)(px >> 3));
        uint8_t tile_id = s->vram[0][map_off];
        uint8_t attr = s->is_cgb ? s->vram[1][map_off] : 0u;

        uint8_t vbank = (attr >> 3) & 1u;
        uint8_t ty = py & 7u;
        uint8_t tx = px & 7u;
        if (attr & 0x40u) ty = (uint8_t)(7u - ty);
        if (attr & 0x20u) tx = (uint8_t)(7u - tx);

        uint16_t addr = tile_data_addr(lcdc, tile_id, ty);
        uint8_t lo = s->vram[vbank][addr & 0x1FFFu];
        uint8_t hi = s->vram[vbank][(addr + 1u) & 0x1FFFu];
        uint8_t bit = (uint8_t)(7u - tx);
        uint8_t cidx = (uint8_t)(((lo >> bit) & 1u) | (((hi >> bit) & 1u) << 1));

        bg_color_idx[x] = cidx;
        bg_priority[x] = (attr & 0x80u) ? 1u : 0u;

        if (s->is_cgb) {
            line[x] = cgb_palette_color(s->bg_pal_raw, attr & 7u, cidx);
        } else {
            line[x] = dmg_palette_color(bgp, cidx);
        }
    }

    if (drew_window) {
        s->window_line++;
    }

    /* Sprites (OBJ) */
    if (lcdc & 0x02u) {
        int sprite_h = (lcdc & 0x04u) ? 16 : 8;
        int visible[10];
        int count = 0;

        for (int i = 0; i < 40 && count < 10; ++i) {
            int sy = (int)s->oam[i * 4] - 16;
            if ((int)ly >= sy && (int)ly < sy + sprite_h) {
                visible[count++] = i;
            }
        }

        /* Draw back-to-front so higher priority sprite overwrites lower */
        for (int n = count - 1; n >= 0; --n) {
            int idx = visible[n];
            /* DMG tie-break: smaller X wins; simple reverse pass checks later */
            int sy = (int)s->oam[idx * 4] - 16;
            int sx = (int)s->oam[idx * 4 + 1] - 8;
            uint8_t tile = s->oam[idx * 4 + 2];
            uint8_t attr = s->oam[idx * 4 + 3];

            if (sprite_h == 16) tile &= 0xFEu;

            int row = (int)ly - sy;
            if (attr & 0x40u) row = sprite_h - 1 - row;

            uint8_t vbank = s->is_cgb ? ((attr >> 3) & 1u) : 0u;
            uint16_t addr = (uint16_t)((uint16_t)tile * 16u + (uint16_t)row * 2u);
            uint8_t lo = s->vram[vbank][addr & 0x1FFFu];
            uint8_t hi = s->vram[vbank][(addr + 1u) & 0x1FFFu];

            for (int col = 0; col < 8; ++col) {
                int px = sx + col;
                if (px < 0 || px >= PX_GB_WIDTH) continue;

                int bit = (attr & 0x20u) ? col : (7 - col);
                uint8_t cidx = (uint8_t)(((lo >> bit) & 1u) | (((hi >> bit) & 1u) << 1));
                if (cidx == 0) continue; /* Transparent */

                bool behind_bg = false;
                if (s->is_cgb) {
                    if ((lcdc & 0x01u) && bg_color_idx[px] != 0) {
                        behind_bg = (bg_priority[px] != 0) || ((attr & 0x80u) != 0);
                    }
                } else {
                    if ((attr & 0x80u) && bg_color_idx[px] != 0) {
                        behind_bg = true;
                    }
                }
                if (behind_bg) continue;

                if (s->is_cgb) {
                    line[px] = cgb_palette_color(s->obj_pal_raw, attr & 7u, cidx);
                } else {
                    uint8_t obp = (attr & 0x10u) ? s->io[0x49] : s->io[0x48];
                    line[px] = dmg_palette_color(obp, cidx);
                }
            }
        }
    }
}

static void gb_update_stat_irq(px_gb_t *emu) {
    gb_state_t *s = &emu->s;
    uint8_t stat = s->io[0x41];
    bool lyc_match = (s->io[0x44] == s->io[0x45]);
    if (lyc_match) stat |= 0x04u;
    else stat &= ~0x04u;
    stat = (uint8_t)((stat & ~0x03u) | (s->ppu_mode & 0x03u));
    s->io[0x41] = stat;

    bool line =
        (lyc_match && (stat & 0x40u)) ||
        (s->ppu_mode == 2 && (stat & 0x20u)) ||
        (s->ppu_mode == 1 && (stat & 0x10u)) ||
        (s->ppu_mode == 0 && (stat & 0x08u));

    if (line && !s->stat_irq_line) {
        gb_request_irq(emu, GB_IRQ_STAT);
    }
    s->stat_irq_line = line;
}

void gb_ppu_step(px_gb_t *emu, uint32_t cycles) {
    gb_state_t *s = &emu->s;
    if ((s->io[0x40] & 0x80u) == 0) return;

    s->ppu_cycles = (uint16_t)(s->ppu_cycles + cycles);
    uint8_t ly = s->io[0x44];
    uint8_t prev_mode = s->ppu_mode;

    if (ly < 144u) {
        if (s->ppu_cycles < 80u) {
            s->ppu_mode = 2u; /* OAM scan */
        } else if (s->ppu_cycles < 252u) {
            s->ppu_mode = 3u; /* Drawing */
        } else {
            if (prev_mode != 0u) {
                gb_render_scanline(emu);
                gb_hdma_hblank_step(emu);
            }
            s->ppu_mode = 0u; /* HBlank */
        }
    } else {
        s->ppu_mode = 1u; /* VBlank */
    }

    if (s->ppu_cycles >= GB_CYCLES_PER_LINE) {
        s->ppu_cycles = (uint16_t)(s->ppu_cycles - GB_CYCLES_PER_LINE);
        ly++;
        if (ly == 144u) {
            s->ppu_mode = 1u;
            gb_request_irq(emu, GB_IRQ_VBLANK);
        } else if (ly >= GB_LINES_PER_FRAME) {
            ly = 0u;
            s->window_line = 0u;
            s->ppu_mode = 2u;
        }
        s->io[0x44] = ly;
    }

    gb_update_stat_irq(emu);
}
