#include <CoreAudio/AudioHardware.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static double gSum = 0;
static uint64_t gCount = 0;

static OSStatus inputProc(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *input, const AudioTimeStamp *inputTime, AudioBufferList *output, const AudioTimeStamp *outputTime, void *client) {
    (void)device; (void)now; (void)inputTime; (void)output; (void)outputTime; (void)client;
    if (input == NULL) return noErr;
    for (UInt32 bufferIndex = 0; bufferIndex < input->mNumberBuffers; bufferIndex++) {
        float *samples = input->mBuffers[bufferIndex].mData;
        UInt32 frames = input->mBuffers[bufferIndex].mDataByteSize / sizeof(float);
        if (samples == NULL) continue;
        for (UInt32 i = 0; i < frames; i++) {
            gSum += (double)samples[i] * samples[i];
            gCount += 1;
        }
    }
    return noErr;
}

static AudioDeviceID findDevice(void) {
    AudioObjectPropertyAddress address = {
        kAudioHardwarePropertyDevices,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    UInt32 size = 0;
    AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, NULL, &size);
    UInt32 count = size / sizeof(AudioDeviceID);
    AudioDeviceID devices[64];
    if (count > 64) count = 64;
    size = count * sizeof(AudioDeviceID);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, devices) != noErr) return 0;
    for (UInt32 i = 0; i < count; i++) {
        AudioObjectPropertyAddress nameAddress = {
            kAudioObjectPropertyName,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        CFStringRef name = NULL;
        UInt32 nameSize = sizeof(name);
        if (AudioObjectGetPropertyData(devices[i], &nameAddress, 0, NULL, &nameSize, &name) != noErr || name == NULL) continue;
        char buffer[128] = {0};
        CFStringGetCString(name, buffer, sizeof(buffer), kCFStringEncodingUTF8);
        CFRelease(name);
        if (strcmp(buffer, "LazyClick Mic") == 0) return devices[i];
    }
    return 0;
}

int main(int argc, char **argv) {
    int seconds = argc > 1 ? atoi(argv[1]) : 2;
    if (seconds < 1) seconds = 1;
    AudioDeviceID device = 0;
    for (int i = 0; i < 20 && device == 0; i++) {
        device = findDevice();
        if (device == 0) usleep(250000);
    }
    if (device == 0) {
        fprintf(stderr, "device missing\n");
        return 2;
    }
    AudioDeviceIOProcID proc = NULL;
    if (AudioDeviceCreateIOProcID(device, inputProc, NULL, &proc) != noErr) {
        fprintf(stderr, "create io proc failed\n");
        return 1;
    }
    if (AudioDeviceStart(device, proc) != noErr) {
        fprintf(stderr, "start failed\n");
        return 1;
    }
    sleep((unsigned)seconds);
    AudioDeviceStop(device, proc);
    AudioDeviceDestroyIOProcID(device, proc);
    double rms = gCount == 0 ? 0 : sqrt(gSum / (double)gCount);
    printf("samples=%llu rms=%.5f\n", (unsigned long long)gCount, rms);
    return rms > 0.05 ? 0 : 3;
}
