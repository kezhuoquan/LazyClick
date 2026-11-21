#import <Foundation/Foundation.h>
#import <stdint.h>

typedef struct {
    double x;
    double y;
    int32_t fingerID;
    int32_t phase;
} LCTouchCSample;

typedef void (* _Nonnull LCTouchHandler)(const LCTouchCSample * _Nullable samples,
                                         int32_t count,
                                         void * _Nullable context);

int LCOpenMicRing(void);

@interface LCTouchBridge : NSObject
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, copy, nullable) NSString *lastError;
- (BOOL)startWithHandler:(LCTouchHandler)handler context:(void * _Nullable)context;
- (void)rescan;
- (void)stop;
@end
