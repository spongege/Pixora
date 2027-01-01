#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

/* Minimal mock Libretro core used exclusively by Pixora's C test suite */
typedef struct {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool need_fullpath;
    bool block_extract;
} retro_system_info_t;

typedef struct {
    unsigned base_width, base_height, max_width, max_height;
    float aspect_ratio;
} retro_game_geometry_t;

typedef struct {
    double fps, sample_rate;
} retro_system_timing_t;

typedef struct {
    retro_game_geometry_t geometry;
    retro_system_timing_t timing;
} retro_system_av_info_t;

typedef struct {
    const char *path;
    const void *data;
    size_t size;
    const char *meta;
} retro_game_info_t;

typedef bool (*retro_environment_t)(unsigned cmd, void *data);
typedef void (*retro_video_refresh_t)(const void *data, unsigned w, unsigned h, size_t pitch);
typedef void (*retro_audio_sample_t)(int16_t l, int16_t r);
typedef size_t (*retro_audio_sample_batch_t)(const int16_t *data, size_t frames);
typedef void (*retro_input_poll_t)(void);
typedef int16_t (*retro_input_state_t)(unsigned port, unsigned device, unsigned index, unsigned id);

static retro_environment_t g_env = NULL;
static retro_video_refresh_t g_video = NULL;
static retro_audio_sample_batch_t g_audio_batch = NULL;
static retro_input_poll_t g_input_poll = NULL;
static retro_input_state_t g_input_state = NULL;

static uint32_t g_frame_counter = 0;
static uint8_t g_sram[64];
static uint16_t g_fb[16 * 16]; /* RGB565 */
static bool tray_open;
static unsigned current_disc;
static bool eject(bool open) { tray_open = open; return true; }
static bool is_ejected(void) { return tray_open; }
static unsigned disc_index(void) { return current_disc; }
static unsigned disc_count(void) { return 2; }
static bool select_disc(unsigned index) {
    if (!tray_open || index >= disc_count()) return false;
    current_disc = index;
    return true;
}

unsigned retro_api_version(void) { return 1; }

void retro_get_system_info(retro_system_info_t *info) {
    info->library_name = "PixoraMockCore";
    info->library_version = "1.0";
    info->valid_extensions = "mock";
    info->need_fullpath = false;
    info->block_extract = false;
}

void retro_get_system_av_info(retro_system_av_info_t *info) {
    info->geometry.base_width = 16;
    info->geometry.base_height = 16;
    info->geometry.max_width = 16;
    info->geometry.max_height = 16;
    info->geometry.aspect_ratio = 1.0f;
    info->timing.fps = 60.0;
    info->timing.sample_rate = 44100.0;
}

void retro_set_environment(retro_environment_t cb) { g_env = cb; }
void retro_set_video_refresh(retro_video_refresh_t cb) { g_video = cb; }
void retro_set_audio_sample(retro_audio_sample_t cb) { (void)cb; }
void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { g_audio_batch = cb; }
void retro_set_input_poll(retro_input_poll_t cb) { g_input_poll = cb; }
void retro_set_input_state(retro_input_state_t cb) { g_input_state = cb; }

void retro_init(void) {
    g_frame_counter = 0;
    tray_open = false;
    current_disc = 0;
    static const struct {
        bool (*eject)(bool);
        bool (*is_ejected)(void);
        unsigned (*index)(void);
        bool (*select)(unsigned);
        unsigned (*count)(void);
    } disks = { eject, is_ejected, disc_index, select_disc, disc_count };
    if (g_env) g_env(13, (void *)&disks);
    memset(g_sram, 0, sizeof(g_sram));
}

void retro_deinit(void) {}

void retro_reset(void) {
    g_frame_counter = 0;
}

bool retro_load_game(const retro_game_info_t *game) {
    if (!game || !game->data || game->size == 0) return false;
    int fmt = 2; /* RGB565 */
    if (g_env) g_env(10, &fmt);
    g_frame_counter = ((const uint8_t *)game->data)[0];
    return true;
}

void retro_unload_game(void) {}

void retro_run(void) {
    if (g_input_poll) g_input_poll();
    int16_t a_pressed = g_input_state ? g_input_state(0, 1, 0, 8) : 0;
    int16_t lx = g_input_state ? g_input_state(0, 5, 0, 0) : 0;
    int16_t ry = g_input_state ? g_input_state(0, 5, 1, 1) : 0;
    int16_t ptr_pressed = g_input_state ? g_input_state(0, 6, 0, 2) : 0;
    int16_t ptr_x = g_input_state ? g_input_state(0, 6, 0, 0) : 0;

    g_frame_counter += (a_pressed ? 10u : 1u);
    g_sram[0] = (uint8_t)(g_frame_counter & 0xFFu);
    g_sram[12] = tray_open ? 0xffu : (uint8_t)current_disc;
    g_sram[1] = (lx > 10000) ? 1u : 0u;
    g_sram[2] = (ry < -10000) ? 1u : 0u; /* C-Up synthesizes -32767 on Right Analog Y */
    g_sram[3] = (ptr_pressed && ptr_x > 1000) ? 1u : 0u;
    for (unsigned port = 0; port < 4; ++port) {
        g_sram[4 + port] = g_input_state(port, 1, 0, 0) != 0;
        g_sram[8 + port] = (uint8_t)(g_input_state(port, 5, 0, 1) / 100);
    }

    uint16_t color = a_pressed ? 0xF800u : 0x07E0u; /* Red when A pressed, Green otherwise */
    for (int i = 0; i < 16 * 16; ++i) g_fb[i] = color;
    /* With Select held, submit a padded row then a duplicate and reuse the source immediately. */
    bool duplicates = g_input_state && g_input_state(0, 1, 0, 2);
    if (duplicates) {
        g_fb[0] = (uint16_t)(g_frame_counter & 31);
        if (g_video) g_video((g_frame_counter % 2) ? g_fb : NULL, 15, 16, 16 * sizeof(uint16_t));
        memset(g_fb, 0, sizeof(g_fb));
    } else if (g_video) {
        g_video(g_fb, 16, 16, 16 * sizeof(uint16_t));
    }

    int16_t pcm[32 * 2];
    for (int i = 0; i < 32; ++i) {
        pcm[i * 2] = 1234;
        pcm[i * 2 + 1] = -1234;
    }
    if (g_audio_batch) g_audio_batch(pcm, 32);
}

size_t retro_serialize_size(void) { return sizeof(g_frame_counter) + sizeof(g_sram); }

bool retro_serialize(void *data, size_t size) {
    if (!data || size < retro_serialize_size()) return false;
    memcpy(data, &g_frame_counter, sizeof(g_frame_counter));
    memcpy((uint8_t *)data + sizeof(g_frame_counter), g_sram, sizeof(g_sram));
    return true;
}

bool retro_unserialize(const void *data, size_t size) {
    if (!data || size < retro_serialize_size()) return false;
    memcpy(&g_frame_counter, data, sizeof(g_frame_counter));
    memcpy(g_sram, (const uint8_t *)data + sizeof(g_frame_counter), sizeof(g_sram));
    return true;
}

void *retro_get_memory_data(unsigned id) { return (id == 0) ? g_sram : NULL; }
size_t retro_get_memory_size(unsigned id) { return (id == 0) ? sizeof(g_sram) : 0; }
