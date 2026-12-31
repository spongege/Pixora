#include "PixoraCCores.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool ds_screen_has_color(px_libretro_host_t *host, unsigned shift) {
    uint32_t w = 0, h = 0;
    const uint32_t *pixels = px_libretro_framebuffer(host, &w, &h);
    if (!pixels || w != 256 || h < 192) return false;
    unsigned count = 0;
    for (size_t i = 0; i < (size_t)w * h; i += 17) {
        uint32_t rgb = pixels[i] & 0x00ffffffu;
        unsigned selected = (rgb >> shift) & 255;
        unsigned other = (rgb >> (shift == 16 ? 8 : 16)) & 255;
        if (selected > 192 && other < 32 && (rgb & 255) < 32) ++count;
    }
    return count > 500;
}

/* Read the public libretro RAM region in the controlled DS test program. */
static void verify_ds_cheat_toggle(const char *core, px_libretro_host_t *host, px_ring_buffer_t *ring) {
    void *module = dlopen(core, RTLD_NOW | RTLD_LOCAL);
    assert(module);
    void *(*memory)(unsigned) = (void *(*)(unsigned))dlsym(module, "retro_get_memory_data");
    size_t (*size)(unsigned) = (size_t (*)(unsigned))dlsym(module, "retro_get_memory_size");
    const unsigned system_ram = 2;
    const size_t offset = 0x3ea900;
    assert(memory && size && size(system_ram) > offset);
    uint8_t *ram = memory(system_ram);
    assert(ram);
    uint8_t original = ram[offset];
    px_libretro_cheat_set(host, 0, true, "223EA900+0000005A");
    for (int i = 0; i < 2; ++i) {
        ram[offset] = 0;
        px_libretro_step_frame(host, ring);
        assert(ram[offset] == 0x5a);
    }
    px_libretro_cheat_reset(host);
    ram[offset] = original;
    px_libretro_step_frame(host, ring);
    assert(ram[offset] == original);
    dlclose(module);
}

void verify_homebrew(const char *core, const char *scratch, const char *ext) {
    bool psx = strcmp(ext, "m3u") == 0;
    bool ds = strcmp(ext, "nds") == 0;
    char path[4096];
    int n = snprintf(path, sizeof(path), "%s/test.%s", scratch, ext);
    assert(n > 0 && (size_t)n < sizeof(path));
    FILE *file = fopen(path, "rb");
    assert(file && fseek(file, 0, SEEK_END) == 0);
    long end = ftell(file);
    assert(end > 0);
    size_t size = (size_t)end;
    rewind(file);
    uint8_t *rom = malloc(size);
    assert(rom && fread(rom, 1, size, file) == size);
    fclose(file);

    px_libretro_host_t *host = px_libretro_create(scratch, scratch);
    px_ring_buffer_t *ring = px_ring_create(16384);
    assert(host && ring);
    if (ds) {
        px_libretro_set_option(host, "melonds_boot_directly", "enabled");
        px_libretro_set_option(host, "melonds_screen_layout", "Top/Bottom");
    } else if (!psx) {
        px_libretro_set_option(host, "parallel-n64-gfxplugin", "angrylion");
        px_libretro_set_option(host, "parallel-n64-rspplugin", "cxd4");
        px_libretro_set_option(host, "parallel-n64-cpucore", "cached_interpreter");
    }
    char error[512] = {0};
    assert(px_libretro_load_core(host, core, error, sizeof(error)));
    assert(px_libretro_load_game(host, path, rom, size));
    uint32_t w = 0, h = 0;
    bool picture = false;
    for (int frame = 0; frame < 300; ++frame) {
        px_libretro_step_frame(host, ring);
        const uint32_t *pixels = px_libretro_framebuffer(host, &w, &h);
        if (!pixels || w == 0 || h == 0 || frame < 10) continue;
        for (size_t j = 0; j < (size_t)w * h; j += 7) {
            if (pixels[j] != pixels[0]) { picture = true; break; }
        }
        if (picture && (!ds || ds_screen_has_color(host, 16)) && px_ring_available_read(ring) > 0) break;
    }
    assert(w >= 160 && h >= 192 && picture);
    if (ds) {
        verify_ds_cheat_toggle(core, host, ring);
        assert(ds_screen_has_color(host, 16));
        px_libretro_set_buttons(host, 0, PX_BTN_A);
        for (int i = 0; i < 360 && !ds_screen_has_color(host, 8); ++i) px_libretro_step_frame(host, ring);
        assert(ds_screen_has_color(host, 8)); /* The program turns green while A is held. */
    }
    if (psx) {
        unsigned disc;
        assert(px_libretro_disc_info(host, &disc) == 2 && disc == 0);
        assert(px_libretro_select_disc(host, 1));
        assert(px_libretro_disc_info(host, &disc) == 2 && disc == 1);
        px_libretro_step_frame(host, ring);
        assert(px_libretro_select_disc(host, 0));
        assert(px_libretro_disc_info(host, &disc) == 2 && disc == 0);
    }
    assert(px_ring_available_read(ring) > 0);
    size_t state_size = px_libretro_state_size(host);
    uint8_t *state = malloc(state_size);
    assert(state_size && state && px_libretro_save_state(host, state, state_size));
    px_libretro_step_frame(host, ring);
    assert(px_libretro_load_state(host, state, state_size));
    printf("  [PASS] %s: %ux%u, audio=%zu frames, state=%zu bytes\n",
           ext, w, h, px_ring_available_read(ring), state_size);
    free(state);
    px_libretro_destroy(host);
    px_ring_destroy(ring);
    free(rom);
}
