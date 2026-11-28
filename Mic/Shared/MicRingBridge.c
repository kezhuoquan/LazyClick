#include "MicRingBridge.h"
#include "../MicRing.h"

#include <fcntl.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

void *LCMicRingOpen(void) {
    int fd = shm_open(LAZYCLICK_MIC_SHM_NAME, O_CREAT | O_RDWR, 0600);
    if (fd < 0) {
        perror("shm_open");
        return NULL;
    }
    LCMicRingProtect(fd);
    struct stat info;
    if (fstat(fd, &info) != 0) {
        close(fd);
        return NULL;
    }
    if ((size_t)info.st_size < sizeof(LazyClickMicRing) && ftruncate(fd, sizeof(LazyClickMicRing)) != 0) {
        perror("ftruncate");
        close(fd);
        return NULL;
    }
    void *mapped = mmap(NULL, sizeof(LazyClickMicRing), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (mapped == MAP_FAILED) return NULL;
    LazyClickMicRing *ring = mapped;
    if (ring->magic != LAZYCLICK_MIC_MAGIC || ring->version != LAZYCLICK_MIC_VERSION) {
        memset(ring, 0, sizeof(*ring));
        ring->capacity = LAZYCLICK_MIC_CAPACITY;
        ring->sampleRate = LAZYCLICK_MIC_RATE;
        ring->version = LAZYCLICK_MIC_VERSION;
        ring->magic = LAZYCLICK_MIC_MAGIC;
    }
    return ring;
}

void LCMicRingWriteSamples(void *mapped, const float *samples, uint32_t count) {
    LazyClickMicRing *ring = mapped;
    uint64_t index = atomic_load_explicit(&ring->writeIndex, memory_order_relaxed);
    for (uint32_t i = 0; i < count; i++) {
        ring->samples[(index + i) & (LAZYCLICK_MIC_CAPACITY - 1)] = samples[i];
    }
    atomic_store_explicit(&ring->writeIndex, index + count, memory_order_release);
    atomic_store_explicit(&ring->latestHostTime, mach_absolute_time(), memory_order_release);
}
