#import "CobyAutoClickOverlay.h"
#import "CobyTouchSimulator.h"
#import <QuartzCore/QuartzCore.h>

static NSString * const kCobyTargetsKey      = @"CobyAutoClick_Targets_v1";
static NSString * const kCobyIntervalKey     = @"CobyAutoClick_IntervalMs_v1";
static NSString * const kCobyHoldKey         = @"CobyAutoClick_HoldMs_v1";
static NSString * const kCobyAntiDetectKey   = @"CobyAutoClick_AntiDetect_v1";
static NSString * const kCobySimultaneousKey = @"CobyAutoClick_Simultaneous_v1";
static NSString * const kCobyMaxLoopsKey     = @"CobyAutoClick_MaxLoops_v1";

#pragma mark - Passthrough Window & Root VC

@interface CobyOverlayRootViewController : UIViewController
@end

@implementation CobyOverlayRootViewController

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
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

#pragma mark - Draggable Click Target Marker

@interface CobyTargetMarkerView : UIView
@property (nonatomic, assign) NSInteger targetIndex;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) UIView *centerDot;
@property (nonatomic, copy) void (^onMoved)(CobyTargetMarkerView *marker);
@end

@implementation CobyTargetMarkerView

- (instancetype)initWithIndex:(NSInteger)index center:(CGPoint)center {
    self = [super initWithFrame:CGRectMake(0, 0, 44, 44)];
    if (self) {
        _targetIndex = index;
        self.center = center;
        self.backgroundColor = [UIColor colorWithRed:0.06 green:0.55 blue:0.98 alpha:0.28];
        self.layer.cornerRadius = 22.0;
        self.layer.borderWidth = 2.0;
        self.layer.borderColor = [UIColor colorWithRed:0.20 green:0.75 blue:1.0 alpha:0.95].CGColor;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius = 4.0;
        self.layer.shadowOffset = CGSizeMake(0, 2);

        // Crosshair lines
        UIView *hLine = [[UIView alloc] initWithFrame:CGRectMake(6, 21.5, 32, 1)];
        hLine.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.45];
        hLine.userInteractionEnabled = NO;
        [self addSubview:hLine];

        UIView *vLine = [[UIView alloc] initWithFrame:CGRectMake(21.5, 6, 1, 32)];
        vLine.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.45];
        vLine.userInteractionEnabled = NO;
        [self addSubview:vLine];

        // Exact center dot
        _centerDot = [[UIView alloc] initWithFrame:CGRectMake(19, 19, 6, 6)];
        _centerDot.backgroundColor = [UIColor colorWithRed:1.0 green:0.28 blue:0.34 alpha:1.0];
        _centerDot.layer.cornerRadius = 3.0;
        _centerDot.userInteractionEnabled = NO;
        [self addSubview:_centerDot];

        // Number badge at top-right
        _indexLabel = [[UILabel alloc] initWithFrame:CGRectMake(26, -4, 20, 20)];
        _indexLabel.backgroundColor = [UIColor colorWithRed:0.06 green:0.48 blue:0.95 alpha:0.95];
        _indexLabel.textColor = [UIColor whiteColor];
        _indexLabel.font = [UIFont boldSystemFontOfSize:11];
        _indexLabel.textAlignment = NSTextAlignmentCenter;
        _indexLabel.layer.cornerRadius = 10.0;
        _indexLabel.layer.masksToBounds = YES;
        _indexLabel.text = [NSString stringWithFormat:@"%ld", (long)index];
        _indexLabel.userInteractionEnabled = NO;
        [self addSubview:_indexLabel];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];
    }
    return self;
}

- (void)setTargetIndex:(NSInteger)targetIndex {
    _targetIndex = targetIndex;
    self.indexLabel.text = [NSString stringWithFormat:@"%ld", (long)targetIndex];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *parent = self.superview;
    if (!parent) return;

    CGPoint translation = [pan translationInView:parent];
    CGPoint nextCenter = CGPointMake(self.center.x + translation.x, self.center.y + translation.y);
    nextCenter.x = MAX(22.0, MIN(parent.bounds.size.width - 22.0, nextCenter.x));
    nextCenter.y = MAX(22.0, MIN(parent.bounds.size.height - 22.0, nextCenter.y));
    self.center = nextCenter;
    [pan setTranslation:CGPointZero inView:parent];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (self.onMoved) {
            self.onMoved(self);
        }
    }
}

