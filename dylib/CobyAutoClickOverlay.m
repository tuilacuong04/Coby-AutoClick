#import "CobyAutoClickOverlay.h"
#import "CobyTouchSimulator.h"
#import <QuartzCore/QuartzCore.h>

static NSString * const kCobyTargetsKey      = @"CobyAutoClick_Targets_v2";
static NSString * const kCobyIntervalKey     = @"CobyAutoClick_IntervalMs_v2";
static NSString * const kCobyHoldKey         = @"CobyAutoClick_HoldMs_v2";
static NSString * const kCobyAntiDetectKey   = @"CobyAutoClick_AntiDetect_v2";
static NSString * const kCobySimultaneousKey = @"CobyAutoClick_Simultaneous_v2";
static NSString * const kCobyMaxLoopsKey     = @"CobyAutoClick_MaxLoops_v2";
static NSString * const kCobyTargetSizeKey   = @"CobyAutoClick_TargetSize_v2";

#pragma mark - Passthrough Window & Root VC

@interface CobyOverlayRootViewController : UIViewController
@property (nonatomic, copy) void (^onBoundsChanged)(CGSize newSize);
@property (nonatomic, assign) CGSize lastLayoutSize;
@end

@implementation CobyOverlayRootViewController

- (nullable UIViewController *)hostRootViewController {
    UIWindow *myWindow = self.view.window;
    if (!myWindow) return nil;
    if (@available(iOS 13.0, *)) {
        for (UIWindow *w in myWindow.windowScene.windows) {
            if (w != myWindow && !w.hidden && w.rootViewController && w.rootViewController != self) {
                return w.rootViewController;
            }
        }
    }
    return nil;
}

- (BOOL)shouldAutorotate {
    UIViewController *host = [self hostRootViewController];
    return host ? [host shouldAutorotate] : YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIViewController *host = [self hostRootViewController];
    if (host) {
        return [host supportedInterfaceOrientations];
    }
    return UIInterfaceOrientationMaskAll;
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    UIViewController *host = [self hostRootViewController];
    if (host) {
        return [host preferredInterfaceOrientationForPresentation];
    }
    return UIInterfaceOrientationLandscapeRight;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize currentSize = self.view.bounds.size;
    if (!CGSizeEqualToSize(currentSize, self.lastLayoutSize) &&
        currentSize.width > 0 && currentSize.height > 0) {
        self.lastLayoutSize = currentSize;
        if (self.onBoundsChanged) {
            self.onBoundsChanged(currentSize);
        }
    }
}

@end

@interface CobyPassthroughWindow : UIWindow
@property (nonatomic, weak) UIView *passthroughRootView;
@end

@implementation CobyPassthroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.passthroughRootView) {
        return nil;
    }
    return hit;
}

@end

#pragma mark - Android-Style Draggable Target Circle

@interface CobyTargetMarkerView : UIView
@property (nonatomic, assign) NSInteger targetIndex;
@property (nonatomic, assign) NSInteger delayMs;      // <= 0 means use global intervalMs
@property (nonatomic, assign) NSInteger holdMs;       // <= 0 means use global holdMs
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, copy) void (^onMoved)(CobyTargetMarkerView *marker);
@property (nonatomic, copy) void (^onTapped)(CobyTargetMarkerView *marker);
@end

@implementation CobyTargetMarkerView

- (instancetype)initWithIndex:(NSInteger)index center:(CGPoint)center diameter:(CGFloat)diameter {
    self = [super initWithFrame:CGRectMake(0, 0, diameter, diameter)];
    if (self) {
        _targetIndex = index;
        _delayMs = 0;
        _holdMs = 0;
        self.center = center;
        self.backgroundColor = [UIColor colorWithRed:0.10 green:0.56 blue:1.0 alpha:0.32];
        self.layer.cornerRadius = diameter / 2.0;
        self.layer.borderWidth = 2.0;
        self.layer.borderColor = [UIColor colorWithRed:0.35 green:0.80 blue:1.0 alpha:0.95].CGColor;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius = 3.0;
        self.layer.shadowOffset = CGSizeMake(0, 1);

        _indexLabel = [[UILabel alloc] initWithFrame:self.bounds];
        _indexLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _indexLabel.textColor = [UIColor whiteColor];
        _indexLabel.font = [UIFont boldSystemFontOfSize:MAX(12, diameter * 0.38)];
        _indexLabel.textAlignment = NSTextAlignmentCenter;
        _indexLabel.text = [NSString stringWithFormat:@"%ld", (long)index];
        _indexLabel.userInteractionEnabled = NO;
        [self addSubview:_indexLabel];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)];
        [tap requireGestureRecognizerToFail:pan];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)applyDiameter:(CGFloat)diameter {
    CGPoint oldCenter = self.center;
    self.bounds = CGRectMake(0, 0, diameter, diameter);
    self.center = oldCenter;
    self.layer.cornerRadius = diameter / 2.0;
    self.indexLabel.font = [UIFont boldSystemFontOfSize:MAX(12, diameter * 0.38)];
}

- (void)setTargetIndex:(NSInteger)targetIndex {
    _targetIndex = targetIndex;
    self.indexLabel.text = [NSString stringWithFormat:@"%ld", (long)targetIndex];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *parent = self.superview;
    if (!parent) return;

    CGPoint translation = [pan translationInView:parent];
    CGFloat r = self.bounds.size.width / 2.0;
    CGPoint nextCenter = CGPointMake(self.center.x + translation.x, self.center.y + translation.y);
    nextCenter.x = MAX(r, MIN(parent.bounds.size.width - r, nextCenter.x));
    nextCenter.y = MAX(r, MIN(parent.bounds.size.height - r, nextCenter.y));
    self.center = nextCenter;
    [pan setTranslation:CGPointZero inView:parent];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (self.onMoved) {
            self.onMoved(self);
        }
    }
}

