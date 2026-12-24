#import <UIKit/UIKit.h>
#import "CobyAutoClickOverlay.h"

static id gCobyLaunchObserver = nil;

__attribute__((constructor))
static void CobyAutoClickEntryInit(void) {
    @autoreleasepool {
        gCobyLaunchObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification * _Nonnull note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[CobyAutoClickOverlay shared] installIfNeeded];
            });
        }];
    }
}