- (void)animateTapPulse {
    UIView *ripple = [[UIView alloc] initWithFrame:self.bounds];
    ripple.layer.cornerRadius = self.bounds.size.width / 2.0;
    ripple.layer.borderWidth = 2.5;
    ripple.layer.borderColor = [UIColor colorWithRed:0.25 green:0.95 blue:0.55 alpha:0.95].CGColor;
    ripple.backgroundColor = [UIColor colorWithRed:0.25 green:0.95 blue:0.55 alpha:0.25];
    ripple.userInteractionEnabled = NO;
    [self addSubview:ripple];

    [UIView animateWithDuration:0.22 animations:^{
        ripple.transform = CGAffineTransformMakeScale(1.6, 1.6);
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

// Floating control bar & minimized pill
@property (nonatomic, strong) UIView *controlBar;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *minimizedButton;
@property (nonatomic, strong) UILabel *countBadgeLabel;
@property (nonatomic, assign) BOOL isMinimized;

// Settings panel
@property (nonatomic, strong) UIView *settingsPanel;
@property (nonatomic, strong) UILabel *intervalValueLabel;
@property (nonatomic, strong) UISlider *intervalSlider;
@property (nonatomic, strong) UILabel *holdValueLabel;
@property (nonatomic, strong) UISlider *holdSlider;
@property (nonatomic, strong) UISwitch *antiDetectSwitch;
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UISegmentedControl *loopsSegment;

// State
@property (nonatomic, strong) NSMutableArray<CobyTargetMarkerView *> *targetMarkers;
@property (nonatomic, assign, readwrite) BOOL isRunning;
@property (nonatomic, assign) NSUInteger runToken;
@property (nonatomic, assign) NSInteger currentTargetIdx;
@property (nonatomic, assign) NSInteger completedLoops;
@property (nonatomic, assign) NSInteger totalClicks;

// Settings values
@property (nonatomic, assign) NSInteger intervalMs;
@property (nonatomic, assign) NSInteger holdMs;
@property (nonatomic, assign) BOOL antiDetectEnabled;
@property (nonatomic, assign) BOOL simultaneousMode;
@property (nonatomic, assign) NSInteger maxLoops; // 0 = infinite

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

#pragma mark - Persistence

- (void)loadSettings {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.intervalMs = [ud objectForKey:kCobyIntervalKey] ? [ud integerForKey:kCobyIntervalKey] : 150;
    self.holdMs = [ud objectForKey:kCobyHoldKey] ? [ud integerForKey:kCobyHoldKey] : 30;
    self.antiDetectEnabled = [ud objectForKey:kCobyAntiDetectKey] ? [ud boolForKey:kCobyAntiDetectKey] : YES;
    self.simultaneousMode = [ud boolForKey:kCobySimultaneousKey];
    self.maxLoops = [ud integerForKey:kCobyMaxLoopsKey];
}

- (void)saveSettings {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:self.intervalMs forKey:kCobyIntervalKey];
    [ud setInteger:self.holdMs forKey:kCobyHoldKey];
    [ud setBool:self.antiDetectEnabled forKey:kCobyAntiDetectKey];
    [ud setBool:self.simultaneousMode forKey:kCobySimultaneousKey];
    [ud setInteger:self.maxLoops forKey:kCobyMaxLoopsKey];
    [ud synchronize];
}

- (void)saveTargets {
    NSMutableArray<NSString *> *serialized = [NSMutableArray array];
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        [serialized addObject:NSStringFromCGPoint(marker.center)];
    }
    [[NSUserDefaults standardUserDefaults] setObject:serialized forKey:kCobyTargetsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)restoreTargets {
    NSArray<NSString *> *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kCobyTargetsKey];
    if (saved.count > 0) {
        for (NSString *ptStr in saved) {
            CGPoint pt = CGPointFromString(ptStr);
            if (pt.x > 0 && pt.y > 0) {
                [self addTargetAtPoint:pt save:NO];
            }
        }
    }
    if (self.targetMarkers.count == 0) {
        CGRect bounds = self.containerView.bounds;
        [self addTargetAtPoint:CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)) save:NO];
    }
}