- (void)handleTap {
    if (self.onTapped) {
        self.onTapped(self);
    }
}

- (void)animateTapPulse {
    UIView *ripple = [[UIView alloc] initWithFrame:self.bounds];
    ripple.layer.cornerRadius = self.bounds.size.width / 2.0;
    ripple.layer.borderWidth = 2.0;
    ripple.layer.borderColor = [UIColor colorWithRed:0.25 green:0.95 blue:0.55 alpha:0.95].CGColor;
    ripple.backgroundColor = [UIColor colorWithRed:0.25 green:0.95 blue:0.55 alpha:0.22];
    ripple.userInteractionEnabled = NO;
    [self addSubview:ripple];

    [UIView animateWithDuration:0.20 animations:^{
        ripple.transform = CGAffineTransformMakeScale(1.5, 1.5);
        ripple.alpha = 0.0;
    } completion:^(BOOL finished) {
        [ripple removeFromSuperview];
    }];
}

@end

#pragma mark - Main Overlay Manager

@interface CobyAutoClickOverlay ()

@property (nonatomic, strong) CobyPassthroughWindow *overlayWindow;
@property (nonatomic, strong) UIView *containerView;

// Vertical Android-style floating sidebar & collapsed pill
@property (nonatomic, strong) UIView *controlBar;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *eyeButton;
@property (nonatomic, strong) UIButton *minimizedButton;
@property (nonatomic, assign) BOOL isMinimized;
@property (nonatomic, assign) BOOL targetsHidden;
@property (nonatomic, assign) BOOL hasPositionedSidebar;

// Global Settings Modal (landscape-safe scroll)
@property (nonatomic, strong) UIView *settingsPanel;
@property (nonatomic, strong) UIScrollView *settingsScroll;
@property (nonatomic, strong) UILabel *intervalValueLabel;
@property (nonatomic, strong) UISlider *intervalSlider;
@property (nonatomic, strong) UILabel *holdValueLabel;
@property (nonatomic, strong) UISlider *holdSlider;
@property (nonatomic, strong) UISwitch *antiDetectSwitch;
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UISegmentedControl *loopsSegment;
@property (nonatomic, strong) UISegmentedControl *sizeSegment;

// Per-Target Editor Popup (tap a target circle like Android Auto Clicker)
@property (nonatomic, strong) UIView *targetEditorPanel;
@property (nonatomic, strong) UILabel *editorTitleLabel;
@property (nonatomic, strong) UILabel *editorDelayLabel;
@property (nonatomic, strong) UISlider *editorDelaySlider;
@property (nonatomic, strong) UILabel *editorHoldLabel;
@property (nonatomic, strong) UISlider *editorHoldSlider;
@property (nonatomic, weak) CobyTargetMarkerView *editingMarker;

// State
@property (nonatomic, strong) NSMutableArray<CobyTargetMarkerView *> *targetMarkers;
@property (nonatomic, assign, readwrite) BOOL isRunning;
@property (nonatomic, assign) NSUInteger runToken;
@property (nonatomic, assign) NSInteger currentTargetIdx;
@property (nonatomic, assign) NSInteger completedLoops;

// Global Settings values
@property (nonatomic, assign) NSInteger intervalMs;
@property (nonatomic, assign) NSInteger holdMs;
@property (nonatomic, assign) BOOL antiDetectEnabled;
@property (nonatomic, assign) BOOL simultaneousMode;
@property (nonatomic, assign) NSInteger maxLoops;   // 0 = infinite
@property (nonatomic, assign) NSInteger targetSizeIdx; // 0=32pt, 1=38pt, 2=46pt

@end

@implementation CobyAutoClickOverlay

+ (instancetype)shared {
    static CobyAutoClickOverlay *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CobyAutoClickOverlay alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _targetMarkers = [NSMutableArray array];
        [self loadSettings];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleAppDidEnterBackground)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
    }
    return self;
}

- (void)handleAppDidEnterBackground {
    if (self.isRunning) {
        [self stopClicking];
    }
}

- (CGFloat)currentTargetDiameter {
    switch (self.targetSizeIdx) {
        case 0: return 32.0;
        case 2: return 46.0;
        default: return 38.0;
    }
}

#pragma mark - Persistence

- (void)loadSettings {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.intervalMs = [ud objectForKey:kCobyIntervalKey] ? [ud integerForKey:kCobyIntervalKey] : 150;
    self.holdMs = [ud objectForKey:kCobyHoldKey] ? [ud integerForKey:kCobyHoldKey] : 30;
    self.antiDetectEnabled = [ud objectForKey:kCobyAntiDetectKey] ? [ud boolForKey:kCobyAntiDetectKey] : YES;
    self.simultaneousMode = [ud boolForKey:kCobySimultaneousKey];
    self.maxLoops = [ud integerForKey:kCobyMaxLoopsKey];
    self.targetSizeIdx = [ud objectForKey:kCobyTargetSizeKey] ? [ud integerForKey:kCobyTargetSizeKey] : 1;
}

- (void)saveSettings {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:self.intervalMs forKey:kCobyIntervalKey];
    [ud setInteger:self.holdMs forKey:kCobyHoldKey];
    [ud setBool:self.antiDetectEnabled forKey:kCobyAntiDetectKey];
    [ud setBool:self.simultaneousMode forKey:kCobySimultaneousKey];
    [ud setInteger:self.maxLoops forKey:kCobyMaxLoopsKey];
    [ud setInteger:self.targetSizeIdx forKey:kCobyTargetSizeKey];
    [ud synchronize];
}

