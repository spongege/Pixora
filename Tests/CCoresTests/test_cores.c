#include "PixoraCCores.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_tests_passed = 0;

#define RUN_TEST(fn) do { \
    printf("  [RUN ] %s\n", #fn); \
    fn(); \
    g_tests_passed++; \
    printf("  [PASS] %s\n", #fn); \
} while (0)

/* 1. Lock-free audio ring buffer tests */
static void test_ring_buffer(void) {
    px_ring_buffer_t *rb = px_ring_create(200); /* rounded up to 256 */
    assert(rb != NULL);
    assert(px_ring_available_read(rb) == 0);
    assert(px_ring_available_write(rb) == 256);

    int16_t in[200 * 2];
    for (int i = 0; i < 200; ++i) {
        in[i * 2] = (int16_t)(i * 10);
        in[i * 2 + 1] = (int16_t)(-i * 10);
    }
    assert(px_ring_write(rb, in, 200) == 200);
    assert(px_ring_available_read(rb) == 200);

    int16_t out[150 * 2];
    assert(px_ring_read_int16(rb, out, 150) == 150);
    assert(out[0] == 0 && out[1] == 0);
    assert(out[149 * 2] == 1490 && out[149 * 2 + 1] == -1490);
    assert(px_ring_available_read(rb) == 50);

    /* Wrap-around write */
    assert(px_ring_write(rb, in, 180) == 180);
    assert(px_ring_available_read(rb) == 230);

    /* Planar float read with gain */
    float fl[64], fr[64];
    assert(px_ring_read_float_planar(rb, fl, fr, 64, 0.5f) == 64);
    float expected = (1500.0f / 32768.0f) * 0.5f;
    assert(fabsf(fl[0] - expected) < 1e-4f);
    assert(fabsf(fr[0] + expected) < 1e-4f);

    /* The remaining 166 frames cross the physical boundary at 256. */
    float left[180], right[180];
    assert(px_ring_read_float_planar(rb, left, right, 180, 0.75f) == 166);
    for (size_t i = 0; i < 180; ++i) {
        float value = i < 166 ? (float)((14 + i) * 10) * (0.75f / 32768) : 0;
        assert(left[i] == value && right[i] == -value);
    }
    px_ring_clear(rb);
    assert(px_ring_available_read(rb) == 0);
    px_ring_destroy(rb);
}

/* 2. CHIP-8 core tests: sprite rendering, buzzer audio, save/load state */
static void test_chip8_core(void) {
    /* Synthetic CHIP-8 program:
     * 0x200: 60 04  LD V0, 4
     * 0x202: 61 04  LD V1, 4
     * 0x204: 62 05  LD V2, 5  (font '5')
     * 0x206: F2 29  LD I, FONT(V2)
     * 0x208: D0 15  DRW V0, V1, 5
     * 0x20A: 63 04  LD V3, 4
     * 0x20C: F3 18  LD ST, V3 (sound timer = 4)
     * 0x20E: 12 0E  JP 0x20E
     */
    const uint8_t rom[] = {
        0x60, 0x04, 0x61, 0x04, 0x62, 0x05, 0xF2, 0x29,
        0xD0, 0x15, 0x63, 0x04, 0xF3, 0x18, 0x12, 0x0E
    };

    px_chip8_t *emu = px_chip8_create();
    px_ring_buffer_t *ring = px_ring_create(4096);
    assert(emu && ring);
    assert(px_chip8_load_rom(emu, rom, sizeof(rom)));

    px_chip8_step_frame(emu, ring);
    const uint32_t *fb = px_chip8_framebuffer(emu);
    assert(fb != NULL);

    int lit_pixels = 0;
    for (int i = 0; i < PX_CHIP8_WIDTH * PX_CHIP8_HEIGHT; ++i) {
        if (fb[i] == 0xFFF5C542u) lit_pixels++;
    }
    assert(lit_pixels > 0);
    assert(px_ring_available_read(ring) > 0);

    /* Save state -> reset -> load state -> compare framebuffer */
    size_t sz = px_chip8_state_size(emu);
    uint8_t *state = (uint8_t *)malloc(sz);
    assert(state != NULL);
    assert(px_chip8_save_state(emu, state, sz));

    uint32_t snapshot[PX_CHIP8_WIDTH * PX_CHIP8_HEIGHT];
    memcpy(snapshot, fb, sizeof(snapshot));

    px_chip8_reset(emu);
    assert(memcmp(snapshot, px_chip8_framebuffer(emu), sizeof(snapshot)) != 0);

    assert(px_chip8_load_state(emu, state, sz));
    assert(memcmp(snapshot, px_chip8_framebuffer(emu), sizeof(snapshot)) == 0);

    free(state);
    px_ring_destroy(ring);
    px_chip8_destroy(emu);
}

/* 3. Game Boy / GBC core tests: CPU, MBC1 banking, SRAM dirty, PPU render, APU, Save State */
static void test_gb_core(void) {
    /* Build a synthetic 64KB MBC1+RAM+Battery CGB-capable ROM (4 banks of 16KB) */
    uint8_t *rom = (uint8_t *)calloc(1, 65536);
    assert(rom != NULL);

    rom[0x143] = 0x80; /* CGB compatible */
    rom[0x147] = 0x03; /* MBC1 + RAM + Battery */
    rom[0x148] = 0x01; /* 64KB (4 banks) */
    rom[0x149] = 0x02; /* 8KB SRAM */

    /* Put a signature byte in ROM bank 2 at 0x4000 (file offset 0x8000) */
    rom[0x8000] = 0x5Au;

    /* Program at 0x0100:
     * Enable SRAM (write 0x0A to 0x0000), switch ROM bank 2 (write 0x02 to 0x2000),
     * read 0x4000 -> A, store A into SRAM 0xA000, write tile pattern to VRAM 0x8010,
     * put tile 1 at BG map 0x9800, trigger APU Ch1 tone, then loop forever.
     */
    size_t p = 0x0100;
    rom[p++] = 0x3E; rom[p++] = 0x0A; /* LD A, 0x0A */
    rom[p++] = 0xEA; rom[p++] = 0x00; rom[p++] = 0x00; /* LD (0x0000), A (RAM enable) */
    rom[p++] = 0x3E; rom[p++] = 0x02; /* LD A, 0x02 */
    rom[p++] = 0xEA; rom[p++] = 0x00; rom[p++] = 0x20; /* LD (0x2000), A (ROM bank 2) */
    rom[p++] = 0xFA; rom[p++] = 0x00; rom[p++] = 0x40; /* LD A, (0x4000) -> 0x5A */
    rom[p++] = 0xEA; rom[p++] = 0x00; rom[p++] = 0xA0; /* LD (0xA000), A -> SRAM[0]=0x5A */

    /* Write CGB BG palette 0 color 3 = red (0x001F) */
    rom[p++] = 0x3E; rom[p++] = 0x86; /* LD A, 0x86 (auto-inc, index 6 = color 3 lo) */
    rom[p++] = 0xE0; rom[p++] = 0x68; /* LDH (BCPS), A */
    rom[p++] = 0x3E; rom[p++] = 0x1F;
    rom[p++] = 0xE0; rom[p++] = 0x69; /* LDH (BCPD), A */
    rom[p++] = 0x3E; rom[p++] = 0x00;
    rom[p++] = 0xE0; rom[p++] = 0x69; /* LDH (BCPD), A */

    /* Write solid color-3 row into tile 1 (VRAM 0x8010..0x801F) */
    rom[p++] = 0x21; rom[p++] = 0x10; rom[p++] = 0x80; /* LD HL, 0x8010 */
    rom[p++] = 0x3E; rom[p++] = 0xFF;                  /* LD A, 0xFF */
    rom[p++] = 0x06; rom[p++] = 0x10;                  /* LD B, 16 */
    /* loop: */
    rom[p++] = 0x22;                                   /* LD (HL+), A */
    rom[p++] = 0x05;                                   /* DEC B */
    rom[p++] = 0x20; rom[p++] = 0xFC;                  /* JR NZ, -4 */

    /* Set BG map tile (0,0) = 1 */
    rom[p++] = 0x3E; rom[p++] = 0x01;
    rom[p++] = 0xEA; rom[p++] = 0x00; rom[p++] = 0x98; /* LD (0x9800), A */

    /* Trigger APU Channel 1 tone */
    rom[p++] = 0x3E; rom[p++] = 0x80; rom[p++] = 0xE0; rom[p++] = 0x11; /* NR11 */
    rom[p++] = 0x3E; rom[p++] = 0xF0; rom[p++] = 0xE0; rom[p++] = 0x12; /* NR12 */
    rom[p++] = 0x3E; rom[p++] = 0x00; rom[p++] = 0xE0; rom[p++] = 0x13; /* NR13 */
    rom[p++] = 0x3E; rom[p++] = 0x86; rom[p++] = 0xE0; rom[p++] = 0x14; /* NR14 trigger */

    /* Infinite loop */
    rom[p++] = 0x18; rom[p++] = 0xFE; /* JR -2 */

    px_gb_t *emu = px_gb_create();
    px_ring_buffer_t *ring = px_ring_create(8192);
    assert(emu && ring);
    assert(px_gb_load_rom(emu, rom, 65536));
    assert(px_gb_is_cgb(emu) == true);
    assert(px_gb_sram_size(emu) == 8192);

    px_gb_step_frame(emu, ring);
    px_gb_step_frame(emu, ring);

    /* Verify MBC1 bank switch + SRAM write + dirty flag */
    assert(px_gb_sram_dirty(emu) == true);
    assert(px_gb_sram_data(emu)[0] == 0x5Au);

    /* Verify CGB PPU rendered red at pixel (0,0) */
    const uint32_t *fb = px_gb_framebuffer(emu);
    assert(fb[0] == 0xFFFF0000u);

    /* Verify APU produced stereo PCM samples */
    size_t audio_avail = px_ring_available_read(ring);
    assert(audio_avail > 1000);
    int16_t pcm[256 * 2];
    px_ring_read_int16(ring, pcm, 256);
    bool nonzero_audio = false;
    for (int i = 0; i < 256 * 2; ++i) {
        if (pcm[i] != 0) { nonzero_audio = true; break; }
    }
    assert(nonzero_audio);

    /* Save state round-trip */
    size_t st_sz = px_gb_state_size(emu);
    uint8_t *st_buf = (uint8_t *)malloc(st_sz);
    assert(st_buf != NULL);
    assert(px_gb_save_state(emu, st_buf, st_sz));

    /* Mutate SRAM and reset */
    uint8_t zeros[16] = {0};
    px_gb_load_sram(emu, zeros, sizeof(zeros));
    assert(px_gb_sram_data(emu)[0] == 0x00u);
    px_gb_reset(emu);

    /* Restore state -> SRAM[0] and framebuffer restored */
    assert(px_gb_load_state(emu, st_buf, st_sz));
    assert(px_gb_sram_data(emu)[0] == 0x5Au);

    free(st_buf);
    free(rom);
    px_ring_destroy(ring);
    px_gb_destroy(emu);
}

/* 4. NES core tests: iNES Mapper 0, 6502 CPU, PPU render, Controller $4016, PRG-RAM, APU, Save State */
static void test_nes_core(void) {
    /* Synthetic iNES Mapper 0 ROM: 16KB PRG-ROM + 8KB CHR-ROM + Battery RAM */
    const size_t rom_size = 16 + 16384 + 8192;
    uint8_t *rom = (uint8_t *)calloc(1, rom_size);
    assert(rom != NULL);

    /* iNES Header */
    rom[0] = 'N'; rom[1] = 'E'; rom[2] = 'S'; rom[3] = 0x1A;
    rom[4] = 1;    /* 1 x 16KB PRG */
    rom[5] = 1;    /* 1 x 8KB CHR */
    rom[6] = 0x03; /* Vertical mirroring + Battery SRAM */
    rom[7] = 0x00; /* Mapper 0 */

    uint8_t *prg = rom + 16;
    uint8_t *chr = rom + 16 + 16384;

    /* Put solid color-3 tile at CHR tile index 1 */
    memset(chr + 16, 0xFF, 16);

    /* Program at $C000 (offset 0 in 16KB PRG):
     * Write 0x42 to PRG-RAM $6000, set PPU palette $3F00 = 0x16 (red),
     * enable BG rendering ($2001 = 0x0E), enable APU Pulse 1 tone,
     * read controller 1 A button into $6001, then loop.
     */
    size_t p = 0;
    prg[p++] = 0x78; /* SEI */
    prg[p++] = 0xA9; prg[p++] = 0x42;             /* LDA #$42 */
    prg[p++] = 0x8D; prg[p++] = 0x00; prg[p++] = 0x60; /* STA $6000 (Battery SRAM) */

    /* Write palette $3F00 = 0x16 (bright red/orange) */
    prg[p++] = 0xAD; prg[p++] = 0x02; prg[p++] = 0x20; /* LDA $2002 (reset latch) */
    prg[p++] = 0xA9; prg[p++] = 0x3F; prg[p++] = 0x8D; prg[p++] = 0x06; prg[p++] = 0x20; /* $2006 = $3F */
    prg[p++] = 0xA9; prg[p++] = 0x00; prg[p++] = 0x8D; prg[p++] = 0x06; prg[p++] = 0x20; /* $2006 = $00 */
    prg[p++] = 0xA9; prg[p++] = 0x16; prg[p++] = 0x8D; prg[p++] = 0x07; prg[p++] = 0x20; /* $2007 = $16 */

    /* Enable PPU BG + NMI */
    prg[p++] = 0xA9; prg[p++] = 0x80; prg[p++] = 0x8D; prg[p++] = 0x00; prg[p++] = 0x20; /* PPUCTRL NMI */
    prg[p++] = 0xA9; prg[p++] = 0x0E; prg[p++] = 0x8D; prg[p++] = 0x01; prg[p++] = 0x20; /* PPUMASK */

    /* Enable APU Pulse 1 tone */
    prg[p++] = 0xA9; prg[p++] = 0x01; prg[p++] = 0x8D; prg[p++] = 0x15; prg[p++] = 0x40; /* $4015 = 1 */
    prg[p++] = 0xA9; prg[p++] = 0xBF; prg[p++] = 0x8D; prg[p++] = 0x00; prg[p++] = 0x40; /* $4000 */
    prg[p++] = 0xA9; prg[p++] = 0x80; prg[p++] = 0x8D; prg[p++] = 0x02; prg[p++] = 0x40; /* $4002 */
    prg[p++] = 0xA9; prg[p++] = 0x08; prg[p++] = 0x8D; prg[p++] = 0x03; prg[p++] = 0x40; /* $4003 */

    /* Loop: strobe controller $4016 and store A button bit into $6001 */
    uint16_t loop_addr = (uint16_t)(0xC000u + p);
    prg[p++] = 0xA9; prg[p++] = 0x01; prg[p++] = 0x8D; prg[p++] = 0x16; prg[p++] = 0x40;
    prg[p++] = 0xA9; prg[p++] = 0x00; prg[p++] = 0x8D; prg[p++] = 0x16; prg[p++] = 0x40;
    prg[p++] = 0xAD; prg[p++] = 0x16; prg[p++] = 0x40; /* LDA $4016 */
    prg[p++] = 0x29; prg[p++] = 0x01;                  /* AND #$01 */
    prg[p++] = 0x8D; prg[p++] = 0x01; prg[p++] = 0x60; /* STA $6001 */
    prg[p++] = 0x4C; prg[p++] = (uint8_t)(loop_addr & 0xFFu); prg[p++] = (uint8_t)(loop_addr >> 8);

    /* NMI handler at $C100: increment $6002 and RTI */
    size_t nmi = 0x0100;
    prg[nmi++] = 0xEE; prg[nmi++] = 0x02; prg[nmi++] = 0x60; /* INC $6002 */
    prg[nmi++] = 0x40; /* RTI */

    /* Vectors at end of 16KB PRG ($FFFA..$FFFF -> offsets 0x3FFA..0x3FFF) */
    prg[0x3FFA] = 0x00; prg[0x3FFB] = 0xC1; /* NMI   -> $C100 */
    prg[0x3FFC] = 0x00; prg[0x3FFD] = 0xC0; /* RESET -> $C000 */
    prg[0x3FFE] = 0x00; prg[0x3FFF] = 0xC1; /* IRQ   -> $C100 */

    px_nes_t *emu = px_nes_create();
    px_ring_buffer_t *ring = px_ring_create(8192);
    assert(emu && ring);
    assert(px_nes_load_rom(emu, rom, rom_size));
    assert(px_nes_mapper_id(emu) == 0);
    assert(px_nes_sram_size(emu) == 8192);

    px_nes_set_buttons(emu, 0, PX_BTN_A);
    px_nes_step_frame(emu, ring);
    px_nes_step_frame(emu, ring);

    /* Verify CPU execution, Battery SRAM, Controller input, and VBlank NMI */
    assert(px_nes_sram_dirty(emu) == true);
    assert(px_nes_sram_data(emu)[0] == 0x42u);
    assert(px_nes_sram_data(emu)[1] == 0x01u); /* A pressed */
    assert(px_nes_sram_data(emu)[2] >= 1u);    /* NMI fired */

    /* Verify PPU backdrop palette 0x16 rendered */
    const uint32_t *fb = px_nes_framebuffer(emu);
    assert(fb[0] == 0xFFB53120u);

    /* Verify APU generated non-silent PCM across 2 full NTSC frames (~1470 samples) */
    assert(px_ring_available_read(ring) > 1000);
    int16_t nes_pcm[256 * 2];
    px_ring_read_int16(ring, nes_pcm, 256);
    bool nes_nonzero = false;
    for (int i = 0; i < 256 * 2; ++i) {
        if (nes_pcm[i] != 0) { nes_nonzero = true; break; }
    }
    assert(nes_nonzero);

    /* Save state round-trip */
    size_t st_sz = px_nes_state_size(emu);
    uint8_t *st_buf = (uint8_t *)malloc(st_sz);
    assert(st_buf != NULL);
    assert(px_nes_save_state(emu, st_buf, st_sz));

    px_nes_set_buttons(emu, 0, 0);
    px_nes_step_frame(emu, ring);
    assert(px_nes_sram_data(emu)[1] == 0x00u);

    assert(px_nes_load_state(emu, st_buf, st_sz));
    assert(px_nes_sram_data(emu)[1] == 0x01u);

    free(st_buf);
    free(rom);
    px_ring_destroy(ring);
    px_nes_destroy(emu);
}

/* 5. Dynamic Libretro host tests (pixel conversion + dlopen mock core) */
static void test_libretro_host(void) {
    /* Pixel conversion check: RGB565 pure red (0xF800) -> 0xFFFF0000 BGRA */
    uint16_t src565[2] = { 0xF800u, 0x001Fu };
    uint32_t dst[2] = { 0, 0 };
    px_libretro_convert_pixels(2, src565, 2, 1, 4, dst);
    assert(dst[0] == 0xFFFF0000u);
    assert(dst[1] == 0xFF0000FFu);

    /* Dynamic load of mock shared library */
    px_libretro_host_t *host = px_libretro_create("/tmp", "/tmp");
    px_ring_buffer_t *ring = px_ring_create(2048);
    assert(host && ring);

    char err[256] = {0};
    assert(px_libretro_load_core(host, MOCK_LIBRETRO_PATH, err, sizeof(err)));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    assert(strcmp(info.library_name, "PixoraMockCore") == 0);

    uint8_t dummy_rom[4] = { 5, 0, 0, 0 };
    assert(px_libretro_load_game(host, "demo.mock", dummy_rom, sizeof(dummy_rom)));
    unsigned disc = 99;
    assert(px_libretro_disc_info(host, &disc) == 2 && disc == 0);
    assert(px_libretro_select_disc(host, 1));
    assert(!px_libretro_select_disc(host, 2));
    assert(px_libretro_disc_info(host, &disc) == 2 && disc == 1);

    px_libretro_set_buttons(host, 0, PX_BTN_A | PX_BTN_C_UP);
    px_libretro_set_analog(host, 0, 20000, 0, 0, 0);
    px_libretro_set_pointer(host, 8192, 16384, true);
    px_libretro_set_buttons(host, 2, PX_BTN_B);
    px_libretro_set_analog(host, 3, 0, 4200, 0, 0);
    px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w == 16 && h == 16);
    assert(fb[0] == 0xFFFF0000u); /* Red when A pressed */
    assert(px_ring_available_read(ring) == 32);
    assert(px_libretro_sram_size(host) == 64);
    assert(px_libretro_sram_data(host)[0] == 15); /* 5 + 10 */
    assert(px_libretro_sram_data(host)[1] == 1);  /* Left analog X forwarded */
    assert(px_libretro_sram_data(host)[2] == 1);  /* N64 C-Up synthesized to Right analog Y */
    assert(px_libretro_sram_data(host)[3] == 1);  /* DS Pointer touch forwarded */
    const uint8_t *ports = px_libretro_sram_data(host);
    assert(ports[12] == 1); /* The core saw the second disc with its tray closed. */
    assert(ports[4] == 0 && ports[5] == 0 && ports[6] == 1 && ports[7] == 0);
    assert(ports[8] == 0 && ports[9] == 0 && ports[10] == 0 && ports[11] == 42);

    /* Save state & restore */
    size_t st_sz = px_libretro_state_size(host);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));

    px_libretro_set_buttons(host, 0, 0);
    px_libretro_step_frame(host, ring);
    assert(px_libretro_sram_data(host)[0] == 16);

    assert(px_libretro_load_state(host, st, st_sz));
    assert(px_libretro_sram_data(host)[0] == 15);

    px_libretro_set_buttons(host, 0, PX_BTN_SELECT);
    px_ring_clear(ring);
    px_libretro_step_frames(host, 3, ring); /* 16 duplicate, 17 fresh, 18 duplicate */
    const uint32_t *latest = px_libretro_framebuffer(host, &w, &h);
    assert(latest && w == 15 && h == 16);
    assert(latest[0] == 0xff00008cu && latest[15] == 0xff00ff00u);
    assert(px_libretro_sram_data(host)[0] == 18 && px_ring_available_read(ring) == 32);
    px_libretro_step_frames(host, 3, NULL); /* ends on a fresh frame */
    assert(px_libretro_framebuffer(host, &w, &h)[0] == 0xff0000adu);

    free(st);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

int main(void) {
    printf("Running Pixora C11 Emulation Core Test Suite...\n");
    RUN_TEST(test_ring_buffer);
    RUN_TEST(test_chip8_core);
    RUN_TEST(test_gb_core);
    RUN_TEST(test_nes_core);
    RUN_TEST(test_libretro_host);
    printf("All %d C11 core tests passed!\n", g_tests_passed);
    return 0;
}