#pragma mark - Installation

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

    CobyPassthroughWindow *window = nil;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = [self activeWindowScene];
        if (!scene) {
            // Scene not ready yet; retry shortly
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self installIfNeeded];
            });
            return;
        }
        window = [[CobyPassthroughWindow alloc] initWithWindowScene:scene];
    } else {
        window = [[CobyPassthroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }

    window.windowLevel = UIWindowLevelAlert + 100.0;
    window.backgroundColor = [UIColor clearColor];

    CobyOverlayRootViewController *rootVC = [[CobyOverlayRootViewController alloc] init];
    rootVC.view.backgroundColor = [UIColor clearColor];
    window.rootViewController = rootVC;
    window.passthroughRootView = rootVC.view;

    self.overlayWindow = window;
    self.containerView = rootVC.view;

    [self buildControlBar];
    [self buildMinimizedButton];
    [self buildSettingsPanel];
    [self restoreTargets];

    window.hidden = NO;
}

#pragma mark - UI Construction

- (UIButton *)makeBarButtonWithSymbol:(NSString *)symbol fallbackTitle:(NSString *)fallback tint:(UIColor *)tint action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(0, 0, 38, 38);
    btn.tintColor = tint;
    btn.layer.cornerRadius = 19.0;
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
    CGFloat barW = 248.0;
    CGFloat barH = 50.0;
    CGFloat safeTop = 58.0;
    CGFloat startX = MAX(12.0, (self.containerView.bounds.size.width - barW) / 2.0);

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(startX, safeTop, barW, barH)];
    bar.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:0.90];
    bar.layer.cornerRadius = 25.0;
    bar.layer.borderWidth = 1.0;
    bar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    bar.layer.shadowColor = [UIColor blackColor].CGColor;
    bar.layer.shadowOpacity = 0.45;
    bar.layer.shadowRadius = 10.0;
    bar.layer.shadowOffset = CGSizeMake(0, 4);

    // Drag handle
    UIView *handle = [[UIView alloc] initWithFrame:CGRectMake(10, 15, 4, 20)];
    handle.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    handle.layer.cornerRadius = 2.0;
    [bar addSubview:handle];

    self.playButton = [self makeBarButtonWithSymbol:@"play.fill"
                                      fallbackTitle:@"▶"
                                               tint:[UIColor colorWithRed:0.22 green:0.90 blue:0.48 alpha:1.0]
                                             action:@selector(togglePlayStop)];
    self.playButton.frame = CGRectMake(20, 6, 38, 38);
    self.playButton.backgroundColor = [UIColor colorWithRed:0.22 green:0.90 blue:0.48 alpha:0.18];
    [bar addSubview:self.playButton];

    UIButton *addBtn = [self makeBarButtonWithSymbol:@"plus"
                                       fallbackTitle:@"+"
                                                tint:[UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0]
                                              action:@selector(handleAddTarget)];
    addBtn.frame = CGRectMake(64, 6, 38, 38);
    [bar addSubview:addBtn];

    UIButton *removeBtn = [self makeBarButtonWithSymbol:@"minus"
                                          fallbackTitle:@"−"
                                                   tint:[UIColor colorWithRed:1.0 green:0.62 blue:0.30 alpha:1.0]
                                                 action:@selector(handleRemoveTarget)];
    removeBtn.frame = CGRectMake(108, 6, 38, 38);
    [bar addSubview:removeBtn];

    UIButton *settingsBtn = [self makeBarButtonWithSymbol:@"gearshape.fill"
                                            fallbackTitle:@"⚙"
                                                     tint:[UIColor whiteColor]
                                                   action:@selector(toggleSettingsPanel)];
    settingsBtn.frame = CGRectMake(152, 6, 38, 38);
    [bar addSubview:settingsBtn];

    UIButton *minBtn = [self makeBarButtonWithSymbol:@"eye.slash.fill"
                                       fallbackTitle:@"–"
                                                tint:[UIColor colorWithWhite:0.78 alpha:1.0]
                                              action:@selector(toggleMinimize)];
    minBtn.frame = CGRectMake(196, 6, 38, 38);
    [bar addSubview:minBtn];

    // Live click counter badge on top-left of bar
    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(16, -12, 62, 18)];
    badge.backgroundColor = [UIColor colorWithRed:0.06 green:0.48 blue:0.95 alpha:0.95];
    badge.textColor = [UIColor whiteColor];
    badge.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightBold];
    badge.textAlignment = NSTextAlignmentCenter;
    badge.layer.cornerRadius = 9.0;
    badge.layer.masksToBounds = YES;
    badge.text = @"COBY 0";
    [bar addSubview:badge];
    self.countBadgeLabel = badge;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleBarPan:)];
    [bar addGestureRecognizer:pan];

    [self.containerView addSubview:bar];
    self.controlBar = bar;
}

