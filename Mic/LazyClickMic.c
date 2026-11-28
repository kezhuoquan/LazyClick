#include "MicRing.h"

#include <CoreAudio/AudioServerPlugIn.h>
#include <errno.h>
#include <stdio.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>

// Static input-only device. It never calls the host's PropertiesChanged or
// RequestDeviceConfigurationChange: those notifications are what previously
// drove coreaudiod into a reconciliation storm. Missing audio is silence.

enum {
    kPluginObjectID = kAudioObjectPlugInObject,
    kDeviceObjectID = 2,
    kStreamObjectID = 3
};

static const UInt32 kZeroPeriod = 16384;
static const Float64 kSampleRate = 48000.0;

static AudioServerPlugInHostRef gHost = NULL;
static UInt32 gIOCount = 0;
static UInt64 gAnchorHostTime = 0;
static Float64 gTicksPerFrame = 0;
static UInt64 gStaleTicks = 0;
static LazyClickMicRing *gRing = NULL;
static int gLatched = 0;
static Float64 gLatchSampleTime = 0;
static uint64_t gLatchWriteIndex = 0;

static void prepareClock(void) {
    if (gTicksPerFrame != 0) return;
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    double ticksPerSecond = 1e9 * ((double)info.denom / (double)info.numer);
    gTicksPerFrame = ticksPerSecond / kSampleRate;
    gStaleTicks = (UInt64)(ticksPerSecond * 0.5);
}

static void mapRing(void) {
    if (gRing != NULL) return;
    int fd = shm_open(LAZYCLICK_MIC_SHM_NAME, O_CREAT | O_RDWR, 0600);
    if (fd < 0) return;
    LCMicRingProtect(fd);
    size_t bytes = sizeof(LazyClickMicRing);
    struct stat info;
    if (fstat(fd, &info) != 0) {
        close(fd);
        return;
    }
    // macOS rejects ftruncate on a POSIX shm object that already has a size.
    if ((size_t)info.st_size < bytes && ftruncate(fd, (off_t)bytes) != 0) {
        close(fd);
        return;
    }
    void *mapped = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (mapped == MAP_FAILED) return;
    LazyClickMicRing *ring = mapped;
    if (ring->magic != LAZYCLICK_MIC_MAGIC || ring->version != LAZYCLICK_MIC_VERSION || ring->capacity != LAZYCLICK_MIC_CAPACITY) {
        memset(ring, 0, bytes);
        ring->capacity = LAZYCLICK_MIC_CAPACITY;
        ring->sampleRate = LAZYCLICK_MIC_RATE;
        ring->version = LAZYCLICK_MIC_VERSION;
        ring->magic = LAZYCLICK_MIC_MAGIC;
    }
    gRing = ring;
}

static AudioStreamBasicDescription inputFormat(void) {
    AudioStreamBasicDescription format = {0};
    format.mSampleRate = kSampleRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagsNativeEndian;
    format.mBytesPerPacket = 4;
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = 4;
    format.mChannelsPerFrame = 1;
    format.mBitsPerChannel = 32;
    return format;
}

static Boolean uuidEquals(REFIID iid, CFUUIDRef uuid) {
    CFUUIDBytes expected = CFUUIDGetUUIDBytes(uuid);
    return memcmp(&iid, &expected, sizeof(expected)) == 0;
}

static HRESULT QueryInterface(void *driver, REFIID iid, LPVOID *outInterface) {
    if (outInterface == NULL) return E_POINTER;
    if (uuidEquals(iid, IUnknownUUID) || uuidEquals(iid, kAudioServerPlugInDriverInterfaceUUID)) {
        *outInterface = driver;
        return S_OK;
    }
    *outInterface = NULL;
    return E_NOINTERFACE;
}

static ULONG AddRef(void *driver) {
    (void)driver;
    return 1;
}

static ULONG Release(void *driver) {
    (void)driver;
    return 1;
}

static OSStatus Initialize(AudioServerPlugInDriverRef driver, AudioServerPlugInHostRef host) {
    (void)driver;
    gHost = host;
    prepareClock();
    mapRing();
    return noErr;
}