- (void)saveTargets {
    CGSize boundsSize = self.containerView.bounds.size;
    if (boundsSize.width <= 0 || boundsSize.height <= 0) return;

    NSMutableArray<NSDictionary *> *serialized = [NSMutableArray array];
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        [serialized addObject:@{
            @"rx": @(marker.center.x / boundsSize.width),
            @"ry": @(marker.center.y / boundsSize.height),
            @"delay": @(marker.delayMs),
            @"hold": @(marker.holdMs)
        }];
    }
    [[NSUserDefaults standardUserDefaults] setObject:serialized forKey:kCobyTargetsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)restoreTargets {
    CGSize boundsSize = self.containerView.bounds.size;
    if (boundsSize.width <= 0 || boundsSize.height <= 0) return;

    NSArray<NSDictionary *> *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kCobyTargetsKey];
    if (saved.count > 0) {
        for (id item in saved) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *dict = (NSDictionary *)item;
            CGFloat rx = [dict[@"rx"] doubleValue];
            CGFloat ry = [dict[@"ry"] doubleValue];
            if (rx > 0.0 && rx < 1.0 && ry > 0.0 && ry < 1.0) {
                CobyTargetMarkerView *m = [self addTargetAtPoint:CGPointMake(rx * boundsSize.width, ry * boundsSize.height) save:NO];
                m.delayMs = [dict[@"delay"] integerValue];
                m.holdMs = [dict[@"hold"] integerValue];
            }
        }
    }
    if (self.targetMarkers.count == 0) {
        [self addTargetAtPoint:CGPointMake(boundsSize.width * 0.5, boundsSize.height * 0.5) save:NO];
    }
}

#pragma mark - Installation & Rotation Handling

- (nullable UIWindowScene *)activeWindowScene API_AVAILABLE(ios(13.0)) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (void)installIfNeeded {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self installIfNeeded];
        });
        return;
    }

    if (self.overlayWindow) {
        self.overlayWindow.hidden = NO;
        return;
    }

    @try {
        CobyPassthroughWindow *window = nil;
        if (@available(iOS 13.0, *)) {
            UIWindowScene *scene = [self activeWindowScene];
            if (!scene) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self installIfNeeded];
                });
                return;
            }
            window = [[CobyPassthroughWindow alloc] initWithWindowScene:scene];
            window.frame = scene.coordinateSpace.bounds;
        } else {
            window = [[CobyPassthroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }

        window.windowLevel = UIWindowLevelAlert + 100.0;
        window.backgroundColor = [UIColor clearColor];

        CobyOverlayRootViewController *rootVC = [[CobyOverlayRootViewController alloc] init];
        rootVC.view.backgroundColor = [UIColor clearColor];

        __weak typeof(self) weakSelf = self;
        rootVC.onBoundsChanged = ^(CGSize newSize) {
            [weakSelf handleContainerBoundsChanged:newSize];
        };

        window.rootViewController = rootVC;
        window.passthroughRootView = rootVC.view;

        self.overlayWindow = window;
        self.containerView = rootVC.view;

        [self buildControlBar];
        [self buildMinimizedButton];
        [self buildSettingsPanel];
        [self buildTargetEditorPanel];

        window.hidden = NO;

        // Position everything cleanly once initial bounds are available
        [self handleContainerBoundsChanged:self.containerView.bounds.size];
        [self restoreTargets];
    } @catch (NSException *exception) {
        // Never crash host game
    }
}

- (void)handleContainerBoundsChanged:(CGSize)size {
    if (size.width <= 0 || size.height <= 0) return;

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = self.containerView.safeAreaInsets;
    }

    CGFloat barW = self.controlBar.bounds.size.width;
    CGFloat barH = self.controlBar.bounds.size.height;

    if (!self.hasPositionedSidebar) {
        self.hasPositionedSidebar = YES;
        CGFloat x = MAX(8.0, safe.left + 6.0);
        CGFloat y = MAX(10.0, (size.height - barH) / 2.0);
        self.controlBar.frame = CGRectMake(x, y, barW, barH);
        self.minimizedButton.frame = CGRectMake(x, MAX(12.0, (size.height - 42.0) / 2.0), 42.0, 42.0);
    } else {
        // Clamp existing control bar & minimized button inside new landscape/portrait bounds
        CGPoint c = self.controlBar.center;
        c.x = MAX(barW / 2.0 + 4.0, MIN(size.width - barW / 2.0 - 4.0, c.x));
        c.y = MAX(barH / 2.0 + 6.0, MIN(size.height - barH / 2.0 - 6.0, c.y));
        self.controlBar.center = c;

        CGPoint mc = self.minimizedButton.center;
        mc.x = MAX(24.0, MIN(size.width - 24.0, mc.x));
        mc.y = MAX(24.0, MIN(size.height - 24.0, mc.y));
        self.minimizedButton.center = mc;
    }

    // Keep Settings Panel centered and landscape-safe
    CGFloat panelW = MIN(320.0, size.width - 28.0);
    CGFloat panelH = MIN(310.0, size.height - 24.0);
    self.settingsPanel.frame = CGRectMake((size.width - panelW) / 2.0,
                                          (size.height - panelH) / 2.0,
                                          panelW,
                                          panelH);
    self.settingsScroll.frame = CGRectMake(0, 42.0, panelW, panelH - 42.0);
    self.settingsScroll.contentSize = CGSizeMake(panelW, 304.0);

    // Keep Per-Target Editor centered and landscape-safe
    CGFloat edW = MIN(290.0, size.width - 28.0);
    CGFloat edH = MIN(220.0, size.height - 24.0);
    self.targetEditorPanel.frame = CGRectMake((size.width - edW) / 2.0,
                                              (size.height - edH) / 2.0,
                                              edW,
                                              edH);

    // Clamp all target markers inside new bounds
    CGFloat r = [self currentTargetDiameter] / 2.0;
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        CGPoint pt = marker.center;
        pt.x = MAX(r, MIN(size.width - r, pt.x));
        pt.y = MAX(r, MIN(size.height - r, pt.y));
        marker.center = pt;
    }
}

