#import "TouchBridge.h"
#import "MultitouchSupport.h"

#import <dlfcn.h>
#import <fcntl.h>
#import <sys/mman.h>
#import <os/lock.h>
#import <os/log.h>

@interface LCTouchBridge ()
- (LCTouchHandler)handler;
- (void *)context;
@end

int LCOpenMicRing(void) {
    return shm_open("/lazyclick-mic", O_RDONLY, 0);
}

static os_log_t LCTouchLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        log = os_log_create("com.kxq.LazyClick", "touch");
    });
    return log;
}

typedef CFArrayRef (*LCCreateList)(void);
typedef bool (*LCIsBuiltIn)(MTDeviceRef);
typedef int (*LCGetDimensions)(MTDeviceRef, int *, int *);
typedef int (*LCStart)(MTDeviceRef, int);
typedef int (*LCStop)(MTDeviceRef);
typedef bool (*LCIsRunning)(MTDeviceRef);
typedef void (*LCRegister)(MTDeviceRef, MTFrameCallbackRefconFunction, void *);
typedef void (*LCUnregister)(MTDeviceRef, MTFrameCallbackRefconFunction);

static void LCFrameCallback(MTDeviceRef device,
                            MTTouch touches[],
                            size_t numTouches,
                            double timestamp,
                            size_t frame,
                            void *refcon) {
    LCTouchBridge *bridge = (__bridge LCTouchBridge *)refcon;
    if (bridge == nil || !bridge.running) { return; }
    LCTouchHandler handler = bridge.handler;
    if (handler == NULL) { return; }

    LCTouchCSample stack[8];
    int32_t count = (int32_t)MIN(numTouches, 8);
    if (touches == NULL) { count = 0; }
    for (int32_t index = 0; index < count; index++) {
        MTTouch touch = touches[index];
        stack[index].x = touch.normalizedVector.position.x;
        stack[index].y = touch.normalizedVector.position.y;
        stack[index].fingerID = touch.fingerID;
        switch (touch.state) {
            case MTTouchStateMakeTouch:
                stack[index].phase = 1;
                break;
            case MTTouchStateTouching:
                stack[index].phase = 2;
                break;
            default:
                stack[index].phase = 3;
                break;
        }
    }
    handler(stack, count, bridge.context);
}

@implementation LCTouchBridge {
    void *_library;
    LCCreateList _createList;
    LCIsBuiltIn _isBuiltIn;
    LCGetDimensions _getDimensions;
    LCStart _start;
    LCStop _stop;
    LCIsRunning _isRunning;
    LCRegister _register;
    LCUnregister _unregister;
    NSMutableArray *_devices;
    BOOL _running;
    LCTouchHandler _handler;
    void *_context;
    NSString *_lastError;
    os_unfair_lock _lock;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _devices = [NSMutableArray array];
        _lock = OS_UNFAIR_LOCK_INIT;
    }
    return self;
}

- (BOOL)running {
    os_unfair_lock_lock(&_lock);
    BOOL running = _running;
    os_unfair_lock_unlock(&_lock);
    return running;
}

- (LCTouchHandler)handler {
    os_unfair_lock_lock(&_lock);
    LCTouchHandler handler = _handler;
    os_unfair_lock_unlock(&_lock);
    return handler;
}

- (void *)context {
    os_unfair_lock_lock(&_lock);
    void *context = _context;
    os_unfair_lock_unlock(&_lock);
    return context;
}

- (NSString *)lastError { return _lastError; }

- (BOOL)startWithHandler:(LCTouchHandler)handler context:(void *)context {
    if (![self loadLibrary]) { return NO; }
    os_unfair_lock_lock(&_lock);
    _handler = handler;
    _context = context;
    _running = YES;
    os_unfair_lock_unlock(&_lock);
    [self attachNewDevices];
    return YES;
}

- (void)rescan {
    if (!_running) { return; }
    [self dropStoppedDevices];
    if (_devices.count == 0) {
        [self attachNewDevices];
    }
}

- (void)stop {
    os_unfair_lock_lock(&_lock);
    _running = NO;
    _handler = NULL;
    os_unfair_lock_unlock(&_lock);
    for (id boxed in _devices) {
        MTDeviceRef device = (__bridge MTDeviceRef)boxed;
        if (_unregister) { _unregister(device, LCFrameCallback); }
        if (_stop) { _stop(device); }
    }
    [_devices removeAllObjects];
}

- (BOOL)loadLibrary {
    if (_library != NULL) { return YES; }
    _library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (_library == NULL) {
        _lastError = @"打不开 MultitouchSupport";
        return NO;
    }
    _createList = (LCCreateList)dlsym(_library, "MTDeviceCreateList");
    _isBuiltIn = (LCIsBuiltIn)dlsym(_library, "MTDeviceIsBuiltIn");
    _getDimensions = (LCGetDimensions)dlsym(_library, "MTDeviceGetSensorSurfaceDimensions");
    _start = (LCStart)dlsym(_library, "MTDeviceStart");
    _stop = (LCStop)dlsym(_library, "MTDeviceStop");
    _isRunning = (LCIsRunning)dlsym(_library, "MTDeviceIsRunning");
    _register = (LCRegister)dlsym(_library, "MTRegisterContactFrameCallbackWithRefcon");
    _unregister = (LCUnregister)dlsym(_library, "MTUnregisterContactFrameCallback");
    if (_createList == NULL || _start == NULL || _register == NULL || _getDimensions == NULL) {
        _lastError = @"MultitouchSupport 缺少需要的符号";
        return NO;
    }
    return YES;
}

- (void)attachNewDevices {
    if (_createList == NULL) { return; }
    CFArrayRef list = _createList();
    if (list == NULL) { return; }
    CFIndex count = CFArrayGetCount(list);
    for (CFIndex index = 0; index < count; index++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, index);
        if (device == NULL || [self alreadyStarted:device] || ![self isRemoteSurface:device]) {
            continue;
        }
        _register(device, LCFrameCallback, (__bridge void *)self);
        int status = _start(device, 0);
        if (status != 0) {
            os_log_error(LCTouchLog(), "MTDeviceStart failed %d", status);
            if (_unregister) { _unregister(device, LCFrameCallback); }
            continue;
        }
        [_devices addObject:(__bridge id)device];
        os_log(LCTouchLog(), "started remote touch surface");
    }
    CFRelease(list);
}

- (BOOL)alreadyStarted:(MTDeviceRef)device {
    for (id existing in _devices) {
        if ((__bridge MTDeviceRef)existing == device) { return YES; }
    }
    return NO;
}

- (BOOL)isRemoteSurface:(MTDeviceRef)device {
    if (_isBuiltIn != NULL && _isBuiltIn(device)) { return NO; }
    int width = 0;
    int height = 0;
    if (_getDimensions(device, &width, &height) != 0) { return NO; }
    int longest = MAX(width, height);
    BOOL remote = longest > 0 && longest < 6000;
    if (remote) {
        os_log(LCTouchLog(), "remote-sized touch device %d x %d", width, height);
    }
    return remote;
}

- (void)dropStoppedDevices {
    if (_isRunning == NULL) { return; }
    NSMutableArray *alive = [NSMutableArray array];
    for (id boxed in _devices) {
        MTDeviceRef device = (__bridge MTDeviceRef)boxed;
        if (_isRunning(device)) {
            [alive addObject:boxed];
        } else if (_unregister) {
            _unregister(device, LCFrameCallback);
        }
    }
    _devices = alive;
}

@end
