#import "TouchInjector.h"
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/runtime.h>

// Private UIKit calls, the same ones UI test frameworks such as KIF rely on.

typedef struct __IOHIDEvent *RTHIDEventRef;

@interface UITouch (RTPrivate)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setGestureView:(UIView *)view;
- (void)setTapCount:(NSUInteger)count;
- (void)setIsTap:(BOOL)isTap;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)reset;
- (void)_setHidEvent:(RTHIDEventRef)event;
@end

@interface UIEvent (RTPrivate)
- (void)_clearTouches;
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_setHIDEvent:(RTHIDEventRef)event;
@end

@interface UIApplication (RTPrivate)
- (UIEvent *)_touchesEvent;
@end

// IOKit's IOHIDEventCreateDigitizerFingerEvent. UIKit ignores touches that have no hardware event attached.
typedef RTHIDEventRef (*RTCreateFingerEvent)(CFAllocatorRef, uint64_t time, uint32_t index, uint32_t identity,
    uint32_t mask, double x, double y, double z, double pressure, double twist,
    Boolean range, Boolean touch, uint32_t options);

static RTHIDEventRef RTMakeHIDEvent(CGPoint point, UITouchPhase phase) {
    static RTCreateFingerEvent create;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = NSProcessInfo.processInfo.environment[@"SIMULATOR_ROOT"] ?: @"";
        NSString *path = [root stringByAppendingString:@"/System/Library/Frameworks/IOKit.framework/IOKit"];
        void *handle = dlopen(path.UTF8String, RTLD_NOW);
        create = (RTCreateFingerEvent)dlsym(handle ?: RTLD_DEFAULT, "IOHIDEventCreateDigitizerFingerEvent");
        if (!create) NSLog(@"[Touch] IOHIDEventCreateDigitizerFingerEvent not found");
    });
    if (!create) return NULL;
    BOOL touching = phase != UITouchPhaseEnded && phase != UITouchPhaseCancelled;
    uint32_t mask = phase == UITouchPhaseMoved ? 0x4 : 0x3; // position, or range | touch
    return create(kCFAllocatorDefault, mach_absolute_time(), 1, 2, mask, point.x, point.y, 0, 0, 0, touching, touching, 0);
}

/// On tvOS, WebKit's recognizers start with no allowed touch types and silently ignore every touch.
/// Tap recognizers also expect a remote button (Select) by default, which makes them fail on any touch.
/// Done on each press because WebKit recreates them when its page process restarts.
static void RTAllowFingerTouches(UIView *target, UIView *root) {
    for (UIView *view = target; view && view != root; view = view.superview) {
        for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
            BOOL isMenuButton = [recognizer.allowedPressTypes containsObject:@(UIPressTypeMenu)];
            if (recognizer.allowedTouchTypes.count == 0 && !isMenuButton) {
                recognizer.allowedTouchTypes = @[@(UITouchTypeDirect)];
                recognizer.allowedPressTypes = @[];
            }
        }
    }
}

@implementation TouchInjector {
    UITouch *_touch;
}

- (BOOL)isDown { return _touch != nil; }

- (void)beginAt:(CGPoint)point inView:(UIView *)view {
    [self cancel];
    UIWindow *window = view.window;
    UIView *target = [view hitTest:[view convertPoint:point fromView:nil] withEvent:nil];
    if (!window || !target) return;
    RTAllowFingerTouches(target, view);

    UITouch *touch = [[UITouch alloc] init];
    @try {
        [touch setWindow:window];
        [touch setTapCount:1];
        [touch _setLocationInWindow:point resetPrevious:YES];
        [touch setView:target];
    } @catch (NSException *exception) {
        NSLog(@"[Touch] Not supported on this tvOS version: %@", exception);
        return;
    }
    if ([touch respondsToSelector:@selector(setGestureView:)]) [touch setGestureView:target];
    if ([touch respondsToSelector:@selector(setIsTap:)]) [touch setIsTap:YES];
    // Bit 0 of _touchFlags is "first touch for view"; its setter no longer exists.
    Ivar flags = class_getInstanceVariable(UITouch.class, "_touchFlags");
    if (flags) *((uint8_t *)(__bridge void *)touch + ivar_getOffset(flags)) |= 1;

    _touch = touch;
    [self sendPhase:UITouchPhaseBegan at:point];
}

- (void)moveTo:(CGPoint)point {
    if (!_touch) return;
    [_touch _setLocationInWindow:point resetPrevious:NO];
    [self sendPhase:UITouchPhaseMoved at:point];
}

- (void)end { [self finishWithPhase:UITouchPhaseEnded]; }
- (void)cancel { [self finishWithPhase:UITouchPhaseCancelled]; }

- (void)finishWithPhase:(UITouchPhase)phase {
    if (!_touch) return;
    [self sendPhase:phase at:[_touch locationInView:nil]];
    _touch = nil;
}

- (void)sendPhase:(UITouchPhase)phase at:(CGPoint)point {
    UIApplication *application = UIApplication.sharedApplication;
    // A tvOS update may remove one of these methods: then the click is lost, but the app keeps running.
    @try {
        [_touch setPhase:phase];
        [_touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        UIEvent *event = [application _touchesEvent];
        [event _clearTouches];
        RTHIDEventRef hidEvent = RTMakeHIDEvent(point, phase);
        if (hidEvent) {
            [_touch _setHidEvent:hidEvent];
            [event _setHIDEvent:hidEvent];
        }
        [event _addTouch:_touch forDelayedDelivery:NO];
        [application sendEvent:event];
        if (hidEvent) CFRelease(hidEvent);
    } @catch (NSException *exception) {
        NSLog(@"[Touch] Not delivered: %@", exception);
    }
}

@end