#pragma mark - UI Construction (Android Auto Clicker Vertical Sidebar)

- (UIButton *)makeSidebarButtonWithSymbol:(NSString *)symbol fallback:(NSString *)fallback tint:(UIColor *)tint action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(0, 0, 36, 36);
    btn.tintColor = tint;
    btn.layer.cornerRadius = 18.0;
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];

    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
        UIImage *img = [UIImage systemImageNamed:symbol withConfiguration:cfg];
        if (img) {
            [btn setImage:img forState:UIControlStateNormal];
        } else {
            [btn setTitle:fallback forState:UIControlStateNormal];
        }
    } else {
        [btn setTitle:fallback forState:UIControlStateNormal];
    }

    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)buildControlBar {
    // Compact vertical sidebar: 46pt wide x 268pt tall (fits easily on any landscape iPhone!)
    CGFloat barW = 46.0;
    CGFloat barH = 268.0;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(8, 50, barW, barH)];
    bar.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:0.86];
    bar.layer.cornerRadius = 23.0;
    bar.layer.borderWidth = 1.0;
    bar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    bar.layer.shadowColor = [UIColor blackColor].CGColor;
    bar.layer.shadowOpacity = 0.40;
    bar.layer.shadowRadius = 8.0;
    bar.layer.shadowOffset = CGSizeMake(0, 3);

    // 1. Play / Pause
    self.playButton = [self makeSidebarButtonWithSymbol:@"play.fill"
                                               fallback:@"▶"
                                                   tint:[UIColor colorWithRed:0.20 green:0.85 blue:1.0 alpha:1.0]
                                                 action:@selector(togglePlayStop)];
    self.playButton.frame = CGRectMake(5, 8, 36, 36);
    self.playButton.backgroundColor = [UIColor colorWithRed:0.20 green:0.85 blue:1.0 alpha:0.18];
    [bar addSubview:self.playButton];

    // 2. Add target (+)
    UIButton *addBtn = [self makeSidebarButtonWithSymbol:@"plus"
                                                fallback:@"+"
                                                    tint:[UIColor colorWithRed:0.30 green:0.92 blue:0.55 alpha:1.0]
                                                  action:@selector(handleAddTarget)];
    addBtn.frame = CGRectMake(5, 49, 36, 36);
    [bar addSubview:addBtn];

    // 3. Remove last target (-)
    UIButton *removeBtn = [self makeSidebarButtonWithSymbol:@"minus"
                                                   fallback:@"−"
                                                       tint:[UIColor colorWithRed:1.0 green:0.60 blue:0.30 alpha:1.0]
                                                     action:@selector(handleRemoveTarget)];
    removeBtn.frame = CGRectMake(5, 90, 36, 36);
    [bar addSubview:removeBtn];

    // 4. Hide / Show targets (Eye icon like Android Auto Clicker)
    self.eyeButton = [self makeSidebarButtonWithSymbol:@"eye.fill"
                                              fallback:@"👁"
                                                  tint:[UIColor colorWithWhite:0.92 alpha:1.0]
                                                action:@selector(toggleTargetsVisibility)];
    self.eyeButton.frame = CGRectMake(5, 131, 36, 36);
    [bar addSubview:self.eyeButton];

    // 5. Settings
    UIButton *settingsBtn = [self makeSidebarButtonWithSymbol:@"gearshape.fill"
                                                     fallback:@"⚙"
                                                         tint:[UIColor whiteColor]
                                                       action:@selector(toggleSettingsPanel)];
    settingsBtn.frame = CGRectMake(5, 172, 36, 36);
    [bar addSubview:settingsBtn];

    // 6. Collapse sidebar
    UIButton *minBtn = [self makeSidebarButtonWithSymbol:@"chevron.up.chevron.down"
                                                fallback:@"–"
                                                    tint:[UIColor colorWithWhite:0.75 alpha:1.0]
                                                  action:@selector(toggleMinimize)];
    minBtn.frame = CGRectMake(5, 213, 36, 36);
    [bar addSubview:minBtn];

    // Subtle bottom drag grip
    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(14, 256, 18, 3.5)];
    grip.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    grip.layer.cornerRadius = 1.75;
    [bar addSubview:grip];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleBarPan:)];
    [bar addGestureRecognizer:pan];

    [self.containerView addSubview:bar];
    self.controlBar = bar;
}

- (void)buildMinimizedButton {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(10, 120, 42, 42);
    btn.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:0.86];
    btn.layer.cornerRadius = 21.0;
    btn.layer.borderWidth = 1.5;
    btn.layer.borderColor = [UIColor colorWithRed:0.25 green:0.78 blue:1.0 alpha:0.9].CGColor;
    btn.tintColor = [UIColor whiteColor];
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
        [btn setImage:[UIImage systemImageNamed:@"hand.tap.fill" withConfiguration:cfg] forState:UIControlStateNormal];
    } else {
        [btn setTitle:@"C" forState:UIControlStateNormal];
    }
    btn.hidden = YES;
    [btn addTarget:self action:@selector(toggleMinimize) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleMinimizedPan:)];
    [btn addGestureRecognizer:pan];

    [self.containerView addSubview:btn];
    self.minimizedButton = btn;
}

