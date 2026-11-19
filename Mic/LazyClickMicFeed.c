#include "MicRing.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <mach/mach_time.h>

// Tails bluetoothd's HCI file trace and writes decoded remote voice into the
// shared ring. --tone writes a paced sine so the device can be checked
// without a remote. PacketLogger live capture is not used: this macOS rejects
// it with "Bluetooth Profile Required".

static const char *kTracePath = "/var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg";

typedef struct OpusDecoder OpusDecoder;
typedef OpusDecoder *(*OpusCreate)(int, int, int *);
typedef int (*OpusDecode)(OpusDecoder *, const unsigned char *, int, short *, int, int);

static OpusDecoder *gDecoder = NULL;
static OpusDecode gDecode = NULL;

static LazyClickMicRing *openRing(void) {
    int fd = shm_open(LAZYCLICK_MIC_SHM_NAME, O_CREAT | O_RDWR, 0666);
    if (fd < 0) {
        perror("shm_open");
        return NULL;
    }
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

static void writeSamples(LazyClickMicRing *ring, const float *samples, uint32_t count) {
    uint64_t index = atomic_load_explicit(&ring->writeIndex, memory_order_relaxed);
    for (uint32_t i = 0; i < count; i++) {
        ring->samples[(index + i) & (LAZYCLICK_MIC_CAPACITY - 1)] = samples[i];
    }
    atomic_store_explicit(&ring->writeIndex, index + count, memory_order_release);
    atomic_store_explicit(&ring->latestHostTime, mach_absolute_time(), memory_order_release);
}

static int runTone(double seconds) {
    LazyClickMicRing *ring = openRing();
    if (ring == NULL) return 1;
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    double ticksPerSecond = 1e9 * ((double)info.denom / (double)info.numer);
    const uint32_t chunk = 480;
    uint64_t produced = 0;
    uint64_t target = (uint64_t)(seconds * LAZYCLICK_MIC_RATE);
    uint64_t start = mach_absolute_time();
    while (produced < target) {
        float block[480];
        for (uint32_t i = 0; i < chunk; i++) {
            double t = (double)(produced + i) / LAZYCLICK_MIC_RATE;
            block[i] = (float)(0.2 * sin(2.0 * M_PI * 440.0 * t));
        }
        writeSamples(ring, block, chunk);
        produced += chunk;
        uint64_t due = start + (uint64_t)((produced / (double)LAZYCLICK_MIC_RATE) * ticksPerSecond);
        uint64_t now = mach_absolute_time();
        if (due > now) {
            usleep((useconds_t)((due - now) * info.numer / info.denom / 1000));
        }
    }
    fprintf(stderr, "tone seconds=%.2f\n", seconds);
    return 0;
}

static int openOpus(void) {
    const char *paths[] = {
        "/opt/homebrew/lib/libopus.dylib",
        "/usr/local/lib/libopus.dylib",
        NULL
    };
    void *handle = NULL;
    for (int i = 0; paths[i] != NULL && handle == NULL; i++) handle = dlopen(paths[i], RTLD_NOW);
    if (handle == NULL) {
        fprintf(stderr, "找不到 libopus\n");
        return 0;
    }
    OpusCreate create = (OpusCreate)dlsym(handle, "opus_decoder_create");
    gDecode = (OpusDecode)dlsym(handle, "opus_decode");
    if (create == NULL || gDecode == NULL) return 0;
    int error = 0;
    gDecoder = create(48000, 1, &error);
    return gDecoder != NULL && error == 0;
}

static int voiceStart(const uint8_t *bytes, size_t count) {
    if (count < 5) return -1;
    for (size_t i = 0; i + 5 <= count; i++) {
        if (bytes[i] == 0x04 && bytes[i + 1] == 0x00 && bytes[i + 2] == 0x1B
            && (bytes[i + 3] == 0x35 || bytes[i + 3] == 0x36) && bytes[i + 4] == 0x00) {
            return (int)i;
        }
    }
    return -1;
}

static uint8_t gLastPacket[200];
static size_t gLastLength = 0;
static uint64_t gFrames = 0;

#define FRAME_QUEUE 256

static float gQueued[FRAME_QUEUE][960];
static int gQueuedCount[FRAME_QUEUE];
static uint32_t gQueueWrite = 0;
static uint32_t gQueueRead = 0;
static uint64_t gNextPace = 0;
static double gTicksPerSecond = 0;

static void noteClock(void) {
    if (gTicksPerSecond != 0) return;
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    gTicksPerSecond = 1e9 * ((double)info.denom / (double)info.numer);
}

static void enqueueFrame(const float *samples, int count) {
    uint32_t next = (gQueueWrite + 1) % FRAME_QUEUE;
    if (next == gQueueRead) gQueueRead = (gQueueRead + 1) % FRAME_QUEUE;
    memcpy(gQueued[gQueueWrite], samples, (size_t)count * sizeof(float));
    gQueuedCount[gQueueWrite] = count;
    gQueueWrite = next;
}

static void paceOnce(LazyClickMicRing *ring) {
    noteClock();
    uint64_t now = mach_absolute_time();
    if (gNextPace == 0) gNextPace = now;
    if (now + (uint64_t)(gTicksPerSecond * 0.001) < gNextPace) return;
    if (gQueueRead == gQueueWrite) {
        gNextPace = now;
        return;
    }
    int count = gQueuedCount[gQueueRead];
    writeSamples(ring, gQueued[gQueueRead], (uint32_t)count);
    gQueueRead = (gQueueRead + 1) % FRAME_QUEUE;
    gNextPace += (uint64_t)(gTicksPerSecond * ((double)count / LAZYCLICK_MIC_RATE));
    if (gNextPace + (uint64_t)(gTicksPerSecond * 0.25) < now) gNextPace = now;
}

static void emitFrame(LazyClickMicRing *ring, const uint8_t *packet, size_t length) {
    (void)ring;
    if (gDecoder == NULL || length == 0 || length > 200) return;
    if (length == gLastLength && memcmp(packet, gLastPacket, length) == 0) return;
    memcpy(gLastPacket, packet, length);
    gLastLength = length;
    short pcm[960];
    int count = gDecode(gDecoder, packet, (int)length, pcm, 960, 0);
    if (count <= 0) return;
    float samples[960];
    for (int i = 0; i < count; i++) samples[i] = pcm[i] / 32768.0f;
    enqueueFrame(samples, count);
    gFrames += 1;
    if (gFrames == 1 || gFrames % 50 == 0) {
        fprintf(stderr, "voice frames=%llu\n", (unsigned long long)gFrames);
        fflush(stderr);
    }
}

static void ingestACL(LazyClickMicRing *ring, const uint8_t *bytes, size_t count);

static uint8_t gAssembly[512];
static size_t gAssemblyLength = 0;
static int gAwaitingContinuation = 0;

static void resetAssembly(void) {
    gAssemblyLength = 0;
    gAwaitingContinuation = 0;
}

static int frameFits(const uint8_t *bytes, size_t count) {
    int start = voiceStart(bytes, count);
    if (start < 0) return 0;
    size_t value = (size_t)start + 5;
    if (value + 5 > count) return 0;
    size_t length = bytes[value + 4];
    return length > 0 && length <= 200 && value + 5 + length <= count && bytes[value + 5] == 0xB8;
}

static void takeACL(LazyClickMicRing *ring, const uint8_t *packet, size_t count) {
    if (count < 5) return;
    uint16_t handleField = (uint16_t)(packet[1] | (packet[2] << 8));
    size_t dataLength = (size_t)(packet[3] | (packet[4] << 8));
    unsigned boundary = (handleField >> 12) & 0x3;
    if (dataLength > count - 5) dataLength = count - 5;
    const uint8_t *data = packet + 5;
    if (boundary == 1 && gAwaitingContinuation) {
        if (gAssemblyLength + dataLength < sizeof(gAssembly)) {
            memcpy(gAssembly + gAssemblyLength, data, dataLength);
            gAssemblyLength += dataLength;
        }
        if (frameFits(gAssembly, gAssemblyLength)) ingestACL(ring, gAssembly, gAssemblyLength);
        gAwaitingContinuation = 0;
        return;
    }
    if (dataLength >= sizeof(gAssembly)) return;
    memcpy(gAssembly, data, dataLength);
    gAssemblyLength = dataLength;
    if (frameFits(gAssembly, gAssemblyLength)) {
        ingestACL(ring, gAssembly, gAssemblyLength);
        gAwaitingContinuation = 0;
        return;
    }
    gAwaitingContinuation = boundary == 2;
}

static void ingestACL(LazyClickMicRing *ring, const uint8_t *bytes, size_t count) {
    int start = voiceStart(bytes, count);
    if (start < 0) return;
    size_t value = (size_t)start + 5;
    if (value + 5 > count) return;
    size_t length = bytes[value + 4];
    if (length == 0 || length > 200 || value + 5 + length > count) return;
    if (bytes[value + 5] != 0xB8) return;
    emitFrame(ring, bytes + value + 5, length);
}

static uint32_t readBE32(const uint8_t *bytes) {
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) | ((uint32_t)bytes[2] << 8) | bytes[3];
}