static OSStatus CreateDevice(AudioServerPlugInDriverRef driver, CFDictionaryRef description, const AudioServerPlugInClientInfo *client, AudioObjectID *outDevice) {
    (void)driver; (void)description; (void)client; (void)outDevice;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus DestroyDevice(AudioServerPlugInDriverRef driver, AudioObjectID device) {
    (void)driver; (void)device;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus AddDeviceClient(AudioServerPlugInDriverRef driver, AudioObjectID device, const AudioServerPlugInClientInfo *client) {
    (void)driver; (void)device; (void)client;
    return noErr;
}

static OSStatus RemoveDeviceClient(AudioServerPlugInDriverRef driver, AudioObjectID device, const AudioServerPlugInClientInfo *client) {
    (void)driver; (void)device; (void)client;
    return noErr;
}

static OSStatus PerformDeviceConfigurationChange(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt64 action, void *info) {
    (void)driver; (void)device; (void)action; (void)info;
    return noErr;
}

static OSStatus AbortDeviceConfigurationChange(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt64 action, void *info) {
    (void)driver; (void)device; (void)action; (void)info;
    return noErr;
}

static Boolean objectExists(AudioObjectID objectID) {
    return objectID == kPluginObjectID || objectID == kDeviceObjectID || objectID == kStreamObjectID;
}

static Boolean isInputScope(AudioObjectPropertyScope scope) {
    return scope == kAudioObjectPropertyScopeInput || scope == kAudioObjectPropertyScopeGlobal;
}

static UInt32 ownedCount(AudioObjectID objectID, AudioObjectPropertyScope scope) {
    if (objectID == kPluginObjectID) return 1;
    if (objectID == kDeviceObjectID && isInputScope(scope)) return 1;
    return 0;
}

static Boolean hasProperty(AudioObjectID objectID, const AudioObjectPropertyAddress *address) {
    if (!objectExists(objectID) || address == NULL) return false;
    switch (address->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
        case kAudioObjectPropertyOwner:
        case kAudioObjectPropertyName:
        case kAudioObjectPropertyManufacturer:
        case kAudioObjectPropertyModelName:
        case kAudioObjectPropertyElementName:
        case kAudioObjectPropertyOwnedObjects:
            return true;
        default:
            break;
    }
    if (objectID == kPluginObjectID) {
        return address->mSelector == kAudioPlugInPropertyDeviceList
            || address->mSelector == kAudioPlugInPropertyTranslateUIDToDevice;
    }
    if (objectID == kDeviceObjectID) {
        switch (address->mSelector) {
            case kAudioDevicePropertyDeviceUID:
            case kAudioDevicePropertyModelUID:
            case kAudioDevicePropertyTransportType:
            case kAudioDevicePropertyRelatedDevices:
            case kAudioDevicePropertyClockDomain:
            case kAudioDevicePropertyDeviceIsAlive:
            case kAudioDevicePropertyDeviceIsRunning:
            case kAudioDevicePropertyDeviceCanBeDefaultDevice:
            case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
            case kAudioDevicePropertyLatency:
            case kAudioDevicePropertyStreams:
            case kAudioObjectPropertyControlList:
            case kAudioDevicePropertySafetyOffset:
            case kAudioDevicePropertyNominalSampleRate:
            case kAudioDevicePropertyAvailableNominalSampleRates:
            case kAudioDevicePropertyIsHidden:
            case kAudioDevicePropertyPreferredChannelsForStereo:
            case kAudioDevicePropertyZeroTimeStampPeriod:
            case kAudioDevicePropertyClockAlgorithm:
            case kAudioDevicePropertyClockIsStable:
                return true;
            default:
                return false;
        }
    }
    switch (address->mSelector) {
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyTerminalType:
        case kAudioStreamPropertyStartingChannel:
        case kAudioStreamPropertyLatency:
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat:
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            return true;
        default:
            return false;
    }
}

static Boolean HasProperty(AudioServerPlugInDriverRef driver, AudioObjectID objectID, pid_t client, const AudioObjectPropertyAddress *address) {
    (void)driver; (void)client;
    return hasProperty(objectID, address);
}

static OSStatus IsPropertySettable(AudioServerPlugInDriverRef driver, AudioObjectID objectID, pid_t client, const AudioObjectPropertyAddress *address, Boolean *outSettable) {
    (void)driver; (void)client;
    if (outSettable == NULL) return kAudioHardwareIllegalOperationError;
    if (!hasProperty(objectID, address)) return kAudioHardwareUnknownPropertyError;
    *outSettable = objectID == kDeviceObjectID && address->mSelector == kAudioDevicePropertyNominalSampleRate;
    return noErr;
}

static OSStatus propertySize(AudioObjectID objectID, const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier, UInt32 *outSize) {
    if (!hasProperty(objectID, address)) return kAudioHardwareUnknownPropertyError;
    UInt32 size = sizeof(UInt32);
    switch (address->mSelector) {
        case kAudioObjectPropertyName:
        case kAudioObjectPropertyManufacturer:
        case kAudioObjectPropertyModelName:
        case kAudioObjectPropertyElementName:
        case kAudioDevicePropertyDeviceUID:
        case kAudioDevicePropertyModelUID:
            size = sizeof(CFStringRef);
            break;
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyStreams:
        case kAudioPlugInPropertyDeviceList:
        case kAudioDevicePropertyRelatedDevices:
            size = ownedCount(objectID, address->mScope) * sizeof(AudioObjectID);
            if (address->mSelector == kAudioPlugInPropertyDeviceList || address->mSelector == kAudioDevicePropertyRelatedDevices) {
                size = sizeof(AudioObjectID);
            }
            if (address->mSelector == kAudioDevicePropertyStreams && !isInputScope(address->mScope)) size = 0;
            break;
        case kAudioObjectPropertyControlList:
            size = 0;
            break;
        case kAudioDevicePropertyNominalSampleRate:
            size = sizeof(Float64);
            break;
        case kAudioDevicePropertyAvailableNominalSampleRates:
            size = sizeof(AudioValueRange);
            break;
        case kAudioDevicePropertyPreferredChannelsForStereo:
            size = 2 * sizeof(UInt32);
            break;
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat:
            size = sizeof(AudioStreamBasicDescription);
            break;
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            size = sizeof(AudioStreamRangedDescription);
            break;
        case kAudioPlugInPropertyTranslateUIDToDevice:
            size = sizeof(AudioObjectID);
            (void)qualifierSize; (void)qualifier;
            break;
        default:
            break;
    }
    *outSize = size;
    return noErr;
}

static OSStatus GetPropertyDataSize(AudioServerPlugInDriverRef driver, AudioObjectID objectID, pid_t client, const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier, UInt32 *outSize) {
    (void)driver; (void)client;
    if (outSize == NULL || address == NULL) return kAudioHardwareIllegalOperationError;
    if (!objectExists(objectID)) return kAudioHardwareBadObjectError;
    return propertySize(objectID, address, qualifierSize, qualifier, outSize);
}

static OSStatus writeBytes(UInt32 inSize, UInt32 *outSize, void *outData, const void *value, UInt32 valueSize) {
    if (outSize != NULL) *outSize = valueSize;
    if (outData == NULL) return noErr;
    if (inSize < valueSize) return kAudioHardwareBadPropertySizeError;
    if (valueSize > 0) memcpy(outData, value, valueSize);
    return noErr;
}

static OSStatus writeString(UInt32 inSize, UInt32 *outSize, void *outData, CFStringRef string) {
    CFRetain(string);
    OSStatus status = writeBytes(inSize, outSize, outData, &string, sizeof(string));
    if (status != noErr) CFRelease(string);
    return status;
}

static OSStatus writeUInt32(UInt32 inSize, UInt32 *outSize, void *outData, UInt32 value) {
    return writeBytes(inSize, outSize, outData, &value, sizeof(value));
}

static OSStatus GetPropertyData(AudioServerPlugInDriverRef driver, AudioObjectID objectID, pid_t client, const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier, UInt32 inSize, UInt32 *outSize, void *outData) {
    (void)driver; (void)client;
    if (address == NULL) return kAudioHardwareIllegalOperationError;
    if (!objectExists(objectID)) return kAudioHardwareBadObjectError;
    if (!hasProperty(objectID, address)) return kAudioHardwareUnknownPropertyError;

    if (address->mSelector == kAudioObjectPropertyBaseClass || address->mSelector == kAudioObjectPropertyClass) {
        AudioClassID classID = kAudioPlugInClassID;
        if (objectID == kDeviceObjectID) classID = kAudioDeviceClassID;
        if (objectID == kStreamObjectID) classID = kAudioStreamClassID;
        if (address->mSelector == kAudioObjectPropertyBaseClass && objectID != kPluginObjectID) {
            classID = objectID == kDeviceObjectID ? kAudioDeviceClassID : kAudioStreamClassID;
        }
        if (address->mSelector == kAudioObjectPropertyBaseClass && objectID == kPluginObjectID) classID = kAudioPlugInClassID;
        return writeUInt32(inSize, outSize, outData, classID);
    }
    if (address->mSelector == kAudioObjectPropertyOwner) {
        // The plug-in object is owned by the host, not by itself. Returning
        // the plug-in ID here would make object 1 own object 1.
        AudioObjectID owner = kAudioObjectUnknown;
        if (objectID == kDeviceObjectID) owner = kPluginObjectID;
        if (objectID == kStreamObjectID) owner = kDeviceObjectID;
        return writeUInt32(inSize, outSize, outData, owner);
    }
    if (address->mSelector == kAudioObjectPropertyName || address->mSelector == kAudioObjectPropertyElementName || address->mSelector == kAudioObjectPropertyModelName) {
        CFStringRef name = CFSTR(LAZYCLICK_MIC_NAME);
        if (objectID == kStreamObjectID && address->mSelector == kAudioObjectPropertyElementName) name = CFSTR("Microphone");
        return writeString(inSize, outSize, outData, name);
    }
    if (address->mSelector == kAudioObjectPropertyManufacturer) {
        return writeString(inSize, outSize, outData, CFSTR("LazyClick"));
    }
    if (address->mSelector == kAudioDevicePropertyDeviceUID || address->mSelector == kAudioDevicePropertyModelUID) {
        return writeString(inSize, outSize, outData, CFSTR(LAZYCLICK_MIC_UID));
    }
    if (address->mSelector == kAudioPlugInPropertyTranslateUIDToDevice) {
        AudioObjectID device = kAudioObjectUnknown;
        if (qualifierSize >= sizeof(CFStringRef) && qualifier != NULL) {
            CFStringRef uid = *(CFStringRef *)qualifier;
            if (uid != NULL && CFGetTypeID(uid) == CFStringGetTypeID() && CFStringCompare(uid, CFSTR(LAZYCLICK_MIC_UID), 0) == kCFCompareEqualTo) {
                device = kDeviceObjectID;
            }
        }
        if (device == kAudioObjectUnknown) return kAudioHardwareBadObjectError;
        return writeUInt32(inSize, outSize, outData, device);
    }
    if (address->mSelector == kAudioObjectPropertyOwnedObjects || address->mSelector == kAudioDevicePropertyStreams || address->mSelector == kAudioPlugInPropertyDeviceList || address->mSelector == kAudioDevicePropertyRelatedDevices) {
        AudioObjectID item = kDeviceObjectID;
        UInt32 count = 1;
        if (address->mSelector == kAudioObjectPropertyOwnedObjects && objectID == kDeviceObjectID) item = kStreamObjectID;
        if (address->mSelector == kAudioDevicePropertyStreams) item = kStreamObjectID;
        if (address->mSelector == kAudioDevicePropertyRelatedDevices) item = kDeviceObjectID;
        if ((address->mSelector == kAudioDevicePropertyStreams || (address->mSelector == kAudioObjectPropertyOwnedObjects && objectID == kDeviceObjectID)) && !isInputScope(address->mScope)) {
            count = 0;
        }
        if (objectID == kStreamObjectID && address->mSelector == kAudioObjectPropertyOwnedObjects) count = 0;
        if (outSize != NULL) *outSize = count * sizeof(AudioObjectID);
        if (count == 0 || outData == NULL) return noErr;
        if (inSize < sizeof(AudioObjectID)) return kAudioHardwareBadPropertySizeError;
        memcpy(outData, &item, sizeof(item));
        return noErr;
    }
    if (address->mSelector == kAudioObjectPropertyControlList) {
        if (outSize != NULL) *outSize = 0;
        return noErr;
    }
    if (address->mSelector == kAudioDevicePropertyTransportType) return writeUInt32(inSize, outSize, outData, kAudioDeviceTransportTypeVirtual);
    if (address->mSelector == kAudioDevicePropertyClockDomain) return writeUInt32(inSize, outSize, outData, 0);
    if (address->mSelector == kAudioDevicePropertyDeviceIsAlive) return writeUInt32(inSize, outSize, outData, 1);
    if (address->mSelector == kAudioDevicePropertyDeviceIsRunning) return writeUInt32(inSize, outSize, outData, gIOCount > 0 ? 1 : 0);
    if (address->mSelector == kAudioDevicePropertyDeviceCanBeDefaultDevice) {
        UInt32 value = address->mScope == kAudioObjectPropertyScopeOutput ? 0 : 1;
        return writeUInt32(inSize, outSize, outData, value);
    }
    if (address->mSelector == kAudioDevicePropertyDeviceCanBeDefaultSystemDevice) return writeUInt32(inSize, outSize, outData, 0);
    if (address->mSelector == kAudioDevicePropertyLatency || address->mSelector == kAudioStreamPropertyLatency) return writeUInt32(inSize, outSize, outData, 0);
    if (address->mSelector == kAudioDevicePropertySafetyOffset) return writeUInt32(inSize, outSize, outData, 0);
    if (address->mSelector == kAudioDevicePropertyIsHidden) return writeUInt32(inSize, outSize, outData, 0);
    if (address->mSelector == kAudioDevicePropertyZeroTimeStampPeriod) return writeUInt32(inSize, outSize, outData, kZeroPeriod);
    if (address->mSelector == kAudioDevicePropertyClockAlgorithm) return writeUInt32(inSize, outSize, outData, kAudioDeviceClockAlgorithmRaw);
    if (address->mSelector == kAudioDevicePropertyClockIsStable) return writeUInt32(inSize, outSize, outData, 1);
    if (address->mSelector == kAudioDevicePropertyNominalSampleRate) {
        Float64 rate = kSampleRate;
        return writeBytes(inSize, outSize, outData, &rate, sizeof(rate));
    }
    if (address->mSelector == kAudioDevicePropertyAvailableNominalSampleRates) {
        AudioValueRange range = { kSampleRate, kSampleRate };
        return writeBytes(inSize, outSize, outData, &range, sizeof(range));
    }
    if (address->mSelector == kAudioDevicePropertyPreferredChannelsForStereo) {
        UInt32 channels[2] = {1, 1};
        return writeBytes(inSize, outSize, outData, channels, sizeof(channels));
    }
    if (address->mSelector == kAudioStreamPropertyDirection) return writeUInt32(inSize, outSize, outData, 1);
    if (address->mSelector == kAudioStreamPropertyTerminalType) return writeUInt32(inSize, outSize, outData, kAudioStreamTerminalTypeMicrophone);
    if (address->mSelector == kAudioStreamPropertyStartingChannel) return writeUInt32(inSize, outSize, outData, 1);
    if (address->mSelector == kAudioStreamPropertyVirtualFormat || address->mSelector == kAudioStreamPropertyPhysicalFormat) {
        AudioStreamBasicDescription format = inputFormat();
        return writeBytes(inSize, outSize, outData, &format, sizeof(format));
    }
    if (address->mSelector == kAudioStreamPropertyAvailableVirtualFormats || address->mSelector == kAudioStreamPropertyAvailablePhysicalFormats) {
        AudioStreamRangedDescription format = {0};
        format.mFormat = inputFormat();
        format.mSampleRateRange.mMinimum = kSampleRate;
        format.mSampleRateRange.mMaximum = kSampleRate;
        return writeBytes(inSize, outSize, outData, &format, sizeof(format));
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus SetPropertyData(AudioServerPlugInDriverRef driver, AudioObjectID objectID, pid_t client, const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier, UInt32 inSize, const void *inData) {
    (void)driver; (void)client; (void)qualifierSize; (void)qualifier;
    if (!hasProperty(objectID, address)) return kAudioHardwareUnknownPropertyError;
    if (objectID == kDeviceObjectID && address->mSelector == kAudioDevicePropertyNominalSampleRate) {
        if (inData == NULL || inSize < sizeof(Float64)) return kAudioHardwareBadPropertySizeError;
        Float64 rate = 0;
        memcpy(&rate, inData, sizeof(rate));
        if (rate != kSampleRate) return kAudioHardwareUnsupportedOperationError;
        return noErr;
    }
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus StartIO(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client) {
    (void)driver; (void)device; (void)client;
    prepareClock();
    mapRing();
    if (gAnchorHostTime == 0) gAnchorHostTime = mach_absolute_time();
    gIOCount += 1;
    return noErr;
}

static OSStatus StopIO(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client) {
    (void)driver; (void)device; (void)client;
    if (gIOCount > 0) gIOCount -= 1;
    gLatched = 0;
    return noErr;
}

static OSStatus GetZeroTimeStamp(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client, Float64 *outSampleTime, UInt64 *outHostTime, UInt64 *outSeed) {
    (void)driver; (void)device; (void)client;
    if (outSampleTime == NULL || outHostTime == NULL || outSeed == NULL) return kAudioHardwareIllegalOperationError;
    prepareClock();
    if (gAnchorHostTime == 0) gAnchorHostTime = mach_absolute_time();
    UInt64 now = mach_absolute_time();
    if (now < gAnchorHostTime) now = gAnchorHostTime;
    UInt64 frames = (UInt64)((now - gAnchorHostTime) / gTicksPerFrame);
    frames = (frames / kZeroPeriod) * kZeroPeriod;
    *outSampleTime = (Float64)frames;
    *outHostTime = gAnchorHostTime + (UInt64)(frames * gTicksPerFrame);
    *outSeed = 1;
    return noErr;
}

static OSStatus WillDoIOOperation(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client, UInt32 operation, Boolean *outWillDo, Boolean *outInPlace) {
    (void)driver; (void)device; (void)client;
    if (outWillDo == NULL || outInPlace == NULL) return kAudioHardwareIllegalOperationError;
    *outWillDo = operation == kAudioServerPlugInIOOperationReadInput;
    *outInPlace = true;
    return noErr;
}

static OSStatus BeginIOOperation(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client, UInt32 operation, UInt32 frameCount, const AudioServerPlugInIOCycleInfo *cycle) {
    (void)driver; (void)device; (void)client; (void)operation; (void)frameCount; (void)cycle;
    return noErr;
}

static OSStatus EndIOOperation(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 client, UInt32 operation, UInt32 frameCount, const AudioServerPlugInIOCycleInfo *cycle) {
    (void)driver; (void)device; (void)client; (void)operation; (void)frameCount; (void)cycle;
    return noErr;
}

static void silence(float *buffer, UInt32 frames) {
    memset(buffer, 0, frames * sizeof(float));
}

static OSStatus DoIOOperation(AudioServerPlugInDriverRef driver, AudioObjectID device, AudioObjectID stream, UInt32 client, UInt32 operation, UInt32 frameCount, const AudioServerPlugInIOCycleInfo *cycle, void *mainBuffer, void *secondaryBuffer) {
    (void)driver; (void)device; (void)stream; (void)client; (void)secondaryBuffer;
    if (operation != kAudioServerPlugInIOOperationReadInput || mainBuffer == NULL || cycle == NULL) return noErr;
    float *buffer = mainBuffer;
    silence(buffer, frameCount);
    if (gRing == NULL) mapRing();
    if (gRing == NULL || gRing->magic != LAZYCLICK_MIC_MAGIC) return noErr;

    UInt64 latest = atomic_load_explicit(&gRing->latestHostTime, memory_order_acquire);
    UInt64 now = mach_absolute_time();
    if (latest == 0 || now < latest || now - latest > gStaleTicks) {
        gLatched = 0;
        return noErr;
    }
    UInt64 write = atomic_load_explicit(&gRing->writeIndex, memory_order_acquire);
    if (write == 0 || frameCount == 0) return noErr;
    // Play the newest samples directly. A sample-time latch falls behind when
    // voice arrives in bursts, so the input meter stays at zero.
    UInt64 start = write > frameCount ? write - frameCount : 0;
    for (UInt32 index = 0; index < frameCount; index++) {
        buffer[index] = gRing->samples[(start + index) & (LAZYCLICK_MIC_CAPACITY - 1)];
    }
    (void)cycle;
    return noErr;
}

static AudioServerPlugInDriverInterface gInterface = {
    NULL,
    QueryInterface,
    AddRef,
    Release,
    Initialize,
    CreateDevice,
    DestroyDevice,
    AddDeviceClient,
    RemoveDeviceClient,
    PerformDeviceConfigurationChange,
    AbortDeviceConfigurationChange,
    HasProperty,
    IsPropertySettable,
    GetPropertyDataSize,
    GetPropertyData,
    SetPropertyData,
    StartIO,
    StopIO,
    GetZeroTimeStamp,
    WillDoIOOperation,
    BeginIOOperation,
    DoIOOperation,
    EndIOOperation
};

static AudioServerPlugInDriverInterface *gInterfacePointer = &gInterface;

__attribute__((visibility("default")))
void *AudioServerPlugInDriverFactory(CFAllocatorRef allocator, CFUUIDRef typeUUID) {
    (void)allocator;
    if (typeUUID == NULL || !CFEqual(typeUUID, kAudioServerPlugInTypeUUID)) return NULL;
    return &gInterfacePointer;
}