- (void)buildSettingsPanel {
    CGFloat w = 320.0;
    CGFloat h = 300.0;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(20, 20, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.14 alpha:0.96];
    panel.layer.cornerRadius = 16.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    panel.layer.shadowColor = [UIColor blackColor].CGColor;
    panel.layer.shadowOpacity = 0.55;
    panel.layer.shadowRadius = 14.0;
    panel.hidden = YES;

    // Header
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, 220, 24)];
    title.text = @"Cài đặt Auto Click";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:15];
    [panel addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(w - 40, 6, 32, 32);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [closeBtn addTarget:self action:@selector(toggleSettingsPanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    // Scrollable body (critical for short landscape screens!)
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 42, w, h - 42)];
    scroll.showsVerticalScrollIndicator = YES;
    [panel addSubview:scroll];
    self.settingsScroll = scroll;

    CGFloat cw = w - 28.0;

    // 1. Default Interval
    self.intervalValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, cw, 18)];
    self.intervalValueLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.intervalValueLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [scroll addSubview:self.intervalValueLabel];

    self.intervalSlider = [[UISlider alloc] initWithFrame:CGRectMake(14, 26, cw, 26)];
    self.intervalSlider.minimumValue = 30;
    self.intervalSlider.maximumValue = 2000;
    self.intervalSlider.value = (float)self.intervalMs;
    self.intervalSlider.minimumTrackTintColor = [UIColor colorWithRed:0.20 green:0.78 blue:1.0 alpha:1.0];
    [self.intervalSlider addTarget:self action:@selector(intervalChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.intervalSlider];

    // 2. Default Hold
    self.holdValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 58, cw, 18)];
    self.holdValueLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.holdValueLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [scroll addSubview:self.holdValueLabel];

    self.holdSlider = [[UISlider alloc] initWithFrame:CGRectMake(14, 78, cw, 26)];
    self.holdSlider.minimumValue = 15;
    self.holdSlider.maximumValue = 300;
    self.holdSlider.value = (float)self.holdMs;
    self.holdSlider.minimumTrackTintColor = [UIColor colorWithRed:0.25 green:0.90 blue:0.55 alpha:1.0];
    [self.holdSlider addTarget:self action:@selector(holdChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.holdSlider];

    // 3. Anti-detect switch
    UILabel *antiLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 114, cw - 60, 26)];
    antiLabel.text = @"Ngẫu nhiên (±ms, ±px)";
    antiLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    antiLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [scroll addSubview:antiLabel];

    self.antiDetectSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 65, 112, 51, 31)];
    self.antiDetectSwitch.on = self.antiDetectEnabled;
    self.antiDetectSwitch.onTintColor = [UIColor colorWithRed:0.20 green:0.78 blue:1.0 alpha:1.0];
    [self.antiDetectSwitch addTarget:self action:@selector(antiDetectChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.antiDetectSwitch];

    // 4. Multi-point mode
    UILabel *modeLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 152, 76, 24)];
    modeLabel.text = @"Chế độ:";
    modeLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    modeLabel.font = [UIFont systemFontOfSize:12];
    [scroll addSubview:modeLabel];

    self.modeSegment = [[UISegmentedControl alloc] initWithItems:@[@"Tuần tự", @"Đồng thời"]];
    self.modeSegment.frame = CGRectMake(92, 150, w - 106, 28);
    self.modeSegment.selectedSegmentIndex = self.simultaneousMode ? 1 : 0;
    [self.modeSegment addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.modeSegment];

    // 5. Loop count
    UILabel *loopLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 188, 76, 24)];
    loopLabel.text = @"Vòng lặp:";
    loopLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    loopLabel.font = [UIFont systemFontOfSize:12];
    [scroll addSubview:loopLabel];

    self.loopsSegment = [[UISegmentedControl alloc] initWithItems:@[@"∞", @"50", @"200", @"1000"]];
    self.loopsSegment.frame = CGRectMake(92, 186, w - 106, 28);
    self.loopsSegment.selectedSegmentIndex = [self segmentIndexForLoops:self.maxLoops];
    [self.loopsSegment addTarget:self action:@selector(loopsChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.loopsSegment];

    // 6. Target circle size (Small / Medium / Large)
    UILabel *sizeLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 224, 76, 24)];
    sizeLabel.text = @"Cỡ tâm:";
    sizeLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    sizeLabel.font = [UIFont systemFontOfSize:12];
    [scroll addSubview:sizeLabel];

    self.sizeSegment = [[UISegmentedControl alloc] initWithItems:@[@"Nhỏ", @"Vừa", @"Lớn"]];
    self.sizeSegment.frame = CGRectMake(92, 222, w - 106, 28);
    self.sizeSegment.selectedSegmentIndex = self.targetSizeIdx;
    [self.sizeSegment addTarget:self action:@selector(targetSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.sizeSegment];

    // Tip label
    UILabel *tip = [[UILabel alloc] initWithFrame:CGRectMake(14, 260, cw, 32)];
    tip.text = @"Mẹo: Chạm vào từng tâm (1, 2, 3...) để chỉnh độ trễ hoặc xóa riêng điểm đó.";
    tip.textColor = [UIColor colorWithWhite:0.60 alpha:1.0];
    tip.font = [UIFont systemFontOfSize:11];
    tip.numberOfLines = 2;
    [scroll addSubview:tip];

    scroll.contentSize = CGSizeMake(w, 304.0);

    [self updateSettingsLabels];
    [self.containerView addSubview:panel];
    self.settingsPanel = panel;
}

