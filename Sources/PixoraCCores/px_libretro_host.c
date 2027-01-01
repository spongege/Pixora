#include "px_libretro_host.h"
#include "PixoraCCores.h"
#include <dlfcn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Self-contained Libretro C ABI definitions */
#define RETRO_API_VERSION 1

#define RETRO_DEVICE_JOYPAD 1
#define RETRO_DEVICE_ANALOG 5
#define RETRO_DEVICE_POINTER 6

#define RETRO_DEVICE_ID_JOYPAD_B      0
#define RETRO_DEVICE_ID_JOYPAD_Y      1
#define RETRO_DEVICE_ID_JOYPAD_SELECT 2
#define RETRO_DEVICE_ID_JOYPAD_START  3
#define RETRO_DEVICE_ID_JOYPAD_UP     4
#define RETRO_DEVICE_ID_JOYPAD_DOWN   5
#define RETRO_DEVICE_ID_JOYPAD_LEFT   6
#define RETRO_DEVICE_ID_JOYPAD_RIGHT  7
#define RETRO_DEVICE_ID_JOYPAD_A      8
#define RETRO_DEVICE_ID_JOYPAD_X      9
#define RETRO_DEVICE_ID_JOYPAD_L      10
#define RETRO_DEVICE_ID_JOYPAD_R      11
#define RETRO_DEVICE_ID_JOYPAD_L2     12
#define RETRO_DEVICE_ID_JOYPAD_R2     13
#define RETRO_DEVICE_ID_JOYPAD_L3     14
#define RETRO_DEVICE_ID_JOYPAD_R3     15
#define RETRO_DEVICE_ID_JOYPAD_MASK   256

#define RETRO_DEVICE_INDEX_ANALOG_LEFT  0
#define RETRO_DEVICE_INDEX_ANALOG_RIGHT 1
#define RETRO_DEVICE_ID_ANALOG_X        0
#define RETRO_DEVICE_ID_ANALOG_Y        1

#define RETRO_DEVICE_ID_POINTER_X       0
#define RETRO_DEVICE_ID_POINTER_Y       1
#define RETRO_DEVICE_ID_POINTER_PRESSED 2
#define RETRO_DEVICE_ID_POINTER_COUNT   3

#define RETRO_MEMORY_SAVE_RAM 0

#define RETRO_PIXEL_FORMAT_0RGB1555 0
#define RETRO_PIXEL_FORMAT_XRGB8888 1
#define RETRO_PIXEL_FORMAT_RGB565   2

#define RETRO_ENVIRONMENT_EXPERIMENTAL 0x10000u
#define RETRO_ENVIRONMENT_SET_ROTATION            1u
#define RETRO_ENVIRONMENT_GET_OVERSCAN            2u
#define RETRO_ENVIRONMENT_GET_CAN_DUPE            3u
#define RETRO_ENVIRONMENT_SET_MESSAGE             6u
#define RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL   8u
#define RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY    9u
#define RETRO_ENVIRONMENT_SET_PIXEL_FORMAT        10u
#define RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS   11u
#define RETRO_ENVIRONMENT_GET_VARIABLE            15u
#define RETRO_ENVIRONMENT_SET_VARIABLES           16u
#define RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE     17u
#define RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME     18u
#define RETRO_ENVIRONMENT_GET_LIBRETRO_PATH       19u
#define RETRO_ENVIRONMENT_GET_LOG_INTERFACE       27u
#define RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIR     30u
#define RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY      31u
#define RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO      32u
#define RETRO_ENVIRONMENT_SET_CONTROLLER_INFO     35u
#define RETRO_ENVIRONMENT_SET_MEMORY_MAPS         36u
#define RETRO_ENVIRONMENT_SET_GEOMETRY            37u
#define RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS (42u | RETRO_ENVIRONMENT_EXPERIMENTAL)
#define RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS 44u
#define RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE  (47u | RETRO_ENVIRONMENT_EXPERIMENTAL)
#define RETRO_ENVIRONMENT_GET_INPUT_BITMASKS      (51u | RETRO_ENVIRONMENT_EXPERIMENTAL)
#define RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION 52u
#define RETRO_ENVIRONMENT_GET_FASTFORWARDING      (49u | RETRO_ENVIRONMENT_EXPERIMENTAL)
#define RETRO_ENVIRONMENT_GET_INPUT_MAX_USERS     61u

#define PX_MAX_CORE_OPTIONS 128

/* Both libretro disk control interfaces start with these five callbacks. */
typedef struct {
    bool (*set_ejected)(bool);
    bool (*is_ejected)(void);
    unsigned (*index)(void);
    bool (*select)(unsigned);
    unsigned (*count)(void);
} px_disc_callbacks_t;

