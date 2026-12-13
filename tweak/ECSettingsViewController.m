//
//  ECSettingsViewController.m
//  EcouteLyrics
//

#import "ECSettingsViewController.h"

#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>  // button corner radius
#import <math.h>                   // roundf

#import "ECLyricsController.h"
#import "ECSyncedLyricsView.h"

static UIFont *ECSettingsFont(CGFloat size, BOOL bold)
{
    UIFont *font = [UIFont fontWithName:(bold ? @"Helvetica-Bold" : @"Helvetica")
                                   size:size];
    if (font == nil) {
        font = bold ? [UIFont boldSystemFontOfSize:size]
                    : [UIFont systemFontOfSize:size];
    }
    return font;
}

static UILabel *ECSettingsLabel(CGRect frame, UIFont *font, UIColor *color)
{
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.backgroundColor = [UIColor clearColor];
    label.opaque = NO;
    label.font = font;
    label.textColor = color;
    return label;
}

@interface ECSettingsViewController ()

- (void)buildInterface;
- (UISlider *)addSliderRowAtY:(CGFloat)titleY
                       sliderY:(CGFloat)sliderY
                         title:(NSString *)title
                         value:(UILabel **)valueOut
                           min:(CGFloat)min
                           max:(CGFloat)max
                         start:(CGFloat)start
                       padding:(CGFloat)padding
                        action:(SEL)action;
- (UIButton *)buttonWithFrame:(CGRect)frame title:(NSString *)title action:(SEL)action;

- (void)fontSliderChanged:(UISlider *)slider;
- (void)opacitySliderChanged:(UISlider *)slider;
- (void)pauseSliderChanged:(UISlider *)slider;

- (void)offsetDownTapped:(id)sender;
- (void)offsetUpTapped:(id)sender;
- (void)offsetResetTapped:(id)sender;
- (void)doneTapped:(id)sender;

- (void)updateValueLabels;
- (void)updateOffsetLabel;

@end

@implementation ECSettingsViewController
{
    UISlider *_fontSlider;
    UISlider *_opacitySlider;
    UISlider *_pauseSlider;

    UILabel *_fontValueLabel;
    UILabel *_opacityValueLabel;
    UILabel *_pauseValueLabel;

    UILabel *_offsetTrackLabel;
    UILabel *_offsetValueLabel;
}

+ (void)presentFromViewController:(UIViewController *)vc
{
    if (vc == nil || vc.presentedViewController != nil) {
        return;
    }

    ECSettingsViewController *settings = [[ECSettingsViewController alloc] init];
    settings.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
    settings.modalPresentationStyle = UIModalPresentationFullScreen;
    [vc presentViewController:settings animated:YES completion:NULL];
}

#pragma mark - Lifecycle

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.07f alpha:1.0f];
    [self buildInterface];
    [self updateValueLabels];
    [self updateOffsetLabel];
}

- (NSUInteger)supportedInterfaceOrientations
{
    return UIInterfaceOrientationMaskPortrait;
}

- (BOOL)shouldAutorotate
{
    return NO;
}

#pragma mark - Interface