- (void)buildMinimizedButton {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(14, 120, 44, 44);
    btn.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:0.86];
    btn.layer.cornerRadius = 22.0;
    btn.layer.borderWidth = 1.5;
    btn.layer.borderColor = [UIColor colorWithRed:0.25 green:0.75 blue:1.0 alpha:0.9].CGColor;
    [btn setTitle:@"C" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    btn.hidden = YES;
    [btn addTarget:self action:@selector(toggleMinimize) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleMinimizedPan:)];
    [btn addGestureRecognizer:pan];

    [self.containerView addSubview:btn];
    self.minimizedButton = btn;
}

- (void)buildSettingsPanel {
    CGFloat w = 290.0;
    CGFloat h = 304.0;
    CGFloat x = MAX(12.0, (self.containerView.bounds.size.width - w) / 2.0);
    CGFloat y = 122.0;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(x, y, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.14 alpha:0.95];
    panel.layer.cornerRadius = 18.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
    panel.layer.shadowColor = [UIColor blackColor].CGColor;
    panel.layer.shadowOpacity = 0.5;
    panel.layer.shadowRadius = 14.0;
    panel.hidden = YES;

    // Header
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, 200, 24)];
    title.text = @"Cài đặt Coby AutoClick";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:15];
    [panel addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(w - 42, 8, 32, 32);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [closeBtn addTarget:self action:@selector(toggleSettingsPanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    // Interval slider
    self.intervalValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 46, w - 32, 20)];
    self.intervalValueLabel.textColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    self.intervalValueLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [panel addSubview:self.intervalValueLabel];

    self.intervalSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, 68, w - 32, 26)];
    self.intervalSlider.minimumValue = 30;
    self.intervalSlider.maximumValue = 2000;
    self.intervalSlider.value = (float)self.intervalMs;
    self.intervalSlider.minimumTrackTintColor = [UIColor colorWithRed:0.20 green:0.75 blue:1.0 alpha:1.0];
    [self.intervalSlider addTarget:self action:@selector(intervalChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.intervalSlider];

    // Hold duration slider
    self.holdValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 100, w - 32, 20)];
    self.holdValueLabel.textColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    self.holdValueLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [panel addSubview:self.holdValueLabel];

    self.holdSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, 122, w - 32, 26)];
    self.holdSlider.minimumValue = 15;
    self.holdSlider.maximumValue = 300;
    self.holdSlider.value = (float)self.holdMs;
    self.holdSlider.minimumTrackTintColor = [UIColor colorWithRed:0.25 green:0.90 blue:0.55 alpha:1.0];
    [self.holdSlider addTarget:self action:@selector(holdChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.holdSlider];

    // Anti-detect switch
    UILabel *antiLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 158, 195, 28)];
    antiLabel.text = @"Ngẫu nhiên (±ms, ±px)";
    antiLabel.textColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    antiLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [panel addSubview:antiLabel];

    self.antiDetectSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 68, 156, 51, 31)];
    self.antiDetectSwitch.on = self.antiDetectEnabled;
    self.antiDetectSwitch.onTintColor = [UIColor colorWithRed:0.20 green:0.75 blue:1.0 alpha:1.0];
    [self.antiDetectSwitch addTarget:self action:@selector(antiDetectChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.antiDetectSwitch];

    // Multi-point mode
    UILabel *modeLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 196, 100, 22)];
    modeLabel.text = @"Chế độ:";
    modeLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    modeLabel.font = [UIFont systemFontOfSize:12];
    [panel addSubview:modeLabel];

    self.modeSegment = [[UISegmentedControl alloc] initWithItems:@[@"Tuần tự", @"Đồng thời"]];
    self.modeSegment.frame = CGRectMake(92, 193, w - 108, 28);
    self.modeSegment.selectedSegmentIndex = self.simultaneousMode ? 1 : 0;
    [self.modeSegment addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.modeSegment];

    // Max loops
    UILabel *loopLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 232, 100, 22)];
    loopLabel.text = @"Vòng lặp:";
    loopLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    loopLabel.font = [UIFont systemFontOfSize:12];
    [panel addSubview:loopLabel];

    self.loopsSegment = [[UISegmentedControl alloc] initWithItems:@[@"∞", @"50", @"200", @"1000"]];
    self.loopsSegment.frame = CGRectMake(92, 229, w - 108, 28);
    self.loopsSegment.selectedSegmentIndex = [self segmentIndexForLoops:self.maxLoops];
    [self.loopsSegment addTarget:self action:@selector(loopsChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.loopsSegment];

    // Reset counter button
    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    resetBtn.frame = CGRectMake(16, 266, w - 32, 28);
    resetBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    resetBtn.layer.cornerRadius = 8.0;
    [resetBtn setTitle:@"Đặt lại bộ đếm click" forState:UIControlStateNormal];
    [resetBtn setTitleColor:[UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    resetBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [resetBtn addTarget:self action:@selector(resetCounter) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:resetBtn];

    [self updateSettingsLabels];
    [self.containerView addSubview:panel];
    self.settingsPanel = panel;
}

- (NSInteger)segmentIndexForLoops:(NSInteger)loops {
    if (loops == 50) return 1;
    if (loops == 200) return 2;
    if (loops == 1000) return 3;
    return 0;
}

- (void)updateSettingsLabels {
    self.intervalValueLabel.text = [NSString stringWithFormat:@"Tốc độ click: %ld ms (%.1f click/s)",
                                    (long)self.intervalMs, 1000.0 / MAX(1, self.intervalMs)];
    self.holdValueLabel.text = [NSString stringWithFormat:@"Giữ chạm: %ld ms", (long)self.holdMs];
}

#pragma mark - Gestures & Actions

- (void)handleBarPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.containerView];
    CGPoint next = CGPointMake(self.controlBar.center.x + t.x, self.controlBar.center.y + t.y);
    CGFloat halfW = self.controlBar.bounds.size.width / 2.0;
    CGFloat halfH = self.controlBar.bounds.size.height / 2.0;
    next.x = MAX(halfW + 6, MIN(self.containerView.bounds.size.width - halfW - 6, next.x));
    next.y = MAX(halfH + 24, MIN(self.containerView.bounds.size.height - halfH - 12, next.y));
    self.controlBar.center = next;
    [pan setTranslation:CGPointZero inView:self.containerView];
}