typedef struct {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool need_fullpath;
    bool block_extract;
} retro_system_info_t;

typedef struct {
    unsigned base_width;
    unsigned base_height;
    unsigned max_width;
    unsigned max_height;
    float aspect_ratio;
} retro_game_geometry_t;

typedef struct {
    double fps;
    double sample_rate;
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

typedef struct {
    const char *key;
    const char *value;
} retro_variable_t;

typedef void (*retro_log_printf_t)(int level, const char *fmt, ...);
typedef struct {
    retro_log_printf_t log;
} retro_log_callback_t;

typedef bool (*retro_environment_t)(unsigned cmd, void *data);
typedef void (*retro_video_refresh_t)(const void *data, unsigned width, unsigned height, size_t pitch);
typedef void (*retro_audio_sample_t)(int16_t left, int16_t right);
typedef size_t (*retro_audio_sample_batch_t)(const int16_t *data, size_t frames);
typedef void (*retro_input_poll_t)(void);
typedef int16_t (*retro_input_state_t)(unsigned port, unsigned device, unsigned index, unsigned id);

typedef void (*fn_retro_init_t)(void);
typedef void (*fn_retro_deinit_t)(void);
typedef unsigned (*fn_retro_api_version_t)(void);
typedef void (*fn_retro_get_system_info_t)(retro_system_info_t *info);
typedef void (*fn_retro_get_system_av_info_t)(retro_system_av_info_t *info);
typedef void (*fn_retro_set_environment_t)(retro_environment_t);
typedef void (*fn_retro_set_video_refresh_t)(retro_video_refresh_t);
typedef void (*fn_retro_set_audio_sample_t)(retro_audio_sample_t);
typedef void (*fn_retro_set_audio_sample_batch_t)(retro_audio_sample_batch_t);
typedef void (*fn_retro_set_input_poll_t)(retro_input_poll_t);
typedef void (*fn_retro_set_input_state_t)(retro_input_state_t);
typedef void (*fn_retro_set_controller_port_device_t)(unsigned port, unsigned device);
typedef void (*fn_retro_reset_t)(void);
typedef void (*fn_retro_run_t)(void);
typedef size_t (*fn_retro_serialize_size_t)(void);
typedef bool (*fn_retro_serialize_t)(void *data, size_t size);
typedef bool (*fn_retro_unserialize_t)(const void *data, size_t size);
typedef void (*fn_retro_cheat_reset_t)(void);
typedef void (*fn_retro_cheat_set_t)(unsigned index, bool enabled, const char *code);
typedef bool (*fn_retro_load_game_t)(const retro_game_info_t *game);
typedef void (*fn_retro_unload_game_t)(void);
typedef void *(*fn_retro_get_memory_data_t)(unsigned id);
typedef size_t (*fn_retro_get_memory_size_t)(unsigned id);

typedef struct {
    char key[96];
    char value[96];
} px_core_option_t;

struct px_libretro_host {
    px_disc_callbacks_t discs;
    void *dl_handle;
    bool core_initialized;
    bool game_loaded;

    char core_path[512];
    char system_dir[512];
    char save_dir[512];

    fn_retro_init_t fn_init;
    fn_retro_deinit_t fn_deinit;
    fn_retro_api_version_t fn_api_version;
    fn_retro_get_system_info_t fn_get_system_info;
    fn_retro_get_system_av_info_t fn_get_system_av_info;
    fn_retro_set_environment_t fn_set_environment;
    fn_retro_set_video_refresh_t fn_set_video_refresh;
    fn_retro_set_audio_sample_t fn_set_audio_sample;
    fn_retro_set_audio_sample_batch_t fn_set_audio_sample_batch;
    fn_retro_set_input_poll_t fn_set_input_poll;
    fn_retro_set_input_state_t fn_set_input_state;
    fn_retro_set_controller_port_device_t fn_set_controller_device;
    fn_retro_reset_t fn_reset;
    fn_retro_run_t fn_run;
    fn_retro_serialize_size_t fn_serialize_size;
    fn_retro_serialize_t fn_serialize;
    fn_retro_unserialize_t fn_unserialize;
    fn_retro_cheat_reset_t fn_cheat_reset;
    fn_retro_cheat_set_t fn_cheat_set;
    fn_retro_load_game_t fn_load_game;
    fn_retro_unload_game_t fn_unload_game;
    fn_retro_get_memory_data_t fn_get_memory_data;
    fn_retro_get_memory_size_t fn_get_memory_size;

    px_libretro_info_t info;
    int pixel_format;
    bool fast_forwarding;

    px_core_option_t options[PX_MAX_CORE_OPTIONS];
    size_t option_count;
    bool options_dirty;

    uint32_t *framebuffer;
    size_t fb_capacity_pixels;
    bool defer_video;
    uint8_t *pending_pixels;
    size_t pending_capacity;
    unsigned pending_width, pending_height;
    size_t pending_pitch;
    int pending_format;
    uint32_t fb_width;
    uint32_t fb_height;

    uint32_t buttons[4];
    int16_t analog_lx[4];
    int16_t analog_ly[4];
    int16_t analog_rx[4];
    int16_t analog_ry[4];
    int16_t pointer_x;
    int16_t pointer_y;
    bool pointer_pressed;
    px_ring_buffer_t *active_audio_ring;
};

static _Thread_local px_libretro_host_t *g_active_host = NULL;

static void px_retro_log_stub(int level, const char *fmt, ...) {
    (void)level;
    (void)fmt;
}

static const char *find_option(const px_libretro_host_t *h, const char *key) {
    if (!h || !key) return NULL;
    for (size_t i = 0; i < h->option_count; ++i) {
        if (strcmp(h->options[i].key, key) == 0) {
            return h->options[i].value;
        }
    }
    return NULL;
}

static void upsert_option(px_libretro_host_t *h, const char *key, const char *val, bool overwrite) {
    if (!h || !key || !val) return;
    for (size_t i = 0; i < h->option_count; ++i) {
        if (strcmp(h->options[i].key, key) == 0) {
            if (overwrite && strcmp(h->options[i].value, val) != 0) {
                snprintf(h->options[i].value, sizeof(h->options[i].value), "%s", val);
                h->options_dirty = true;
            }
            return;
        }
    }
    if (h->option_count < PX_MAX_CORE_OPTIONS) {
        px_core_option_t *slot = &h->options[h->option_count++];
        snprintf(slot->key, sizeof(slot->key), "%s", key);
        snprintf(slot->value, sizeof(slot->value), "%s", val);
        if (overwrite) h->options_dirty = true;
    }
}

static void register_default_variables(px_libretro_host_t *h, const retro_variable_t *vars) {
    if (!h || !vars) return;
    for (const retro_variable_t *v = vars; v->key && v->value; ++v) {
        /* Format: "Description; default_val|opt2|opt3" */
        const char *semi = strchr(v->value, ';');
        if (!semi) continue;
        const char *start = semi + 1;
        while (*start == ' ') start++;
        const char *pipe = strchr(start, '|');
        size_t len = pipe ? (size_t)(pipe - start) : strlen(start);
        if (len >= 95u) len = 95u;
        char def_val[96];
        memcpy(def_val, start, len);
        def_val[len] = '\0';
        upsert_option(h, v->key, def_val, false);
    }
}

void px_libretro_convert_pixels(
    int pixel_format,
    const void *src,
    uint32_t width,
    uint32_t height,
    size_t pitch,
    uint32_t *dst_bgra
) {
    if (!src || !dst_bgra || width == 0 || height == 0) return;
    const uint8_t *src_bytes = (const uint8_t *)src;

    for (uint32_t y = 0; y < height; ++y) {
        uint32_t *dst_row = &dst_bgra[(size_t)y * width];
        if (pixel_format == RETRO_PIXEL_FORMAT_XRGB8888) {
            const uint32_t *row = (const uint32_t *)(src_bytes + (size_t)y * pitch);
            for (uint32_t x = 0; x < width; ++x) {
                dst_row[x] = row[x] | 0xFF000000u;
            }
        } else if (pixel_format == RETRO_PIXEL_FORMAT_RGB565) {
            const uint16_t *row = (const uint16_t *)(src_bytes + (size_t)y * pitch);
            for (uint32_t x = 0; x < width; ++x) {
                uint16_t p = row[x];
                uint32_t r5 = (p >> 11) & 0x1Fu;
                uint32_t g6 = (p >> 5) & 0x3Fu;
                uint32_t b5 = p & 0x1Fu;
                uint32_t r = (r5 << 3) | (r5 >> 2);
                uint32_t g = (g6 << 2) | (g6 >> 4);
                uint32_t b = (b5 << 3) | (b5 >> 2);
                dst_row[x] = 0xFF000000u | (r << 16) | (g << 8) | b;
            }
        } else { /* 0RGB1555 */
            const uint16_t *row = (const uint16_t *)(src_bytes + (size_t)y * pitch);
            for (uint32_t x = 0; x < width; ++x) {
                uint16_t p = row[x];
                uint32_t r5 = (p >> 10) & 0x1Fu;
                uint32_t g5 = (p >> 5) & 0x1Fu;
                uint32_t b5 = p & 0x1Fu;
                uint32_t r = (r5 << 3) | (r5 >> 2);
                uint32_t g = (g5 << 3) | (g5 >> 2);
                uint32_t b = (b5 << 3) | (b5 >> 2);
                dst_row[x] = 0xFF000000u | (r << 16) | (g << 8) | b;
            }
        }
    }
}

static bool cb_environment(unsigned cmd, void *data) {
    px_libretro_host_t *h = g_active_host;
    if (!h) return false;

    switch (cmd) {
    case 13u: /* RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE */
    case 58u: /* RETRO_ENVIRONMENT_SET_DISK_CONTROL_EXT_INTERFACE */
        if (!data) return false;
        memcpy(&h->discs, data, sizeof(h->discs));
        return true;
    case RETRO_ENVIRONMENT_SET_ROTATION:
        if (data) h->info.rotation = *(const unsigned *)data;
        return true;
    case RETRO_ENVIRONMENT_GET_OVERSCAN:
        if (data) *(bool *)data = false;
        return true;
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
        if (data) *(bool *)data = true;
        return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
    case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
    case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
        return true;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIR:
        if (data) *(const char **)data = h->system_dir;
        return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        if (data) *(const char **)data = h->save_dir;
        return true;
    case RETRO_ENVIRONMENT_GET_LIBRETRO_PATH:
        if (data) *(const char **)data = h->core_path;
        return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        if (data) {
            int fmt = *(const int *)data;
            if (fmt == RETRO_PIXEL_FORMAT_0RGB1555 ||
                fmt == RETRO_PIXEL_FORMAT_XRGB8888 ||
                fmt == RETRO_PIXEL_FORMAT_RGB565) {
                h->pixel_format = fmt;
                return true;
            }
        }
        return false;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
        if (data) register_default_variables(h, (const retro_variable_t *)data);
        return true;
    case RETRO_ENVIRONMENT_GET_INPUT_MAX_USERS:
        if (!data) return false;
        *(unsigned *)data = 4;
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE:
        if (data) {
            retro_variable_t *v = (retro_variable_t *)data;
            v->value = find_option(h, v->key);
            return v->value != NULL;
        }
        return false;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        if (data) {
            *(bool *)data = h->options_dirty;
            h->options_dirty = false;
        }
        return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
        if (data) *(unsigned *)data = 0u; /* Request standard v0 SET_VARIABLES */
        return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        if (data) ((retro_log_callback_t *)data)->log = px_retro_log_stub;
        return true;
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
        if (data) *(int *)data = 0x03; /* Both video and audio enabled */
        return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
        return true;
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING:
        if (data) *(bool *)data = h->fast_forwarding;
        return true;
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
        if (data) {
            const retro_game_geometry_t *g = (const retro_game_geometry_t *)data;
            if (g->base_width > 0) h->info.video_width = g->base_width;
            if (g->base_height > 0) h->info.video_height = g->base_height;
            if (g->aspect_ratio > 0.0f) h->info.aspect_ratio = (double)g->aspect_ratio;
        }
        return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO:
        if (data) {
            const retro_system_av_info_t *av = (const retro_system_av_info_t *)data;
            h->info.video_width = av->geometry.base_width;
            h->info.video_height = av->geometry.base_height;
            if (av->geometry.aspect_ratio > 0.0f) h->info.aspect_ratio = (double)av->geometry.aspect_ratio;
            if (av->timing.fps > 0.0) h->info.fps = av->timing.fps;
            if (av->timing.sample_rate > 0.0) h->info.sample_rate = av->timing.sample_rate;
        }
        return true;
    default:
        return false;
    }
}

static void present_frame(px_libretro_host_t *h, int format, const void *data,
                          unsigned width, unsigned height, size_t pitch) {
    size_t needed = (size_t)width * height;
    if (needed > h->fb_capacity_pixels) {
        uint32_t *nb = (uint32_t *)realloc(h->framebuffer, needed * sizeof(uint32_t));
        if (!nb) return;
        h->framebuffer = nb;
        h->fb_capacity_pixels = needed;
    }
    h->fb_width = width;
    h->fb_height = height;
    px_libretro_convert_pixels(format, data, width, height, pitch, h->framebuffer);
}

static void cb_video_refresh(const void *data, unsigned width, unsigned height, size_t pitch) {
    px_libretro_host_t *h = g_active_host;
    if (!h || !data || !width || !height || width > SIZE_MAX / sizeof(uint32_t) / height) return;
    size_t row = (size_t)width * (h->pixel_format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2);
    if (pitch < row || pitch > SIZE_MAX / height) return;
    h->pending_width = 0;

    if (h->defer_video) {
        /* A core may reuse its buffer immediately, and finish a batch with duplicate frames. */
        size_t bytes = row * height;
        if (bytes > h->pending_capacity) {
            uint8_t *storage = realloc(h->pending_pixels, bytes);
            if (storage) {
                h->pending_pixels = storage;
                h->pending_capacity = bytes;
            }
        }
        if (h->pending_capacity >= bytes) {
            if (row == pitch) {
                memcpy(h->pending_pixels, data, bytes);
            } else {
                for (unsigned y = 0; y < height; ++y)
                    memcpy(h->pending_pixels + y * row, (const uint8_t *)data + y * pitch, row);
            }
            h->pending_width = width;
            h->pending_height = height;
            h->pending_pitch = row;
            h->pending_format = h->pixel_format;
            return;
        }
    }
    present_frame(h, h->pixel_format, data, width, height, pitch);
}

static void cb_audio_sample(int16_t left, int16_t right) {
    px_libretro_host_t *h = g_active_host;
    if (!h || !h->active_audio_ring) return;
    int16_t pair[2] = { left, right };
    px_ring_write(h->active_audio_ring, pair, 1);
}

static size_t cb_audio_sample_batch(const int16_t *data, size_t frames) {
    px_libretro_host_t *h = g_active_host;
    if (!h || !h->active_audio_ring || !data || frames == 0) return frames;
    px_ring_write(h->active_audio_ring, data, frames);
    return frames;
}

static void cb_input_poll(void) {
    /* Inputs are pushed proactively before each step_frame */
}

static uint16_t build_retro_joypad_mask(uint32_t m) {
    uint16_t r = 0;
    if (m & PX_BTN_B)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_B);
    if (m & PX_BTN_Y)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_Y);
    if (m & PX_BTN_SELECT) r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_SELECT);
    if (m & PX_BTN_START)  r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_START);
    if (m & PX_BTN_UP)     r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_UP);
    if (m & PX_BTN_DOWN)   r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_DOWN);
    if (m & PX_BTN_LEFT)   r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_LEFT);
    if (m & PX_BTN_RIGHT)  r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_RIGHT);
    if (m & PX_BTN_A)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_A);
    if (m & PX_BTN_X)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_X);
    if (m & PX_BTN_L)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_L);
    if (m & PX_BTN_R)      r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_R);
    if (m & PX_BTN_L2)     r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_L2);
    if (m & PX_BTN_R2)     r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_R2);
    if (m & PX_BTN_L3)     r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_L3);
    if (m & PX_BTN_R3)     r |= (uint16_t)(1u << RETRO_DEVICE_ID_JOYPAD_R3);
    return r;
}