- (void)buildTargetEditorPanel {
    CGFloat w = 290.0;
    CGFloat h = 216.0;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(20, 20, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.14 alpha:0.96];
    panel.layer.cornerRadius = 16.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.35 green:0.80 blue:1.0 alpha:0.35].CGColor;
    panel.layer.shadowColor = [UIColor blackColor].CGColor;
    panel.layer.shadowOpacity = 0.55;
    panel.layer.shadowRadius = 12.0;
    panel.hidden = YES;

    self.editorTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, 200, 24)];
    self.editorTitleLabel.textColor = [UIColor whiteColor];
    self.editorTitleLabel.font = [UIFont boldSystemFontOfSize:15];
    [panel addSubview:self.editorTitleLabel];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(w - 40, 6, 32, 32);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [closeBtn addTarget:self action:@selector(closeTargetEditor) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    CGFloat cw = w - 28.0;

    self.editorDelayLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 44, cw, 18)];
    self.editorDelayLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.editorDelayLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [panel addSubview:self.editorDelayLabel];

    self.editorDelaySlider = [[UISlider alloc] initWithFrame:CGRectMake(14, 64, cw, 26)];
    self.editorDelaySlider.minimumValue = 0; // 0 = use global
    self.editorDelaySlider.maximumValue = 3000;
    self.editorDelaySlider.minimumTrackTintColor = [UIColor colorWithRed:0.20 green:0.78 blue:1.0 alpha:1.0];
    [self.editorDelaySlider addTarget:self action:@selector(editorDelayChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.editorDelaySlider];

    self.editorHoldLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 98, cw, 18)];
    self.editorHoldLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.editorHoldLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [panel addSubview:self.editorHoldLabel];

    self.editorHoldSlider = [[UISlider alloc] initWithFrame:CGRectMake(14, 118, cw, 26)];
    self.editorHoldSlider.minimumValue = 0; // 0 = use global
    self.editorHoldSlider.maximumValue = 500;
    self.editorHoldSlider.minimumTrackTintColor = [UIColor colorWithRed:0.25 green:0.90 blue:0.55 alpha:1.0];
    [self.editorHoldSlider addTarget:self action:@selector(editorHoldChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.editorHoldSlider];

    UIButton *deleteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    deleteBtn.frame = CGRectMake(14, 162, (cw - 10) / 2.0, 36);
    deleteBtn.backgroundColor = [UIColor colorWithRed:1.0 green:0.28 blue:0.32 alpha:0.22];
    deleteBtn.layer.cornerRadius = 10.0;
    [deleteBtn setTitle:@"Xóa điểm này" forState:UIControlStateNormal];
    [deleteBtn setTitleColor:[UIColor colorWithRed:1.0 green:0.42 blue:0.45 alpha:1.0] forState:UIControlStateNormal];
    deleteBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [deleteBtn addTarget:self action:@selector(deleteEditingTarget) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:deleteBtn];

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    doneBtn.frame = CGRectMake(14 + (cw - 10) / 2.0 + 10, 162, (cw - 10) / 2.0, 36);
    doneBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.58 blue:1.0 alpha:0.9];
    doneBtn.layer.cornerRadius = 10.0;
    [doneBtn setTitle:@"Xong" forState:UIControlStateNormal];
    [doneBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [doneBtn addTarget:self action:@selector(closeTargetEditor) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:doneBtn];

    [self.containerView addSubview:panel];
    self.targetEditorPanel = panel;
}

- (NSInteger)segmentIndexForLoops:(NSInteger)loops {
    if (loops == 50) return 1;
    if (loops == 200) return 2;
    if (loops == 1000) return 3;
    return 0;
}

- (void)updateSettingsLabels {
    self.intervalValueLabel.text = [NSString stringWithFormat:@"Độ trễ mặc định: %ld ms (%.1f click/s)",
                                    (long)self.intervalMs, 1000.0 / MAX(1, self.intervalMs)];
    self.holdValueLabel.text = [NSString stringWithFormat:@"Giữ chạm mặc định: %ld ms", (long)self.holdMs];
}

- (void)updateEditorLabels {
    if (!self.editingMarker) return;
    self.editorTitleLabel.text = [NSString stringWithFormat:@"Điểm mục tiêu #%ld", (long)self.editingMarker.targetIndex];
    if (self.editingMarker.delayMs <= 0) {
        self.editorDelayLabel.text = [NSString stringWithFormat:@"Độ trễ sau khi bấm: Mặc định (%ld ms)", (long)self.intervalMs];
    } else {
        self.editorDelayLabel.text = [NSString stringWithFormat:@"Độ trễ sau khi bấm: %ld ms", (long)self.editingMarker.delayMs];
    }
    if (self.editingMarker.holdMs <= 0) {
        self.editorHoldLabel.text = [NSString stringWithFormat:@"Thời gian giữ chạm: Mặc định (%ld ms)", (long)self.holdMs];
    } else {
        self.editorHoldLabel.text = [NSString stringWithFormat:@"Thời gian giữ chạm: %ld ms", (long)self.editingMarker.holdMs];
    }
}

#pragma mark - Gestures & Actions

- (void)handleBarPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.containerView];
    CGPoint next = CGPointMake(self.controlBar.center.x + t.x, self.controlBar.center.y + t.y);
    CGFloat halfW = self.controlBar.bounds.size.width / 2.0;
    CGFloat halfH = self.controlBar.bounds.size.height / 2.0;
    next.x = MAX(halfW + 4, MIN(self.containerView.bounds.size.width - halfW - 4, next.x));
    next.y = MAX(halfH + 6, MIN(self.containerView.bounds.size.height - halfH - 6, next.y));
    self.controlBar.center = next;
    [pan setTranslation:CGPointZero inView:self.containerView];
}

- (void)handleMinimizedPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.containerView];
    CGPoint next = CGPointMake(self.minimizedButton.center.x + t.x, self.minimizedButton.center.y + t.y);
    next.x = MAX(24, MIN(self.containerView.bounds.size.width - 24, next.x));
    next.y = MAX(24, MIN(self.containerView.bounds.size.height - 24, next.y));
    self.minimizedButton.center = next;
    [pan setTranslation:CGPointZero inView:self.containerView];
}

