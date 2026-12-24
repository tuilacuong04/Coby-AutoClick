#import "DemoViewController.h"

@interface DemoViewController ()
@property (nonatomic, strong) UILabel *totalCountLabel;
@property (nonatomic, strong) UILabel *cpsLabel;
@property (nonatomic, strong) UILabel *lastTapLabel;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *recentTapTimestamps;
@property (nonatomic, assign) NSInteger totalTaps;
@property (nonatomic, assign) NSInteger padACount;
@property (nonatomic, assign) NSInteger padBCount;
@property (nonatomic, assign) NSInteger padCCount;
@property (nonatomic, strong) UIButton *padAButton;
@property (nonatomic, strong) UIButton *padBButton;
@property (nonatomic, strong) UIButton *padCButton;
@end

@implementation DemoViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.recentTapTimestamps = [NSMutableArray array];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.10 alpha:1.0];

    [self setupUI];
}

- (void)setupUI {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.alignment = UIStackViewAlignmentFill;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:78],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-40]
    ]];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Coby AutoClick Test Lab";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:24];
    title.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:title];

    UILabel *subtitle = [[UILabel alloc] init];
    subtitle.text = @"Kéo tâm mục tiêu (1, 2, 3...) đặt lên các nút bên dưới rồi bấm ▶ trên thanh nổi để test AutoClick.";
    subtitle.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    subtitle.font = [UIFont systemFontOfSize:13];
    subtitle.numberOfLines = 0;
    subtitle.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:subtitle];

    // Stats card
    UIView *statsCard = [[UIView alloc] init];
    statsCard.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.18 alpha:1.0];
    statsCard.layer.cornerRadius = 16;
    statsCard.layer.borderWidth = 1;
    statsCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    UIStackView *statsStack = [[UIStackView alloc] init];
    statsStack.axis = UILayoutConstraintAxisVertical;
    statsStack.spacing = 6;
    statsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [statsCard addSubview:statsStack];

    [NSLayoutConstraint activateConstraints:@[
        [statsStack.topAnchor constraintEqualToAnchor:statsCard.topAnchor constant:16],
        [statsStack.bottomAnchor constraintEqualToAnchor:statsCard.bottomAnchor constant:-16],
        [statsStack.leadingAnchor constraintEqualToAnchor:statsCard.leadingAnchor constant:16],
        [statsStack.trailingAnchor constraintEqualToAnchor:statsCard.trailingAnchor constant:-16]
    ]];

    self.totalCountLabel = [[UILabel alloc] init];
    self.totalCountLabel.text = @"Tổng số click: 0";
    self.totalCountLabel.textColor = [UIColor colorWithRed:0.25 green:0.90 blue:0.55 alpha:1.0];
    self.totalCountLabel.font = [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightBold];
    self.totalCountLabel.textAlignment = NSTextAlignmentCenter;
    [statsStack addArrangedSubview:self.totalCountLabel];

    self.cpsLabel = [[UILabel alloc] init];
    self.cpsLabel.text = @"Tốc độ hiện tại: 0.0 click/giây";
    self.cpsLabel.textColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0];
    self.cpsLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
    self.cpsLabel.textAlignment = NSTextAlignmentCenter;
    [statsStack addArrangedSubview:self.cpsLabel];

    self.lastTapLabel = [[UILabel alloc] init];
    self.lastTapLabel.text = @"Chưa có lần chạm nào";
    self.lastTapLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.lastTapLabel.font = [UIFont systemFontOfSize:12];
    self.lastTapLabel.textAlignment = NSTextAlignmentCenter;
    [statsStack addArrangedSubview:self.lastTapLabel];

    [stack addArrangedSubview:statsCard];

    // 3 Target Pads
    self.padAButton = [self makePadButtonWithTitle:@"Mục tiêu A\n0"
                                             color:[UIColor colorWithRed:0.12 green:0.45 blue:0.95 alpha:1.0]
                                               tag:1];
    self.padBButton = [self makePadButtonWithTitle:@"Mục tiêu B\n0"
                                             color:[UIColor colorWithRed:0.55 green:0.28 blue:0.90 alpha:1.0]
                                               tag:2];
    self.padCButton = [self makePadButtonWithTitle:@"Mục tiêu C\n0"
                                             color:[UIColor colorWithRed:0.90 green:0.36 blue:0.28 alpha:1.0]
                                               tag:3];

    UIStackView *padRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.padAButton, self.padBButton, self.padCButton]];
    padRow.axis = UILayoutConstraintAxisHorizontal;
    padRow.distribution = UIStackViewDistributionFillEqually;
    padRow.spacing = 12;
    [padRow.heightAnchor constraintEqualToConstant:110].active = YES;
    [stack addArrangedSubview:padRow];

    // Reset button
    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    resetBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    resetBtn.layer.cornerRadius = 12;
    [resetBtn setTitle:@"Đặt lại bộ đếm test" forState:UIControlStateNormal];
    [resetBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    resetBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [resetBtn.heightAnchor constraintEqualToConstant:42].active = YES;
    [resetBtn addTarget:self action:@selector(resetStats) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:resetBtn];

    // ESign/KSign guide card
    UIView *guideCard = [[UIView alloc] init];
    guideCard.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:1.0];
    guideCard.layer.cornerRadius = 14;
    guideCard.layer.borderWidth = 1;
    guideCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    UILabel *guideLabel = [[UILabel alloc] init];
    guideLabel.translatesAutoresizingMaskIntoConstraints = NO;
    guideLabel.numberOfLines = 0;
    guideLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    guideLabel.font = [UIFont systemFontOfSize:12.5];
    guideLabel.text = @"Hướng dẫn Inject vào App/Game khác bằng ESign / KSign:\n"
                      @"1. Tải file CobyAutoClick.dylib và nhập vào ESign/KSign.\n"
                      @"2. Chọn file .ipa của app/game bạn muốn auto-click → Ký (Signature).\n"
                      @"3. Vào Thêm thư viện (Add Library / Inject Dylib) → chọn CobyAutoClick.dylib.\n"
                      @"4. Ký & Cài đặt lại app/game. Khi mở lên, thanh nổi Coby AutoClick sẽ tự động xuất hiện!";
    [guideCard addSubview:guideLabel];

    [NSLayoutConstraint activateConstraints:@[
        [guideLabel.topAnchor constraintEqualToAnchor:guideCard.topAnchor constant:14],
        [guideLabel.bottomAnchor constraintEqualToAnchor:guideCard.bottomAnchor constant:-14],
        [guideLabel.leadingAnchor constraintEqualToAnchor:guideCard.leadingAnchor constant:14],
        [guideLabel.trailingAnchor constraintEqualToAnchor:guideCard.trailingAnchor constant:-14]
    ]];

    [stack addArrangedSubview:guideCard];
}

