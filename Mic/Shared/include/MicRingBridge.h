#pragma once

#include <stdint.h>

// Keeps the C11 shared-memory layout and atomics identical to the HAL driver.
void *LCMicRingOpen(void);
void LCMicRingWriteSamples(void *ring, const float *samples, uint32_t count);