static int hidTraceEnabled(void) {
    FILE *pipe = popen("/usr/bin/defaults read /Library/Preferences/com.apple.MobileBluetooth.debug HCITraces 2>/dev/null", "r");
    if (pipe == NULL) return 0;
    char buffer[1024];
    size_t count = fread(buffer, 1, sizeof(buffer) - 1, pipe);
    buffer[count] = 0;
    pclose(pipe);
    return strstr(buffer, "HIDTrace") != NULL;
}

static void ensureTraces(void) {
    struct stat first, second;
    if (hidTraceEnabled() && stat(kTracePath, &first) == 0) {
        usleep(400000);
        if (stat(kTracePath, &second) == 0 && (second.st_size > first.st_size || second.st_mtime != first.st_mtime)) {
            fprintf(stderr, "hci trace already live\n");
            return;
        }
    }
    fprintf(stderr, "enabling hci file trace; bluetooth will drop briefly\n");
    int status = system("/usr/bin/defaults write /Library/Preferences/com.apple.MobileBluetooth.debug HCITraces -dict StackDebugEnabled -bool true HCILiveTraces -bool true HCIFileTraces -bool true RawAudioTrace -bool true HIDTrace -bool true HCISkipAuth -bool true enableHIDLogging -bool true && /usr/bin/killall bluetoothd");
    fprintf(stderr, "enable status=%d\n", status);
    for (int i = 0; i < 30; i++) {
        if (stat(kTracePath, &first) == 0) return;
        usleep(500000);
    }
    fprintf(stderr, "hci trace file did not appear\n");
}

