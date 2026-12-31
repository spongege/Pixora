#ifndef PIXORA_C_CORES_H
#define PIXORA_C_CORES_H

#include "px_ring_buffer.h"
#include "px_chip8.h"
#include "px_gb.h"
#include "px_nes.h"
#include "px_libretro_host.h"

/* Standard Pixora button bit positions (matches Swift RetroButton) */
enum {
    PX_BTN_UP     = (1u << 0),
    PX_BTN_DOWN   = (1u << 1),
    PX_BTN_LEFT   = (1u << 2),
    PX_BTN_RIGHT  = (1u << 3),
    PX_BTN_A      = (1u << 4),
    PX_BTN_B      = (1u << 5),
    PX_BTN_X      = (1u << 6),
    PX_BTN_Y      = (1u << 7),
    PX_BTN_L      = (1u << 8),
    PX_BTN_R      = (1u << 9),
    PX_BTN_START  = (1u << 10),
    PX_BTN_SELECT = (1u << 11)
};

#endif /* PIXORA_C_CORES_H */