- (void)handleMinimizedPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.containerView];
    CGPoint next = CGPointMake(self.minimizedButton.center.x + t.x, self.minimizedButton.center.y + t.y);
    next.x = MAX(24, MIN(self.containerView.bounds.size.width - 24, next.x));
    next.y = MAX(44, MIN(self.containerView.bounds.size.height - 24, next.y));
    self.minimizedButton.center = next;
    [pan setTranslation:CGPointZero inView:self.containerView];
}

- (void)addTargetAtPoint:(CGPoint)point save:(BOOL)shouldSave {
    NSInteger idx = (NSInteger)self.targetMarkers.count + 1;
    CobyTargetMarkerView *marker = [[CobyTargetMarkerView alloc] initWithIndex:idx center:point];
    __weak typeof(self) weakSelf = self;
    marker.onMoved = ^(CobyTargetMarkerView *m) {
        [weakSelf saveTargets];
    };
    marker.userInteractionEnabled = !self.isRunning;
    marker.hidden = self.isMinimized;
    [self.containerView insertSubview:marker belowSubview:self.controlBar];
    [self.targetMarkers addObject:marker];
    if (shouldSave) {
        [self saveTargets];
    }
}

- (void)handleAddTarget {
    if (self.targetMarkers.count >= 20) return;
    CGRect b = self.containerView.bounds;
    CGFloat offset = (self.targetMarkers.count % 5) * 26.0;
    CGPoint pt = CGPointMake(MIN(b.size.width - 40, CGRectGetMidX(b) + offset - 40),
                             MIN(b.size.height - 60, CGRectGetMidY(b) + offset - 40));
    [self addTargetAtPoint:pt save:YES];
}

- (void)handleRemoveTarget {
    if (self.targetMarkers.count <= 1) return;
    CobyTargetMarkerView *last = self.targetMarkers.lastObject;
    [last removeFromSuperview];
    [self.targetMarkers removeLastObject];
    [self saveTargets];
}

