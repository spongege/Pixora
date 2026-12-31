#include "PixoraCCores.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <limits.h>

/* Verifies that Pixora's C11 dynamic host loads, runs, renders video+audio,
 * and saves/restores states with generated test programs. */

void verify_homebrew(const char *core, const char *scratch, const char *ext);
static const char *scratch;
static void run_n64(const char *path) { verify_homebrew(path, scratch, "z64"); }
static void run_ds(const char *path) { verify_homebrew(path, scratch, "nds"); }
static void run_ps1(const char *path) { verify_homebrew(path, scratch, "m3u"); }

static const char *rom_path_for(const char *name) {
    static char path[4096];
    int n = snprintf(path, sizeof(path), "%s/%s", scratch, name);
    assert(n > 0 && (size_t)n < sizeof(path));
    return path;
}

static void write_temp_rom(const char *path, const uint8_t *data, size_t size) {
    FILE *f = fopen(path, "wb");
    assert(f != NULL);
    assert(fwrite(data, 1, size, f) == size);
    fclose(f);
}

static void verify_core_loads(const char *path, const char *expected_name_substr) {
    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    assert(host != NULL);

    char err[512] = {0};
    bool loaded = px_libretro_load_core(host, path, err, sizeof(err));
    if (!loaded) {
        fprintf(stderr, "FAILED to load %s: %s\n", path, err);
    }
    assert(loaded);

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [LOAD] %-28s v%-14s need_fullpath=%d ext=%s\n",
           info.library_name, info.library_version, info.need_fullpath ? 1 : 0, info.valid_extensions);
    assert(strstr(info.library_name, expected_name_substr) != NULL);

    px_libretro_destroy(host);
}

static void verify_fceumm_runs_nes(const char *path) {
    const size_t rom_size = 16 + 16384 + 8192;
    uint8_t *rom = (uint8_t *)calloc(1, rom_size);
    assert(rom != NULL);
    rom[0] = 'N'; rom[1] = 'E'; rom[2] = 'S'; rom[3] = 0x1A;
    rom[4] = 1; rom[5] = 1; rom[6] = 0x03;
    uint8_t *prg = rom + 16;
    prg[0] = 0x78; /* SEI */
    prg[1] = 0x4C; prg[2] = 0x01; prg[3] = 0xC0; /* JMP $C001 */
    prg[0x3FFA] = 0x01; prg[0x3FFB] = 0xC0;
    prg[0x3FFC] = 0x00; prg[0x3FFD] = 0xC0;
    prg[0x3FFE] = 0x01; prg[0x3FFF] = 0xC0;

    const char *rom_path = rom_path_for("px_test.nes");
    write_temp_rom(rom_path, rom, rom_size);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, rom_size));

    px_libretro_set_buttons(host, 0, PX_BTN_START);
    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w >= 240 && h >= 200);
    assert(px_ring_available_read(ring) > 500);

    px_libretro_cheat_reset(host);
    px_libretro_cheat_set(host, 0, true, "SXIOPO");

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] FCEUmm (NES):       %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

static void verify_gambatte_runs_gb(const char *path) {
    uint8_t *rom = (uint8_t *)calloc(1, 32768);
    assert(rom != NULL);
    memcpy(rom + 0x0134, "PIXORATEST", 10);
    rom[0x0147] = 0x03; /* MBC1+RAM+Battery */
    rom[0x0149] = 0x02; /* 8KB SRAM */
    uint8_t csum = 0;
    for (int a = 0x0134; a <= 0x014C; ++a) csum = (uint8_t)(csum - rom[a] - 1);
    rom[0x014D] = csum;
    rom[0x0100] = 0x18; rom[0x0101] = 0xFE;

    const char *rom_path = rom_path_for("px_test.gb");
    write_temp_rom(rom_path, rom, 32768);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    px_libretro_set_option(host, "gambatte_gb_colorization", "internal");
    px_libretro_set_option(host, "gambatte_gb_internal_palette", "GB - DMG");
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, 32768));

    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w == 160 && h == 144);
    assert(px_ring_available_read(ring) > 500);

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] Gambatte (GB/GBC):  %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

static void verify_vba_next_runs_gba(const char *path) {
    uint8_t *rom = (uint8_t *)calloc(1, 32768);
    assert(rom != NULL);
    rom[0] = 0xFE; rom[1] = 0xFF; rom[2] = 0xFF; rom[3] = 0xEA; /* ARM B . */
    memcpy(rom + 0xA0, "PIXORAGBA", 9);
    rom[0xB2] = 0x96;
    uint8_t chk = 0;
    for (int i = 0xA0; i <= 0xBC; ++i) chk = (uint8_t)(chk - rom[i]);
    rom[0xBD] = (uint8_t)(chk - 0x19);

    const char *rom_path = rom_path_for("px_test.gba");
    write_temp_rom(rom_path, rom, 32768);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, 32768));

    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w == 240 && h == 160);
    assert(px_ring_available_read(ring) > 500);

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] VBA-Next (GBA HLE): %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