static int16_t cb_input_state(unsigned port, unsigned device, unsigned index, unsigned id) {
    px_libretro_host_t *h = g_active_host;
    if (!h) return 0;

    unsigned base_dev = device & 0xFFu;

    /* Touchscreen / Pointer input (Nintendo DS bottom screen) */
    if (base_dev == RETRO_DEVICE_POINTER) {
        if (port != 0u || index != 0u) return 0;
        switch (id) {
        case RETRO_DEVICE_ID_POINTER_X:       return h->pointer_x;
        case RETRO_DEVICE_ID_POINTER_Y:       return h->pointer_y;
        case RETRO_DEVICE_ID_POINTER_PRESSED: return h->pointer_pressed ? 1 : 0;
        case RETRO_DEVICE_ID_POINTER_COUNT:   return h->pointer_pressed ? 1 : 0;
        default: return 0;
        }
    }

    if (port >= 4u) return 0;

    /* Continuous Dual Analog Sticks (N64 3D thumbstick + C-buttons, PS1 DualShock) */
    if (base_dev == RETRO_DEVICE_ANALOG) {
        if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT) {
            return (id == RETRO_DEVICE_ID_ANALOG_X) ? h->analog_lx[port]
                 : (id == RETRO_DEVICE_ID_ANALOG_Y) ? h->analog_ly[port] : 0;
        }
        if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT) {
            int16_t rx = h->analog_rx[port];
            int16_t ry = h->analog_ry[port];
            uint32_t m = h->buttons[port];
            if (rx == 0) {
                if (m & PX_BTN_C_LEFT)  rx = -32767;
                if (m & PX_BTN_C_RIGHT) rx =  32767;
            }
            if (ry == 0) {
                if (m & PX_BTN_C_UP)    ry = -32767;
                if (m & PX_BTN_C_DOWN)  ry =  32767;
            }
            return (id == RETRO_DEVICE_ID_ANALOG_X) ? rx
                 : (id == RETRO_DEVICE_ID_ANALOG_Y) ? ry : 0;
        }
        return 0;
    }

    if (base_dev != RETRO_DEVICE_JOYPAD || index != 0u) return 0;

    uint16_t mask = build_retro_joypad_mask(h->buttons[port]);
    if (id == RETRO_DEVICE_ID_JOYPAD_MASK) {
        return (int16_t)mask;
    }
    if (id < 16u) {
        return (mask & (1u << id)) ? 1 : 0;
    }
    return 0;
}