- (void)buildInterface
{
    UIView *root = self.view;
    CGFloat width = CGRectGetWidth(root.bounds);
    if (width < 1.0f) {
        width = 320.0f;
    }
    CGFloat side = 16.0f;
    CGFloat contentWidth = width - 2.0f * side;
    CGFloat buttonGap = 12.0f;

    // Header ------------------------------------------------------------
    UILabel *title = ECSettingsLabel(CGRectMake(side, 24.0f, contentWidth - 76.0f, 30.0f),
                                     ECSettingsFont(20.0f, YES), [UIColor whiteColor]);
    title.text = @"Lyrics Settings";
    [root addSubview:title];

    UIButton *done = [self buttonWithFrame:CGRectMake(width - side - 64.0f, 22.0f, 64.0f, 34.0f)
                                     title:@"Done"
                                    action:@selector(doneTapped:)];
    [root addSubview:done];

    UIView *headerSeparator = [[UIView alloc] initWithFrame:CGRectMake(side, 64.0f, contentWidth, 1.0f)];
    headerSeparator.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.12f];
    [root addSubview:headerSeparator];

    // Sliders -----------------------------------------------------------
    UILabel *fontValueLabel = nil;
    _fontSlider = [self addSliderRowAtY:78.0f
                                sliderY:100.0f
                                  title:@"Font Size"
                                  value:&fontValueLabel
                                    min:14.0f
                                    max:26.0f
                                  start:[ECSyncedLyricsView preferredFontSize]
                                padding:side
                                 action:@selector(fontSliderChanged:)];
    _fontValueLabel = fontValueLabel;

    UILabel *opacityValueLabel = nil;
    _opacitySlider = [self addSliderRowAtY:140.0f
                                   sliderY:162.0f
                                     title:@"Background Opacity"
                                     value:&opacityValueLabel
                                       min:0.20f
                                       max:0.95f
                                     start:[ECSyncedLyricsView preferredBackgroundOpacity]
                                   padding:side
                                    action:@selector(opacitySliderChanged:)];
    _opacityValueLabel = opacityValueLabel;

    UILabel *pauseValueLabel = nil;
    _pauseSlider = [self addSliderRowAtY:202.0f
                                 sliderY:224.0f
                                   title:@"Auto-scroll Pause"
                                   value:&pauseValueLabel
                                     min:2.0f
                                     max:10.0f
                                   start:(CGFloat)[ECSyncedLyricsView preferredAutoScrollPause]
                                 padding:side
                                  action:@selector(pauseSliderChanged:)];
    _pauseValueLabel = pauseValueLabel;

    UIView *offsetSeparator = [[UIView alloc] initWithFrame:CGRectMake(side, 254.0f, contentWidth, 1.0f)];
    offsetSeparator.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.12f];
    [root addSubview:offsetSeparator];

    // Sync offset -------------------------------------------------------
    _offsetTrackLabel = ECSettingsLabel(CGRectMake(side, 264.0f, contentWidth - 118.0f, 20.0f),
                                        ECSettingsFont(13.0f, NO),
                                        [UIColor colorWithWhite:1.0f alpha:0.65f]);
    _offsetTrackLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [root addSubview:_offsetTrackLabel];

    _offsetValueLabel = ECSettingsLabel(CGRectMake(width - side - 104.0f, 258.0f, 104.0f, 30.0f),
                                        ECSettingsFont(22.0f, YES), [UIColor whiteColor]);
    _offsetValueLabel.textAlignment = NSTextAlignmentRight;
    [root addSubview:_offsetValueLabel];

    CGFloat buttonWidth = (contentWidth - 2.0f * buttonGap) / 3.0f;
    CGFloat buttonY = 298.0f;
    CGFloat buttonHeight = 40.0f;

    UIButton *offsetDown = [self buttonWithFrame:CGRectMake(side, buttonY, buttonWidth, buttonHeight)
                                           title:@"-0.5"
                                          action:@selector(offsetDownTapped:)];
    [root addSubview:offsetDown];

    UIButton *offsetReset = [self buttonWithFrame:CGRectMake(side + buttonWidth + buttonGap, buttonY,
                                                             buttonWidth, buttonHeight)
                                            title:@"Reset"
                                           action:@selector(offsetResetTapped:)];
    [root addSubview:offsetReset];

    UIButton *offsetUp = [self buttonWithFrame:CGRectMake(side + 2.0f * (buttonWidth + buttonGap), buttonY,
                                                           buttonWidth, buttonHeight)
                                         title:@"+0.5"
                                        action:@selector(offsetUpTapped:)];
    [root addSubview:offsetUp];

    UILabel *footnote = ECSettingsLabel(CGRectMake(side, 350.0f, contentWidth, 34.0f),
                                        ECSettingsFont(11.0f, NO),
                                        [UIColor colorWithWhite:1.0f alpha:0.45f]);
    footnote.numberOfLines = 2;
    footnote.text = @"Shift the lyrics for this track only.\nRange -5.0 s to +5.0 s.";
    [root addSubview:footnote];
}