- (void)toggleSettingsPanel {
    self.settingsPanel.hidden = !self.settingsPanel.hidden;
    if (!self.settingsPanel.hidden) {
        [self.containerView bringSubviewToFront:self.settingsPanel];
    }
}

- (void)toggleMinimize {
    self.isMinimized = !self.isMinimized;
    self.controlBar.hidden = self.isMinimized;
    self.minimizedButton.hidden = !self.isMinimized;
    if (self.isMinimized) {
        self.settingsPanel.hidden = YES;
        self.minimizedButton.layer.borderColor = self.isRunning
            ? [UIColor colorWithRed:1.0 green:0.32 blue:0.36 alpha:0.95].CGColor
            : [UIColor colorWithRed:0.25 green:0.75 blue:1.0 alpha:0.9].CGColor;
    }
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.hidden = self.isMinimized;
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

- (void)resetCounter {
    self.totalClicks = 0;
    self.countBadgeLabel.text = @"COBY 0";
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

    // Lock markers so synthetic touches pass straight through them
    for (CobyTargetMarkerView *marker in self.targetMarkers) {
        marker.userInteractionEnabled = NO;
        marker.alpha = 0.65;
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
        UIColor *red = [UIColor colorWithRed:1.0 green:0.32 blue:0.36 alpha:1.0];
        self.playButton.tintColor = red;
        self.playButton.backgroundColor = [red colorWithAlphaComponent:0.22];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
            [self.playButton setImage:[UIImage systemImageNamed:@"stop.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        } else {
            [self.playButton setTitle:@"■" forState:UIControlStateNormal];
        }
        self.minimizedButton.layer.borderColor = red.CGColor;
    } else {
        UIColor *green = [UIColor colorWithRed:0.22 green:0.90 blue:0.48 alpha:1.0];
        self.playButton.tintColor = green;
        self.playButton.backgroundColor = [green colorWithAlphaComponent:0.18];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
            [self.playButton setImage:[UIImage systemImageNamed:@"play.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        } else {
            [self.playButton setTitle:@"▶" forState:UIControlStateNormal];
        }
        self.minimizedButton.layer.borderColor = [UIColor colorWithRed:0.25 green:0.75 blue:1.0 alpha:0.9].CGColor;
    }
}

- (CGPoint)jitteredPoint:(CGPoint)basePoint {
    if (!self.antiDetectEnabled) return basePoint;
    CGFloat dx = ((CGFloat)arc4random_uniform(9)) - 4.0; // -4..+4 px
    CGFloat dy = ((CGFloat)arc4random_uniform(9)) - 4.0;
    return CGPointMake(basePoint.x + dx, basePoint.y + dy);
}

- (NSInteger)nextIntervalMs {
    NSInteger base = MAX(30, self.intervalMs);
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

        if (self.simultaneousMode) {
            for (CobyTargetMarkerView *marker in self.targetMarkers) {
                CGPoint pt = [self jitteredPoint:marker.center];
                [marker animateTapPulse];
                [CobyTouchSimulator simulateTapAtScreenPoint:pt
                                              holdDurationMs:self.holdMs
                                             excludingWindow:self.overlayWindow
                                                  completion:nil];
                self.totalClicks += 1;
            }
            self.completedLoops += 1;
        } else {
            if (self.currentTargetIdx >= (NSInteger)self.targetMarkers.count) {
                self.currentTargetIdx = 0;
            }
            CobyTargetMarkerView *marker = self.targetMarkers[self.currentTargetIdx];
            CGPoint pt = [self jitteredPoint:marker.center];
            [marker animateTapPulse];
            [CobyTouchSimulator simulateTapAtScreenPoint:pt
                                          holdDurationMs:self.holdMs
                                         excludingWindow:self.overlayWindow
                                              completion:nil];
            self.totalClicks += 1;

            self.currentTargetIdx += 1;
            if (self.currentTargetIdx >= (NSInteger)self.targetMarkers.count) {
                self.currentTargetIdx = 0;
                self.completedLoops += 1;
            }
        }

        self.countBadgeLabel.text = [NSString stringWithFormat:@"COBY %ld", (long)self.totalClicks];

        if (self.maxLoops > 0 && self.completedLoops >= self.maxLoops) {
            [self stopClicking];
            return;
        }

        [self scheduleNextStepWithToken:token delayMs:[self nextIntervalMs]];
    });
}

@end