static bool load_sym(void *handle, const char *name, void *out_fn_ptr) {
    void *sym = dlsym(handle, name);
    if (!sym) return false;
    memcpy(out_fn_ptr, &sym, sizeof(void *));
    return true;
}

px_libretro_host_t *px_libretro_create(const char *system_dir, const char *save_dir) {
    px_libretro_host_t *h = (px_libretro_host_t *)calloc(1, sizeof(px_libretro_host_t));
    if (!h) return NULL;
    if (system_dir) snprintf(h->system_dir, sizeof(h->system_dir), "%s", system_dir);
    if (save_dir)   snprintf(h->save_dir, sizeof(h->save_dir), "%s", save_dir);
    h->pixel_format = RETRO_PIXEL_FORMAT_0RGB1555;
    h->info.fps = 60.0;
    h->info.sample_rate = 44100.0;
    return h;
}

void px_libretro_destroy(px_libretro_host_t *host) {
    if (!host) return;
    px_libretro_unload_game(host);
    if (host->core_initialized && host->fn_deinit) {
        g_active_host = host;
        host->fn_deinit();
        g_active_host = NULL;
        host->core_initialized = false;
    }
    if (host->dl_handle) {
        dlclose(host->dl_handle);
        host->dl_handle = NULL;
    }
    free(host->pending_pixels);
    free(host->framebuffer);
    free(host);
}