- (CobyTargetMarkerView *)addTargetAtPoint:(CGPoint)point save:(BOOL)shouldSave {
    NSInteger idx = (NSInteger)self.targetMarkers.count + 1;
    CobyTargetMarkerView *marker = [[CobyTargetMarkerView alloc] initWithIndex:idx
                                                                        center:point
                                                                      diameter:[self currentTargetDiameter]];
    __weak typeof(self) weakSelf = self;
    marker.onMoved = ^(CobyTargetMarkerView *m) {
        [weakSelf saveTargets];
    };
    marker.onTapped = ^(CobyTargetMarkerView *m) {
        [weakSelf openTargetEditorForMarker:m];
    };
    marker.userInteractionEnabled = !self.isRunning;
    marker.hidden = (self.isMinimized || self.targetsHidden);
    [self.containerView insertSubview:marker belowSubview:self.controlBar];
    [self.targetMarkers addObject:marker];
    if (shouldSave) {
        [self saveTargets];
    }
    return marker;
}

- (void)reindexTargets {
    for (NSInteger i = 0; i < (NSInteger)self.targetMarkers.count; i++) {
        self.targetMarkers[i].targetIndex = i + 1;
    }
}

- (void)handleAddTarget {
    if (self.targetMarkers.count >= 20) return;
    if (self.targetsHidden) {
        [self toggleTargetsVisibility];
    }
    CGRect b = self.containerView.bounds;
    CGFloat offset = (self.targetMarkers.count % 5) * 24.0;
    CGPoint pt = CGPointMake(MIN(b.size.width - 40, CGRectGetMidX(b) + offset - 40),
                             MIN(b.size.height - 40, CGRectGetMidY(b) + offset - 40));
    [self addTargetAtPoint:pt save:YES];
}

- (void)handleRemoveTarget {
    if (self.targetMarkers.count <= 1) return;
    CobyTargetMarkerView *last = self.targetMarkers.lastObject;
    if (self.editingMarker == last) {
        [self closeTargetEditor];
    }
    [last removeFromSuperview];
    [self.targetMarkers removeLastObject];
    [self saveTargets];
}

- (void)toggleTargetsVisibility {
    self.targetsHidden = !self.targetsHidden;
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.hidden = (self.isMinimized || self.targetsHidden);
    }
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
        NSString *sym = self.targetsHidden ? @"eye.slash.fill" : @"eye.fill";
        [self.eyeButton setImage:[UIImage systemImageNamed:sym withConfiguration:cfg] forState:UIControlStateNormal];
    }
    self.eyeButton.tintColor = self.targetsHidden
        ? [UIColor colorWithWhite:0.50 alpha:1.0]
        : [UIColor colorWithWhite:0.92 alpha:1.0];
}

- (void)toggleSettingsPanel {
    self.targetEditorPanel.hidden = YES;
    self.settingsPanel.hidden = !self.settingsPanel.hidden;
    if (!self.settingsPanel.hidden) {
        [self.containerView bringSubviewToFront:self.settingsPanel];
    }
}

- (void)openTargetEditorForMarker:(CobyTargetMarkerView *)marker {
    if (self.isRunning) return;
    self.settingsPanel.hidden = YES;
    self.editingMarker = marker;
    self.editorDelaySlider.value = (float)marker.delayMs;
    self.editorHoldSlider.value = (float)marker.holdMs;
    [self updateEditorLabels];
    self.targetEditorPanel.hidden = NO;
    [self.containerView bringSubviewToFront:self.targetEditorPanel];
}

- (void)closeTargetEditor {
    self.targetEditorPanel.hidden = YES;
    self.editingMarker = nil;
}

- (void)editorDelayChanged:(UISlider *)slider {
    if (!self.editingMarker) return;
    NSInteger val = ((NSInteger)slider.value / 10) * 10;
    self.editingMarker.delayMs = (val < 30) ? 0 : val;
    [self updateEditorLabels];
    [self saveTargets];
}

- (void)editorHoldChanged:(UISlider *)slider {
    if (!self.editingMarker) return;
    NSInteger val = ((NSInteger)slider.value / 5) * 5;
    self.editingMarker.holdMs = (val < 15) ? 0 : val;
    [self updateEditorLabels];
    [self saveTargets];
}

- (void)deleteEditingTarget {
    if (!self.editingMarker || self.targetMarkers.count <= 1) {
        [self closeTargetEditor];
        return;
    }
    CobyTargetMarkerView *target = self.editingMarker;
    [self closeTargetEditor];
    [target removeFromSuperview];
    [self.targetMarkers removeObject:target];
    [self reindexTargets];
    [self saveTargets];
}

- (void)toggleMinimize {
    self.isMinimized = !self.isMinimized;
    self.controlBar.hidden = self.isMinimized;
    self.minimizedButton.hidden = !self.isMinimized;
    if (self.isMinimized) {
        self.settingsPanel.hidden = YES;
        self.targetEditorPanel.hidden = YES;
        self.minimizedButton.layer.borderColor = self.isRunning
            ? [UIColor colorWithRed:1.0 green:0.32 blue:0.36 alpha:0.95].CGColor
            : [UIColor colorWithRed:0.25 green:0.78 blue:1.0 alpha:0.9].CGColor;
    }
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.hidden = (self.isMinimized || self.targetsHidden);
    }
}

- (void)intervalChanged:(UISlider *)slider {
    self.intervalMs = ((NSInteger)slider.value / 10) * 10;
    [self updateSettingsLabels];
    [self saveSettings];
}

- (void)holdChanged:(UISlider *)slider {
    self.holdMs = ((NSInteger)slider.value / 5) * 5;
    [self updateSettingsLabels];
    [self saveSettings];
}

- (void)antiDetectChanged:(UISwitch *)sw {
    self.antiDetectEnabled = sw.on;
    [self saveSettings];
}