static int runFeed(void) {
    if (!openOpus()) return 1;
    LazyClickMicRing *ring = openRing();
    if (ring == NULL) return 1;
    ensureTraces();
    int fd = -1;
    ino_t inode = 0;
    off_t offset = 0;
    uint8_t pending[65536];
    size_t pendingCount = 0;
    int primed = 0;
    fprintf(stderr, "feeding %s\n", kTracePath);
    fflush(stderr);
    for (;;) {
        paceOnce(ring);
        struct stat pathInfo;
        if (stat(kTracePath, &pathInfo) == 0 && (fd < 0 || pathInfo.st_ino != inode)) {
            int next = open(kTracePath, O_RDONLY);
            if (next >= 0) {
                if (fd >= 0) close(fd);
                fd = next;
                inode = pathInfo.st_ino;
                offset = pathInfo.st_size;
                pendingCount = 0;
                primed = 1;
                resetAssembly();
                char followed[1024] = {0};
                fcntl(next, F_GETPATH, followed);
                fprintf(stderr, "following %s size=%lld\n", followed[0] ? followed : kTracePath, (long long)pathInfo.st_size);
                fflush(stderr);
            }
        }
        if (fd < 0) {
            usleep(200000);
            continue;
        }
        struct stat info;
        if (fstat(fd, &info) != 0 || info.st_ino != inode || info.st_size < offset) {
            close(fd);
            fd = -1;
            continue;
        }
        if (info.st_size == offset && pendingCount < 13) {
            if (!primed) primed = 1;
            usleep(4000);
            continue;
        }
        uint8_t chunk[4096];
        ssize_t readCount = pread(fd, chunk, sizeof(chunk), offset);
        if (readCount < 0) {
            close(fd);
            fd = -1;
            continue;
        }
        if (readCount == 0) {
            if (!primed) primed = 1;
            usleep(4000);
            continue;
        }
        offset += readCount;
        if (pendingCount + (size_t)readCount > sizeof(pending)) {
            fprintf(stderr, "trace parser fell behind; resyncing\n");
            fflush(stderr);
            pendingCount = 0;
        }
        memcpy(pending + pendingCount, chunk, (size_t)readCount);
        pendingCount += (size_t)readCount;
        size_t cursor = 0;
        while (cursor + 12 <= pendingCount) {
            uint32_t length = readBE32(pending + cursor);
            if (length < 8 || length > 65535) {
                cursor += 1;
                continue;
            }
            size_t total = 4u + length;
            if (cursor + total > pendingCount) break;
            if (primed && length > 8) {
                uint8_t type = pending[cursor + 12];
                if (type == 0x03) takeACL(ring, pending + cursor + 12, length - 8);
            }
            cursor += total;
        }
        if (cursor > 0) {
            memmove(pending, pending + cursor, pendingCount - cursor);
            pendingCount -= cursor;
        }
        if (!primed && offset >= info.st_size) primed = 1;
    }
}

