#include "MicRing.h"

#include <CoreAudio/AudioServerPlugIn.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <mach/mach_time.h>

static int gFailures = 0;

static void expect(int condition, const char *message) {
    if (condition) return;
    fprintf(stderr, "FAIL %s\n", message);
    gFailures += 1;
}

static OSStatus hostPropertiesChanged(AudioServerPlugInHostRef host, AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses) {
    (void)host; (void)object; (void)count; (void)addresses;
    fprintf(stderr, "FAIL plug-in notified the host\n");
    gFailures += 1;
    return noErr;
}

static OSStatus hostCopy(AudioServerPlugInHostRef host, CFStringRef key, CFPropertyListRef *outData) {
    (void)host; (void)key; (void)outData;
    return -1;
}

static OSStatus hostWrite(AudioServerPlugInHostRef host, CFStringRef key, CFPropertyListRef data) {
    (void)host; (void)key; (void)data;
    return noErr;
}

static OSStatus hostDelete(AudioServerPlugInHostRef host, CFStringRef key) {
    (void)host; (void)key;
    return noErr;
}

static OSStatus hostChange(AudioServerPlugInHostRef host, AudioObjectID device, UInt64 action, void *info) {
    (void)host; (void)device; (void)action; (void)info;
    fprintf(stderr, "FAIL plug-in requested a configuration change\n");
    gFailures += 1;
    return noErr;
}

static AudioServerPlugInHostInterface gHost = {
    hostPropertiesChanged,
    hostCopy,
    hostWrite,
    hostDelete,
    hostChange
};

static void writePattern(void) {
    int fd = shm_open(LAZYCLICK_MIC_SHM_NAME, O_CREAT | O_RDWR, 0600);
    expect(fd >= 0, "shm_open");
    if (fd < 0) return;
    LCMicRingProtect(fd);
    ftruncate(fd, sizeof(LazyClickMicRing));
    LazyClickMicRing *ring = mmap(NULL, sizeof(LazyClickMicRing), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    expect(ring != MAP_FAILED, "mmap");
    if (ring == MAP_FAILED) return;
    memset(ring, 0, sizeof(*ring));
    ring->capacity = LAZYCLICK_MIC_CAPACITY;
    ring->sampleRate = LAZYCLICK_MIC_RATE;
    ring->version = LAZYCLICK_MIC_VERSION;
    ring->magic = LAZYCLICK_MIC_MAGIC;
    for (uint32_t i = 0; i < 4096; i++) ring->samples[i] = 0.25f;
    atomic_store_explicit(&ring->writeIndex, 4096, memory_order_release);
    atomic_store_explicit(&ring->latestHostTime, mach_absolute_time(), memory_order_release);
    munmap(ring, sizeof(*ring));
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: ContractTest LazyClickMic.driver\n");
        return 2;
    }
    writePattern();
    char binary[1024];
    snprintf(binary, sizeof(binary), "%s/Contents/MacOS/LazyClickMic", argv[1]);
    void *handle = dlopen(binary, RTLD_NOW);
    if (handle == NULL) {
        fprintf(stderr, "dlopen %s\n", dlerror());
        return 1;
    }
    typedef void *(*Factory)(CFAllocatorRef, CFUUIDRef);
    Factory factory = (Factory)dlsym(handle, "AudioServerPlugInDriverFactory");
    expect(factory != NULL, "factory symbol");
    AudioServerPlugInDriverRef driver = factory(NULL, kAudioServerPlugInTypeUUID);
    expect(driver != NULL, "factory");
    if (driver == NULL) return 1;
    AudioServerPlugInDriverInterface *interface = *driver;
    expect(interface->Initialize(driver, &gHost) == noErr, "initialize");

    AudioObjectPropertyAddress nameAddress = {
        kAudioObjectPropertyName,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    CFStringRef name = NULL;
    UInt32 size = sizeof(name);
    expect(interface->GetPropertyData(driver, 2, 0, &nameAddress, 0, NULL, sizeof(name), &size, &name) == noErr, "name");
    expect(name != NULL && CFStringCompare(name, CFSTR(LAZYCLICK_MIC_NAME), 0) == kCFCompareEqualTo, "name is LazyClick Mic");
    if (name != NULL) CFRelease(name);

    AudioObjectPropertyAddress outputStreams = {
        kAudioDevicePropertyStreams,
        kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    UInt32 outputSize = 99;
    expect(interface->GetPropertyDataSize(driver, 2, 0, &outputStreams, 0, NULL, &outputSize) == noErr, "output stream size");
    expect(outputSize == 0, "no output streams");

    writePattern();
    expect(interface->StartIO(driver, 2, 0) == noErr, "start");
    Float64 sampleTime = 0;
    UInt64 hostTime = 0;
    UInt64 seed = 0;
    expect(interface->GetZeroTimeStamp(driver, 2, 0, &sampleTime, &hostTime, &seed) == noErr, "zero");
    expect(seed == 1, "seed stays 1");
    expect(hostTime <= mach_absolute_time(), "timestamp is not in the future");

    Boolean willDo = false;
    Boolean inPlace = false;
    expect(interface->WillDoIOOperation(driver, 2, 0, kAudioServerPlugInIOOperationReadInput, &willDo, &inPlace) == noErr, "will do");
    expect(willDo && inPlace, "reads input in place");
    float buffer[128];
    AudioServerPlugInIOCycleInfo cycle = {0};
    cycle.mInputTime.mSampleTime = 100;
    cycle.mInputTime.mFlags = kAudioTimeStampSampleTimeValid;
    expect(interface->DoIOOperation(driver, 2, 3, 0, kAudioServerPlugInIOOperationReadInput, 128, &cycle, buffer, NULL) == noErr, "read");
    int nonzero = 0;
    for (int i = 0; i < 128; i++) if (fabsf(buffer[i] - 0.25f) < 0.001f) nonzero += 1;
    expect(nonzero > 64, "read the shared ring");
    expect(gFailures == 0, "no host notifications");
    fprintf(stderr, gFailures == 0 ? "contract ok\n" : "contract failed\n");
    return gFailures == 0 ? 0 : 1;
}