// Builds one title + value + slider row and returns the slider. `valueOut` is
// optional and receives the right-aligned live value label.
- (UISlider *)addSliderRowAtY:(CGFloat)titleY
                       sliderY:(CGFloat)sliderY
                         title:(NSString *)title
                         value:(UILabel **)valueOut
                           min:(CGFloat)min
                           max:(CGFloat)max
                         start:(CGFloat)start
                       padding:(CGFloat)padding
                        action:(SEL)action
{
    UIView *root = self.view;
    CGFloat width = CGRectGetWidth(root.bounds);
    if (width < 1.0f) {
        width = 320.0f;
    }
    CGFloat contentWidth = width - 2.0f * padding;

    UILabel *titleLabel = ECSettingsLabel(CGRectMake(padding, titleY, contentWidth - 96.0f, 18.0f),
                                          ECSettingsFont(14.0f, NO),
                                          [UIColor colorWithWhite:1.0f alpha:0.85f]);
    titleLabel.text = title;
    [root addSubview:titleLabel];

    UILabel *valueLabel = ECSettingsLabel(CGRectMake(width - padding - 90.0f, titleY, 90.0f, 18.0f),
                                          ECSettingsFont(14.0f, YES), [UIColor whiteColor]);
    valueLabel.textAlignment = NSTextAlignmentRight;
    [root addSubview:valueLabel];
    if (valueOut != NULL) {
        *valueOut = valueLabel;
    }

    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(padding, sliderY, contentWidth, 24.0f)];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = start;
    slider.continuous = YES;
    slider.minimumTrackTintColor = [UIColor colorWithWhite:0.85f alpha:1.0f];
    slider.maximumTrackTintColor = [UIColor colorWithWhite:0.30f alpha:1.0f];
    slider.thumbTintColor = [UIColor whiteColor];
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [root addSubview:slider];
    return slider;
}

- (UIButton *)buttonWithFrame:(CGRect)frame title:(NSString *)title action:(SEL)action
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = frame;
    button.backgroundColor = [UIColor colorWithWhite:0.22f alpha:1.0f];
    button.layer.cornerRadius = 8.0f;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = ECSettingsFont(15.0f, YES);
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

#pragma mark - Slider actions

- (void)fontSliderChanged:(UISlider *)slider
{
    CGFloat size = roundf(slider.value);
    slider.value = size;
    [[NSUserDefaults standardUserDefaults] setDouble:(double)size
                                             forKey:ECLFontSizeDefaultsKey];
    [[ECLyricsController sharedController] applySettings];
    [self updateValueLabels];
}

- (void)opacitySliderChanged:(UISlider *)slider
{
    CGFloat opacity = roundf(slider.value * 100.0f) / 100.0f;
    slider.value = opacity;
    [[NSUserDefaults standardUserDefaults] setDouble:(double)opacity
                                             forKey:ECLBackgroundOpacityDefaultsKey];
    [[ECLyricsController sharedController] applySettings];
    [self updateValueLabels];
}

- (void)pauseSliderChanged:(UISlider *)slider
{
    NSTimeInterval pause = roundf(slider.value * 2.0f) / 2.0f;
    slider.value = (float)pause;
    [[NSUserDefaults standardUserDefaults] setDouble:pause
                                             forKey:ECLAutoScrollPauseDefaultsKey];
    [[ECLyricsController sharedController] applySettings];
    [self updateValueLabels];
}

#pragma mark - Offset actions

- (void)offsetDownTapped:(id)sender
{
    ECLyricsController *controller = [ECLyricsController sharedController];
    [controller setCurrentOffset:[controller currentOffset] - 0.5];
    [self updateOffsetLabel];
}

- (void)offsetUpTapped:(id)sender
{
    ECLyricsController *controller = [ECLyricsController sharedController];
    [controller setCurrentOffset:[controller currentOffset] + 0.5];
    [self updateOffsetLabel];
}

- (void)offsetResetTapped:(id)sender
{
    [[ECLyricsController sharedController] resetCurrentOffset];
    [self updateOffsetLabel];
}

- (void)doneTapped:(id)sender
{
    [self dismissViewControllerAnimated:YES completion:NULL];
}

#pragma mark - Labels

- (void)updateValueLabels
{
    _fontValueLabel.text = [NSString stringWithFormat:@"%.0f pt", _fontSlider.value];
    _opacityValueLabel.text = [NSString stringWithFormat:@"%.0f%%",
                               roundf(_opacitySlider.value * 100.0f)];
    _pauseValueLabel.text = [NSString stringWithFormat:@"%.1f s", _pauseSlider.value];
}

- (void)updateOffsetLabel
{
    ECLyricsController *controller = [ECLyricsController sharedController];
    NSTimeInterval offset = [controller currentOffset];

    MPMediaItem *item = [[MPMusicPlayerController iPodMusicPlayer] nowPlayingItem];
    NSString *title = nil;
    if (item != nil) {
        id value = [item valueForProperty:MPMediaItemPropertyTitle];
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
            title = (NSString *)value;
        }
    }
    _offsetTrackLabel.text = (title != nil) ? title : @"No track playing";
    _offsetValueLabel.text = [NSString stringWithFormat:@"%+.1fs", offset];
}

@end