static int runFile(const char *path) {
    if (!openOpus()) return 1;
    LazyClickMicRing *ring = openRing();
    if (ring == NULL) return 1;
    FILE *file = fopen(path, "rb");
    if (file == NULL) {
        perror(path);
        return 1;
    }
    uint8_t pending[65536];
    size_t pendingCount = 0;
    for (;;) {
        size_t space = sizeof(pending) - pendingCount;
        if (space < 4096) {
            memmove(pending, pending + 2048, pendingCount - 2048);
            pendingCount -= 2048;
            space = sizeof(pending) - pendingCount;
        }
        size_t readCount = fread(pending + pendingCount, 1, space > 4096 ? 4096 : space, file);
        pendingCount += readCount;
        size_t cursor = 0;
        while (cursor + 12 <= pendingCount) {
            uint32_t length = readBE32(pending + cursor);
            if (length < 8 || length > 65535) {
                cursor += 1;
                continue;
            }
            size_t total = 4u + length;
            if (cursor + total > pendingCount) break;
            if (length > 8 && pending[cursor + 12] == 0x03) {
                takeACL(ring, pending + cursor + 12, length - 8);
            }
            cursor += total;
        }
        if (cursor > 0) {
            memmove(pending, pending + cursor, pendingCount - cursor);
            pendingCount -= cursor;
        }
        if (readCount == 0) break;
    }
    fclose(file);
    fprintf(stderr, "file frames=%llu\n", (unsigned long long)gFrames);
    return gFrames > 0 ? 0 : 2;
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--tone") == 0) {
        double seconds = argc >= 3 ? atof(argv[2]) : 3.0;
        if (seconds < 0.5) seconds = 0.5;
        return runTone(seconds);
    }
    if (argc >= 3 && strcmp(argv[1], "--file") == 0) return runFile(argv[2]);
    if (argc >= 3 && strcmp(argv[1], "--play") == 0) {
        int status = runFile(argv[2]);
        LazyClickMicRing *ring = openRing();
        if (ring == NULL) return 1;
        noteClock();
        uint64_t start = mach_absolute_time();
        fprintf(stderr, "playing\n");
        fflush(stderr);
        while (mach_absolute_time() - start < (uint64_t)(gTicksPerSecond * 4.0)) {
            paceOnce(ring);
            usleep(4000);
        }
        return status;
    }
    return runFeed();
}