- (UIButton *)makePadButtonWithTitle:(NSString *)title color:(UIColor *)color tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tag = tag;
    btn.backgroundColor = [color colorWithAlphaComponent:0.25];
    btn.layer.cornerRadius = 16;
    btn.layer.borderWidth = 1.5;
    btn.layer.borderColor = color.CGColor;
    btn.titleLabel.numberOfLines = 2;
    btn.titleLabel.textAlignment = NSTextAlignmentCenter;
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(handlePadTapped:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)handlePadTapped:(UIButton *)sender {
    self.totalTaps += 1;
    NSString *padName = @"";
    if (sender.tag == 1) {
        self.padACount += 1;
        padName = @"Mục tiêu A";
        [sender setTitle:[NSString stringWithFormat:@"Mục tiêu A\n%ld", (long)self.padACount] forState:UIControlStateNormal];
    } else if (sender.tag == 2) {
        self.padBCount += 1;
        padName = @"Mục tiêu B";
        [sender setTitle:[NSString stringWithFormat:@"Mục tiêu B\n%ld", (long)self.padBCount] forState:UIControlStateNormal];
    } else {
        self.padCCount += 1;
        padName = @"Mục tiêu C";
        [sender setTitle:[NSString stringWithFormat:@"Mục tiêu C\n%ld", (long)self.padCCount] forState:UIControlStateNormal];
    }

    // Visual feedback flash
    [UIView animateWithDuration:0.08 animations:^{
        sender.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.10 animations:^{
            sender.transform = CGAffineTransformIdentity;
        }];
    }];

    // Update CPS over last 1.0 second
    NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
    [self.recentTapTimestamps addObject:@(now)];
    while (self.recentTapTimestamps.count > 0 && (now - self.recentTapTimestamps.firstObject.doubleValue) > 1.0) {
        [self.recentTapTimestamps removeObjectAtIndex:0];
    }

    self.totalCountLabel.text = [NSString stringWithFormat:@"Tổng số click: %ld", (long)self.totalTaps];
    self.cpsLabel.text = [NSString stringWithFormat:@"Tốc độ hiện tại: %.1f click/giây", (double)self.recentTapTimestamps.count];
    self.lastTapLabel.text = [NSString stringWithFormat:@"Vừa bấm: %@ (#%ld)", padName, (long)self.totalTaps];
}

- (void)resetStats {
    self.totalTaps = 0;
    self.padACount = 0;
    self.padBCount = 0;
    self.padCCount = 0;
    [self.recentTapTimestamps removeAllObjects];

    self.totalCountLabel.text = @"Tổng số click: 0";
    self.cpsLabel.text = @"Tốc độ hiện tại: 0.0 click/giây";
    self.lastTapLabel.text = @"Đã đặt lại bộ đếm";
    [self.padAButton setTitle:@"Mục tiêu A\n0" forState:UIControlStateNormal];
    [self.padBButton setTitle:@"Mục tiêu B\n0" forState:UIControlStateNormal];
    [self.padCButton setTitle:@"Mục tiêu C\n0" forState:UIControlStateNormal];
}

@end
