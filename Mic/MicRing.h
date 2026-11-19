#pragma once

#include <stdatomic.h>
#include <stdint.h>

// Shared by the HAL plug-in (inside coreaudiod) and the capture feeder.
// Capacity is a power of two so the plug-in can mask instead of divide.

#define LAZYCLICK_MIC_SHM_NAME "/lazyclick-mic"
#define LAZYCLICK_MIC_MAGIC 0x4C434D31u
#define LAZYCLICK_MIC_VERSION 1u
#define LAZYCLICK_MIC_RATE 48000u
#define LAZYCLICK_MIC_CAPACITY 65536u
#define LAZYCLICK_MIC_NAME "LazyClick Mic"
#define LAZYCLICK_MIC_UID "LazyClickMic_UID"

typedef struct LazyClickMicRing {
    uint32_t magic;
    uint32_t capacity;
    uint32_t sampleRate;
    uint32_t version;
    _Atomic uint64_t writeIndex;
    _Atomic uint64_t latestHostTime;
    float samples[LAZYCLICK_MIC_CAPACITY];
} LazyClickMicRing;