bool px_libretro_load_core(px_libretro_host_t *host, const char *dylib_path, char *err_buf, size_t err_size) {
    if (!host || !dylib_path || dylib_path[0] == '\0') {
        if (err_buf && err_size > 0) snprintf(err_buf, err_size, "Empty core library path.");
        return false;
    }

    void *handle = dlopen(dylib_path, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        if (err_buf && err_size > 0) {
            const char *msg = dlerror();
            snprintf(err_buf, err_size, "%s", msg ? msg : "dlopen failed");
        }
        return false;
    }

    bool ok =
        load_sym(handle, "retro_init", &host->fn_init) &&
        load_sym(handle, "retro_deinit", &host->fn_deinit) &&
        load_sym(handle, "retro_api_version", &host->fn_api_version) &&
        load_sym(handle, "retro_get_system_info", &host->fn_get_system_info) &&
        load_sym(handle, "retro_get_system_av_info", &host->fn_get_system_av_info) &&
        load_sym(handle, "retro_set_environment", &host->fn_set_environment) &&
        load_sym(handle, "retro_set_video_refresh", &host->fn_set_video_refresh) &&
        load_sym(handle, "retro_set_audio_sample", &host->fn_set_audio_sample) &&
        load_sym(handle, "retro_set_audio_sample_batch", &host->fn_set_audio_sample_batch) &&
        load_sym(handle, "retro_set_input_poll", &host->fn_set_input_poll) &&
        load_sym(handle, "retro_set_input_state", &host->fn_set_input_state) &&
        load_sym(handle, "retro_reset", &host->fn_reset) &&
        load_sym(handle, "retro_run", &host->fn_run) &&
        load_sym(handle, "retro_serialize_size", &host->fn_serialize_size) &&
        load_sym(handle, "retro_serialize", &host->fn_serialize) &&
        load_sym(handle, "retro_unserialize", &host->fn_unserialize) &&
        load_sym(handle, "retro_load_game", &host->fn_load_game) &&
        load_sym(handle, "retro_unload_game", &host->fn_unload_game) &&
        load_sym(handle, "retro_get_memory_data", &host->fn_get_memory_data) &&
        load_sym(handle, "retro_get_memory_size", &host->fn_get_memory_size);

    /* Optional symbols */
    (void)load_sym(handle, "retro_set_controller_port_device", &host->fn_set_controller_device);
    (void)load_sym(handle, "retro_cheat_reset", &host->fn_cheat_reset);
    (void)load_sym(handle, "retro_cheat_set", &host->fn_cheat_set);

    if (!ok) {
        if (err_buf && err_size > 0) snprintf(err_buf, err_size, "Missing required core ABI symbols.");
        dlclose(handle);
        return false;
    }

    if (host->fn_api_version() != RETRO_API_VERSION) {
        if (err_buf && err_size > 0) snprintf(err_buf, err_size, "Incompatible core API version.");
        dlclose(handle);
        return false;
    }

    host->dl_handle = handle;
    snprintf(host->core_path, sizeof(host->core_path), "%s", dylib_path);
    g_active_host = host;

    retro_system_info_t sys_info;
    memset(&sys_info, 0, sizeof(sys_info));
    host->fn_get_system_info(&sys_info);
    if (sys_info.library_name)     snprintf(host->info.library_name, sizeof(host->info.library_name), "%s", sys_info.library_name);
    if (sys_info.library_version)  snprintf(host->info.library_version, sizeof(host->info.library_version), "%s", sys_info.library_version);
    if (sys_info.valid_extensions) snprintf(host->info.valid_extensions, sizeof(host->info.valid_extensions), "%s", sys_info.valid_extensions);
    host->info.need_fullpath = sys_info.need_fullpath;

    host->fn_set_environment(cb_environment);
    host->fn_set_video_refresh(cb_video_refresh);
    host->fn_set_audio_sample(cb_audio_sample);
    host->fn_set_audio_sample_batch(cb_audio_sample_batch);
    host->fn_set_input_poll(cb_input_poll);
    host->fn_set_input_state(cb_input_state);
    host->fn_init();
    host->core_initialized = true;
    g_active_host = NULL;
    return true;
}

