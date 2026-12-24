#import "CobyTouchSimulator.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach_time.h>

typedef const void *CobyIOHIDEventRef;
typedef uint32_t CobyIOHIDEventOptionBits;

typedef CobyIOHIDEventRef (*CobyIOHIDEventCreateDigitizerFingerEventFunc)(
    CFAllocatorRef allocator,
    uint64_t timeStamp,
    uint32_t index,
    uint32_t identity,
    uint32_t eventMask,
    CGFloat x,
    CGFloat y,
    CGFloat z,
    CGFloat tipPressure,
    CGFloat twist,
    Boolean range,
    Boolean touch,
    CobyIOHIDEventOptionBits options
);

static CobyIOHIDEventCreateDigitizerFingerEventFunc CobyLoadHIDFingerCreator(void) {
    static CobyIOHIDEventCreateDigitizerFingerEventFunc fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (handle) {
            fn = (CobyIOHIDEventCreateDigitizerFingerEventFunc)dlsym(handle, "IOHIDEventCreateDigitizerFingerEvent");
        }
    });
    return fn;
}

static CobyIOHIDEventRef CobyCreateHIDFingerEvent(CGPoint screenPoint, BOOL isTouchDown) {
    CobyIOHIDEventCreateDigitizerFingerEventFunc createFn = CobyLoadHIDFingerCreator();
    if (!createFn) {
        return NULL;
    }

    uint64_t timestamp = mach_absolute_time();
    // kIOHIDDigitizerEventRange (0x1) | kIOHIDDigitizerEventTouch (0x2) | kIOHIDDigitizerEventPosition (0x4)
    uint32_t eventMask = isTouchDown ? (0x1 | 0x2 | 0x4) : (0x1 | 0x2);
    return createFn(
        kCFAllocatorDefault,
        timestamp,
        1,              // index
        2,              // identity
        eventMask,
        screenPoint.x,
        screenPoint.y,
        0.0,
        isTouchDown ? 1.0 : 0.0,
        0.0,
        isTouchDown ? true : false,
        isTouchDown ? true : false,
        0
    );
}

@implementation CobyTouchSimulator

+ (NSArray<UIWindow *> *)allActiveWindows {
    NSMutableArray<UIWindow *> *result = [NSMutableArray array];
    UIApplication *app = [UIApplication sharedApplication];

    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *windowScene = (UIWindowScene *)scene;
                if (windowScene.activationState == UISceneActivationStateForegroundActive ||
                    windowScene.activationState == UISceneActivationStateForegroundInactive) {
                    [result addObjectsFromArray:windowScene.windows];
                }
            }
        }
    }

    if (result.count == 0) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        NSArray<UIWindow *> *legacyWindows = app.windows;
        if (legacyWindows) {
            [result addObjectsFromArray:legacyWindows];
        }
