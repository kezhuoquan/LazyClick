#import <Foundation/Foundation.h>
#import <stdint.h>

typedef struct {
    double x;
    double y;
    int32_t fingerID;
    int32_t phase;
} LCTouchCSample;

typedef void (*LCTouchHandler)(const LCTouchCSample *samples, int32_t count, void *context);

int LCOpenMicRing(void);

@interface LCTouchBridge : NSObject
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, copy, nullable) NSString *lastError;
- (BOOL)startWithHandler:(LCTouchHandler)handler context:(void *)context;
- (void)rescan;
- (void)stop;
@end