void px_libretro_set_option(px_libretro_host_t *host, const char *key, const char *value) {
    upsert_option(host, key, value, true);
}

unsigned px_libretro_disc_info(px_libretro_host_t *host, unsigned *current_index) {
    if (current_index) *current_index = 0;
    if (!host || !host->game_loaded || !host->discs.count || !host->discs.index) return 0;
    g_active_host = host;
    unsigned count = host->discs.count();
    if (current_index) *current_index = host->discs.index();
    g_active_host = NULL;
    return count;
}

bool px_libretro_select_disc(px_libretro_host_t *host, unsigned index) {
    unsigned previous;
    if (index >= px_libretro_disc_info(host, &previous)) return false;
    px_disc_callbacks_t *d = &host->discs;
    if (!d->set_ejected || !d->is_ejected || !d->select) return false;
    g_active_host = host;
    bool was_open = d->is_ejected();
    bool ok = previous == index && !was_open;
    if (!ok && (was_open || d->set_ejected(true))) {
        ok = d->select(index) && d->set_ejected(false);
        if (!ok) {
            d->select(previous);
            d->set_ejected(was_open);
        }
    }
    g_active_host = NULL;
    return ok;
}

void px_libretro_set_controller_device(px_libretro_host_t *host, unsigned port, unsigned device) {
    if (!host || !host->core_initialized || !host->fn_set_controller_device) return;
    g_active_host = host;
    host->fn_set_controller_device(port, device);
    g_active_host = NULL;
}