- (void)modeChanged:(UISegmentedControl *)seg {
    self.simultaneousMode = (seg.selectedSegmentIndex == 1);
    [self saveSettings];
}

- (void)loopsChanged:(UISegmentedControl *)seg {
    switch (seg.selectedSegmentIndex) {
        case 1: self.maxLoops = 50; break;
        case 2: self.maxLoops = 200; break;
        case 3: self.maxLoops = 1000; break;
        default: self.maxLoops = 0; break;
    }
    [self saveSettings];
}

- (void)targetSizeChanged:(UISegmentedControl *)seg {
    self.targetSizeIdx = seg.selectedSegmentIndex;
    CGFloat d = [self currentTargetDiameter];
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        [marker applyDiameter:d];
    }
    [self saveSettings];
}

#pragma mark - Auto-Click Loop Engine

- (void)togglePlayStop {
    if (self.isRunning) {
        [self stopClicking];
    } else {
        [self startClicking];
    }
}

- (void)startClicking {
    if (self.isRunning || self.targetMarkers.count == 0) return;

    self.isRunning = YES;
    self.runToken += 1;
    self.currentTargetIdx = 0;
    self.completedLoops = 0;
    self.settingsPanel.hidden = YES;
    self.targetEditorPanel.hidden = YES;

    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.userInteractionEnabled = NO;
        marker.alpha = 0.45;
    }

    [self updatePlayButtonAppearance];
    [self scheduleNextStepWithToken:self.runToken delayMs:50];
}

- (void)stopClicking {
    if (!self.isRunning) return;

    self.isRunning = NO;
    self.runToken += 1;

    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.userInteractionEnabled = YES;
        marker.alpha = 1.0;
    }

    [self updatePlayButtonAppearance];
}

- (void)updatePlayButtonAppearance {
    if (self.isRunning) {
        UIColor *red = [UIColor colorWithRed:1.0 green:0.35 blue:0.35 alpha:1.0];
        self.playButton.tintColor = red;
        self.playButton.backgroundColor = [red colorWithAlphaComponent:0.22];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
            [self.playButton setImage:[UIImage systemImageNamed:@"pause.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        } else {
            [self.playButton setTitle:@"⏸" forState:UIControlStateNormal];
        }
        self.minimizedButton.layer.borderColor = red.CGColor;
    } else {
        UIColor *blue = [UIColor colorWithRed:0.20 green:0.85 blue:1.0 alpha:1.0];
        self.playButton.tintColor = blue;
        self.playButton.backgroundColor = [blue colorWithAlphaComponent:0.18];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
            [self.playButton setImage:[UIImage systemImageNamed:@"play.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        } else {
            [self.playButton setTitle:@"▶" forState:UIControlStateNormal];
        }
        self.minimizedButton.layer.borderColor = blue.CGColor;
    }
}

- (CGPoint)jitteredPoint:(CGPoint)basePoint {
    if (!self.antiDetectEnabled) return basePoint;
    CGFloat dx = ((CGFloat)arc4random_uniform(7)) - 3.0; // -3..+3 px
    CGFloat dy = ((CGFloat)arc4random_uniform(7)) - 3.0;
    return CGPointMake(basePoint.x + dx, basePoint.y + dy);
}

- (NSInteger)jitteredDelayMs:(NSInteger)baseMs {
    NSInteger base = MAX(30, baseMs);
    if (!self.antiDetectEnabled) return base;
    NSInteger jitterRange = MIN(25, base / 4);
    if (jitterRange <= 0) return base;
    NSInteger delta = (NSInteger)arc4random_uniform((uint32_t)(jitterRange * 2 + 1)) - jitterRange;
    return MAX(25, base + delta);
}

- (void)scheduleNextStepWithToken:(NSUInteger)token delayMs:(NSInteger)delayMs {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delayMs * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.isRunning || self.runToken != token) return;
        if (self.targetMarkers.count == 0) {
            [self stopClicking];
            return;
        }

        NSInteger nextDelayBase = self.intervalMs;

        if (self.simultaneousMode) {
            for (CobyTargetMarkerView *marker in self.targetMarkers) {
                CGPoint pt = [self jitteredPoint:marker.center];
                NSInteger hold = (marker.holdMs > 0) ? marker.holdMs : self.holdMs;
                if (!marker.hidden) {
                    [marker animateTapPulse];
                }
                [CobyTouchSimulator simulateTapAtScreenPoint:pt
                                              holdDurationMs:hold
                                             excludingWindow:self.overlayWindow
                                                  completion:nil];
            }
            self.completedLoops += 1;
        } else {
            if (self.currentTargetIdx >= (NSInteger)self.targetMarkers.count) {
                self.currentTargetIdx = 0;
            }
            CobyTargetMarkerView *marker = self.targetMarkers[self.currentTargetIdx];
            CGPoint pt = [self jitteredPoint:marker.center];
            NSInteger hold = (marker.holdMs > 0) ? marker.holdMs : self.holdMs;
            nextDelayBase = (marker.delayMs > 0) ? marker.delayMs : self.intervalMs;

            if (!marker.hidden) {
                [marker animateTapPulse];
            }
            [CobyTouchSimulator simulateTapAtScreenPoint:pt
                                          holdDurationMs:hold
                                         excludingWindow:self.overlayWindow
                                              completion:nil];

            self.currentTargetIdx += 1;
            if (self.currentTargetIdx >= (NSInteger)self.targetMarkers.count) {
                self.currentTargetIdx = 0;
                self.completedLoops += 1;
            }
        }

        if (self.maxLoops > 0 && self.completedLoops >= self.maxLoops) {
            [self stopClicking];
            return;
        }

        [self scheduleNextStepWithToken:token delayMs:[self jitteredDelayMs:nextDelayBase]];
    });
}

@end