static void verify_snes9x_runs_snes(const char *path) {
    uint8_t *rom = (uint8_t *)calloc(1, 32768);
    assert(rom != NULL);
    rom[0] = 0x80; rom[1] = 0xFE; /* 65816 BRA -2 */
    memcpy(rom + 0x7FC0, "PIXORA SNES TEST     ", 21);
    rom[0x7FD5] = 0x20; /* LoROM */
    rom[0x7FD7] = 0x05;
    rom[0x7FDC] = 0xFF; rom[0x7FDD] = 0xFF;
    rom[0x7FFC] = 0x00; rom[0x7FFD] = 0x80;

    const char *rom_path = rom_path_for("px_test.sfc");
    write_temp_rom(rom_path, rom, 32768);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, 32768));

    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w >= 256 && h >= 224);
    assert(px_ring_available_read(ring) > 500);

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] Snes9x (SNES):      %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

static void verify_gpgx_runs_genesis(const char *path) {
    uint8_t *rom = (uint8_t *)calloc(1, 65536);
    assert(rom != NULL);
    rom[0] = 0x00; rom[1] = 0xFF; rom[2] = 0xFE; rom[3] = 0x00;
    rom[4] = 0x00; rom[5] = 0x00; rom[6] = 0x02; rom[7] = 0x00;
    memcpy(rom + 0x100, "SEGA MEGA DRIVE ", 16);
    rom[0x200] = 0x60; rom[0x201] = 0xFE; /* 68000 BRA.S -2 */

    const char *rom_path = rom_path_for("px_test.md");
    write_temp_rom(rom_path, rom, 65536);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, 65536));

    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w >= 256 && h >= 192);
    assert(px_ring_available_read(ring) > 500);

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] Genesis Plus GX:    %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

static void verify_pce_runs_hucard(const char *path) {
    /* Minimal valid 32KB HuCard ROM: RESET vector at 0x1FFE -> $E000 (offset 0), BRA -2 (0x80 0xFE) */
    uint8_t *rom = (uint8_t *)calloc(1, 32768);
    assert(rom != NULL);
    rom[0] = 0x80; rom[1] = 0xFE;
    rom[0x1FFE] = 0x00; rom[0x1FFF] = 0xE0;

    const char *rom_path = rom_path_for("px_test.pce");
    write_temp_rom(rom_path, rom, 32768);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    char err[512] = {0};
    assert(px_libretro_load_core(host, path, err, sizeof(err)));
    assert(px_libretro_load_game(host, rom_path, rom, 32768));

    for (int i = 0; i < 4; ++i) px_libretro_step_frame(host, ring);

    uint32_t w = 0, h = 0;
    const uint32_t *fb = px_libretro_framebuffer(host, &w, &h);
    assert(fb != NULL && w >= 256 && h >= 200);
    assert(px_ring_available_read(ring) > 500);

    size_t st_sz = px_libretro_state_size(host);
    assert(st_sz > 0);
    uint8_t *st = (uint8_t *)malloc(st_sz);
    assert(st && px_libretro_save_state(host, st, st_sz));
    assert(px_libretro_load_state(host, st, st_sz));

    px_libretro_info_t info;
    px_libretro_get_info(host, &info);
    printf("  [PASS] Beetle PCE Fast:    %ux%u @ %.0fHz, audio=%zu, state=%zu B\n",
           w, h, info.sample_rate, px_ring_available_read(ring), st_sz);

    free(st);
    free(rom);
    remove(rom_path);
    px_ring_destroy(ring);
    px_libretro_destroy(host);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "Usage: %s CORE_DIRECTORY SCRATCH_DIRECTORY\n", argv[0]);
        return 2;
    }
    scratch = argv[2];
    setbuf(stdout, NULL);
    const struct {
        const char *stem;
        const char *name;
        void (*run)(const char *);
    } cores[] = {
        {"fceumm", "FCEUmm", verify_fceumm_runs_nes},
        {"gambatte", "Gambatte", verify_gambatte_runs_gb},
        {"vba_next", "VBA", verify_vba_next_runs_gba},
        {"snes9x", "Snes9x", verify_snes9x_runs_snes},
        {"genesis_plus_gx", "Genesis Plus GX", verify_gpgx_runs_genesis},
        {"mednafen_pce_fast", "PCE", verify_pce_runs_hucard},
        {"melonds", "melonDS", run_ds},
        {"parallel_n64", "ParaLLEl", run_n64},
        {"pcsx_rearmed", "PCSX", run_ps1}
    };
#ifdef __APPLE__
    const char *extension = "dylib";
#else
    const char *extension = "so";
#endif
    for (size_t i = 0; i < sizeof(cores) / sizeof(cores[0]); ++i) {
        char binary[4096];
        int n = snprintf(binary, sizeof(binary), "%s/%s_libretro.%s", argv[1], cores[i].stem, extension);
        assert(n > 0 && (size_t)n < sizeof(binary));
        verify_core_loads(binary, cores[i].name);
        if (cores[i].run != NULL) cores[i].run(binary);
    }
    puts("All nine core binaries loaded. All nine runtime fixtures passed video, audio and state restoration.");
    return 0;
}