void px_libretro_set_fast_forward(px_libretro_host_t *host, bool fast_forward) {
    if (host) host->fast_forwarding = fast_forward;
}

void px_libretro_cheat_reset(px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_cheat_reset) return;
    g_active_host = host;
    host->fn_cheat_reset();
    g_active_host = NULL;
}

void px_libretro_cheat_set(px_libretro_host_t *host, unsigned index, bool enabled, const char *code) {
    if (!host || !host->game_loaded || !host->fn_cheat_set || !code) return;
    g_active_host = host;
    host->fn_cheat_set(index, enabled, code);
    g_active_host = NULL;
}

bool px_libretro_load_game(px_libretro_host_t *host, const char *rom_path, const uint8_t *data, size_t size) {
    if (!host || !host->core_initialized || !host->fn_load_game) return false;
    px_libretro_unload_game(host);

    retro_game_info_t gi;
    memset(&gi, 0, sizeof(gi));
    gi.path = rom_path;
    gi.data = host->info.need_fullpath ? NULL : data;
    gi.size = host->info.need_fullpath ? 0 : size;

    g_active_host = host;
    bool loaded = host->fn_load_game(&gi);
    if (loaded) {
        host->game_loaded = true;
        retro_system_av_info_t av;
        memset(&av, 0, sizeof(av));
        host->fn_get_system_av_info(&av);
        host->info.video_width = av.geometry.base_width;
        host->info.video_height = av.geometry.base_height;
        host->info.fps = av.timing.fps > 0.0 ? av.timing.fps : 60.0;
        host->info.sample_rate = av.timing.sample_rate > 0.0 ? av.timing.sample_rate : 44100.0;
        host->info.aspect_ratio = av.geometry.aspect_ratio > 0.0f
            ? (double)av.geometry.aspect_ratio
            : (av.geometry.base_height > 0 ? (double)av.geometry.base_width / (double)av.geometry.base_height : 4.0 / 3.0);
    }
    g_active_host = NULL;
    return loaded;
}

