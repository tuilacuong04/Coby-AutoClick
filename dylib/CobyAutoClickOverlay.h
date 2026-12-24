#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CobyAutoClickOverlay : NSObject

+ (instancetype)shared;

/// Installs the floating overlay window onto the active UIWindowScene if not already shown.
- (void)installIfNeeded;

/// Starts or stops the auto-click loop.
- (void)startClicking;
- (void)stopClicking;

@property (nonatomic, assign, readonly) BOOL isRunning;

@end

NS_ASSUME_NONNULL_END