#pragma clang diagnostic pop
    }

    [result sortUsingComparator:^NSComparisonResult(UIWindow *w1, UIWindow *w2) {
        if (w1.windowLevel > w2.windowLevel) return NSOrderedAscending;
        if (w1.windowLevel < w2.windowLevel) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    return result;
}

+ (nullable UIWindow *)findTargetWindowAtScreenPoint:(CGPoint)screenPoint
                                     excludingWindow:(nullable UIWindow *)overlayWindow
                                       outHitView:(UIView * _Nullable * _Nullable)outHitView
                                 outPointInWindow:(CGPoint *)outPointInWindow {
    NSArray<UIWindow *> *windows = [self allActiveWindows];
    UIWindow *fallbackWindow = nil;
    CGPoint fallbackPoint = screenPoint;

    for (UIWindow *window in windows) {
        if (window == overlayWindow) continue;
        if (window.hidden || window.alpha <= 0.01 || !window.userInteractionEnabled) continue;

        CGPoint ptInWindow = overlayWindow
            ? [window convertPoint:screenPoint fromWindow:overlayWindow]
            : screenPoint;
        if (!CGRectContainsPoint(window.bounds, ptInWindow)) continue;

        if (!fallbackWindow) {
            fallbackWindow = window;
            fallbackPoint = ptInWindow;
        }

        UIView *hitView = [window hitTest:ptInWindow withEvent:nil];
        if (hitView) {
            if (outHitView) *outHitView = hitView;
            if (outPointInWindow) *outPointInWindow = ptInWindow;
            return window;
        }
    }

    if (fallbackWindow) {
        if (outHitView) *outHitView = fallbackWindow;
        if (outPointInWindow) *outPointInWindow = fallbackPoint;
        return fallbackWindow;
    }

    return nil;
}

+ (void)configureTouch:(UITouch *)touch
                window:(UIWindow *)window
                  view:(UIView *)view
         pointInWindow:(CGPoint)pointInWindow
           screenPoint:(CGPoint)screenPoint
                 phase:(UITouchPhase)phase
         resetPrevious:(BOOL)resetPrevious {
    NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];

    SEL setWindowSel = sel_registerName("setWindow:");
    if ([touch respondsToSelector:setWindowSel]) {
        ((void (*)(id, SEL, UIWindow *))objc_msgSend)(touch, setWindowSel, window);
    }

    SEL setViewSel = sel_registerName("setView:");
    if ([touch respondsToSelector:setViewSel]) {
        ((void (*)(id, SEL, UIView *))objc_msgSend)(touch, setViewSel, view);
    }

    SEL setTapCountSel = sel_registerName("setTapCount:");
    if ([touch respondsToSelector:setTapCountSel]) {
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(touch, setTapCountSel, 1);
    }

    SEL setIsTapSel = sel_registerName("setIsTap:");
    if ([touch respondsToSelector:setIsTapSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(touch, setIsTapSel, YES);
    }

    SEL setFirstTouchSel = sel_registerName("_setIsFirstTouchForView:");
    if ([touch respondsToSelector:setFirstTouchSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(touch, setFirstTouchSel, (phase == UITouchPhaseBegan));
    }

    SEL setLocSel = sel_registerName("_setLocationInWindow:resetPrevious:");
    if ([touch respondsToSelector:setLocSel]) {
        ((void (*)(id, SEL, CGPoint, BOOL))objc_msgSend)(touch, setLocSel, pointInWindow, resetPrevious);
    }

    SEL setTimestampSel = sel_registerName("setTimestamp:");
    if ([touch respondsToSelector:setTimestampSel]) {
        ((void (*)(id, SEL, NSTimeInterval))objc_msgSend)(touch, setTimestampSel, now);
    }

    SEL setPhaseSel = sel_registerName("setPhase:");
    if ([touch respondsToSelector:setPhaseSel]) {
        ((void (*)(id, SEL, UITouchPhase))objc_msgSend)(touch, setPhaseSel, phase);
    }

    SEL setHidSel = sel_registerName("_setHidEvent:");
    if ([touch respondsToSelector:setHidSel]) {
        CobyIOHIDEventRef hidEvent = CobyCreateHIDFingerEvent(screenPoint, (phase == UITouchPhaseBegan));
        if (hidEvent) {
            ((void (*)(id, SEL, CobyIOHIDEventRef))objc_msgSend)(touch, setHidSel, hidEvent);
            CFRelease(hidEvent);
        }
    }
}

+ (BOOL)dispatchTouchViaTouchesEvent:(UITouch *)touch {
    UIApplication *app = [UIApplication sharedApplication];
    SEL touchesEventSel = sel_registerName("_touchesEvent");
    if (![app respondsToSelector:touchesEventSel]) {
        return NO;
    }

    UIEvent *touchesEvent = ((id (*)(id, SEL))objc_msgSend)(app, touchesEventSel);
    if (!touchesEvent) {
        return NO;
    }

    SEL clearSel = sel_registerName("_clearTouches");
    SEL addTouchSel = sel_registerName("_addTouch:forDelayedDelivery:");
    if (![touchesEvent respondsToSelector:clearSel] || ![touchesEvent respondsToSelector:addTouchSel]) {
        return NO;
    }

    ((void (*)(id, SEL))objc_msgSend)(touchesEvent, clearSel);
    ((void (*)(id, SEL, UITouch *, BOOL))objc_msgSend)(touchesEvent, addTouchSel, touch, NO);
    [app sendEvent:touchesEvent];
    return YES;
}

+ (void)simulateTapAtScreenPoint:(CGPoint)screenPoint
                  holdDurationMs:(NSInteger)holdDurationMs
                 excludingWindow:(nullable UIWindow *)overlayWindow
                      completion:(nullable void (^)(BOOL success))completion {
    dispatch_block_t work = ^{
        @try {
            BOOL prevOverlayInteraction = overlayWindow.userInteractionEnabled;
            overlayWindow.userInteractionEnabled = NO;

            UIView *targetView = nil;
            CGPoint pointInWindow = CGPointZero;
            UIWindow *targetWindow = [self findTargetWindowAtScreenPoint:screenPoint
                                                         excludingWindow:overlayWindow
                                                              outHitView:&targetView
                                                        outPointInWindow:&pointInWindow];

            overlayWindow.userInteractionEnabled = prevOverlayInteraction;

            if (!targetWindow || !targetView) {
                if (completion) completion(NO);
                return;
            }

            UITouch *touch = [[UITouch alloc] init];
            [self configureTouch:touch
                          window:targetWindow
                            view:targetView
                   pointInWindow:pointInWindow
                     screenPoint:screenPoint
                           phase:UITouchPhaseBegan
                   resetPrevious:YES];

            BOOL dispatched = [self dispatchTouchViaTouchesEvent:touch];
            if (!dispatched) {
                // Fallback for future iOS versions if _touchesEvent changes
                NSSet<UITouch *> *touchSet = [NSSet setWithObject:touch];
                [targetView touchesBegan:touchSet withEvent:nil];
            }

            int64_t delayNs = MAX(10, holdDurationMs) * NSEC_PER_MSEC;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delayNs), dispatch_get_main_queue(), ^{
                @try {
                    [self configureTouch:touch
                                  window:targetWindow
                                    view:targetView
                           pointInWindow:pointInWindow
                             screenPoint:screenPoint
                                   phase:UITouchPhaseEnded
                           resetPrevious:NO];

                    if (dispatched) {
                        [self dispatchTouchViaTouchesEvent:touch];
                    } else {
                        NSSet<UITouch *> *touchSet = [NSSet setWithObject:touch];
                        [targetView touchesEnded:touchSet withEvent:nil];
                        if ([targetView isKindOfClass:[UIControl class]]) {
                            [(UIControl *)targetView sendActionsForControlEvents:UIControlEventTouchUpInside];
                        }
                    }
                    if (completion) completion(YES);
                } @catch (NSException *exception) {
                    if (completion) completion(NO);
                }
            });
        } @catch (NSException *exception) {
            if (completion) completion(NO);
        }
    };

    if ([NSThread isMainThread]) {
        work();
    } else {
        dispatch_async(dispatch_get_main_queue(), work);
    }
}

@end