void px_libretro_unload_game(px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_unload_game) return;
    g_active_host = host;
    host->fn_unload_game();
    g_active_host = NULL;
    host->game_loaded = false;
}

void px_libretro_reset(px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_reset) return;
    g_active_host = host;
    host->fn_reset();
    g_active_host = NULL;
}

void px_libretro_set_buttons(px_libretro_host_t *host, int player, uint32_t button_mask) {
    if (!host || player < 0 || player >= 4) return;
    host->buttons[player] = button_mask;
}

void px_libretro_set_analog(px_libretro_host_t *host, int player, int16_t lx, int16_t ly, int16_t rx, int16_t ry) {
    if (!host || player < 0 || player >= 4) return;
    host->analog_lx[player] = lx;
    host->analog_ly[player] = ly;
    host->analog_rx[player] = rx;
    host->analog_ry[player] = ry;
}

void px_libretro_set_pointer(px_libretro_host_t *host, int16_t x, int16_t y, bool pressed) {
    if (!host) return;
    host->pointer_x = x;
    host->pointer_y = y;
    host->pointer_pressed = pressed;
}

void px_libretro_step_frame(px_libretro_host_t *host, px_ring_buffer_t *audio_ring) {
    px_libretro_step_frames(host, 1, audio_ring);
}

void px_libretro_step_frames(px_libretro_host_t *host, unsigned count, px_ring_buffer_t *audio_ring) {
    if (!host || !host->game_loaded || !host->fn_run || !count) return;
    g_active_host = host;
    for (unsigned i = 0; i < count; ++i) {
        host->defer_video = i != count - 1;
        host->active_audio_ring = host->defer_video ? NULL : audio_ring;
        host->fn_run();
    }
    if (host->pending_width) {
        present_frame(host, host->pending_format, host->pending_pixels, host->pending_width,
                      host->pending_height, host->pending_pitch);
        host->pending_width = 0;
    }
    g_active_host = NULL;
    host->active_audio_ring = NULL;
}

const uint32_t *px_libretro_framebuffer(const px_libretro_host_t *host, uint32_t *out_width, uint32_t *out_height) {
    if (!host) return NULL;
    if (out_width) *out_width = host->fb_width;
    if (out_height) *out_height = host->fb_height;
    return host->framebuffer;
}

void px_libretro_get_info(const px_libretro_host_t *host, px_libretro_info_t *out_info) {
    if (!host || !out_info) return;
    *out_info = host->info;
}

const uint8_t *px_libretro_sram_data(const px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_get_memory_data) return NULL;
    return (const uint8_t *)host->fn_get_memory_data(RETRO_MEMORY_SAVE_RAM);
}

size_t px_libretro_sram_size(const px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_get_memory_size) return 0;
    return host->fn_get_memory_size(RETRO_MEMORY_SAVE_RAM);
}

bool px_libretro_load_sram(px_libretro_host_t *host, const uint8_t *data, size_t size) {
    if (!host || !host->game_loaded || !data || size == 0) return false;
    void *dst = host->fn_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    size_t cap = host->fn_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    if (!dst || cap == 0) return false;
    size_t n = size < cap ? size : cap;
    memcpy(dst, data, n);
    return true;
}

size_t px_libretro_state_size(const px_libretro_host_t *host) {
    if (!host || !host->game_loaded || !host->fn_serialize_size) return 0;
    return host->fn_serialize_size();
}

bool px_libretro_save_state(const px_libretro_host_t *host, uint8_t *out_buf, size_t buf_size) {
    if (!host || !host->game_loaded || !out_buf || !host->fn_serialize) return false;
    return host->fn_serialize(out_buf, buf_size);
}

bool px_libretro_load_state(px_libretro_host_t *host, const uint8_t *in_buf, size_t buf_size) {
    if (!host || !host->game_loaded || !in_buf || !host->fn_unserialize) return false;
    return host->fn_unserialize(in_buf, buf_size);
}
