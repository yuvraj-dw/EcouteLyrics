//
//  ECSyncedLyricsView.m
//  EcouteLyrics
//

#import "ECSyncedLyricsView.h"
#import "ECLyricsParser.h"

#import <math.h>  // ceilf, roundf, fabs

NSString *const ECLFontSizeDefaultsKey = @"ECLFontSize";
NSString *const ECLBackgroundOpacityDefaultsKey = @"ECLBackgroundOpacity";
NSString *const ECLAutoScrollPauseDefaultsKey = @"ECLAutoScrollPause";

static const CGFloat ECLSidePadding = 14.0f;
static const CGFloat ECLLineGap = 6.0f;
static const CGFloat ECLInactiveAlpha = 0.55f;

static const CGFloat ECLMinFontSize = 14.0f;
static const CGFloat ECLMaxFontSize = 26.0f;
static const CGFloat ECLDefaultFontSize = 22.0f;

static const CGFloat ECLMinBackgroundOpacity = 0.20f;
static const CGFloat ECLMaxBackgroundOpacity = 0.95f;
static const CGFloat ECLDefaultBackgroundOpacity = 0.65f;

static const NSTimeInterval ECLMinAutoScrollPause = 2.0;
static const NSTimeInterval ECLMaxAutoScrollPause = 10.0;
static const NSTimeInterval ECLDefaultAutoScrollPause = 5.0;

static const NSTimeInterval ECLLongPressDuration = 0.6;

static UIFont *ECLFont(CGFloat size, BOOL bold)
{
    UIFont *font = [UIFont fontWithName:(bold ? @"Helvetica-Bold" : @"Helvetica")
                                   size:size];
    if (font == nil) {
        font = bold ? [UIFont boldSystemFontOfSize:size]
                    : [UIFont systemFontOfSize:size];
    }
    return font;
}

static CGFloat ECLClampFloat(CGFloat value, CGFloat lower, CGFloat upper)
{
    if (value < lower) {
        return lower;
    }
    if (value > upper) {
        return upper;
    }
    return value;
}

@interface ECSyncedLyricsView ()

- (void)rebuildFrames;
- (void)updateLabelStyles;
- (void)centerOnCurrentLineAnimated:(BOOL)animated;
- (void)scrollToCurrentLineAnimated:(BOOL)animated;
- (NSString *)textForLine:(NSDictionary *)line;
- (void)handleScrollViewTap:(UITapGestureRecognizer *)recognizer;
- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer;

@end

@implementation ECSyncedLyricsView
{
    UIScrollView *_scrollView;
    NSMutableArray *_labels;   // UILabel, one per timed line
    UIFont *_regularFont;
    UIFont *_boldFont;
    UIColor *_inactiveColor;
    NSUInteger _currentIndex;
    CGFloat _lastLayoutWidth;
    CGFloat _fontSize;
    CGFloat _backgroundOpacity;
    NSTimeInterval _autoScrollPause;
    BOOL _needsRebuild;
    BOOL _userIsScrolling;
    NSTimeInterval _resumeScrollTime;
}

@synthesize currentIndex = _currentIndex;

#pragma mark - Lifecycle

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        // Read the persisted appearance before any label is created so a
        // relaunch keeps the user's settings.
        _fontSize = [ECSyncedLyricsView preferredFontSize];
        _backgroundOpacity = [ECSyncedLyricsView preferredBackgroundOpacity];
        _autoScrollPause = [ECSyncedLyricsView preferredAutoScrollPause];

        self.backgroundColor = [UIColor colorWithWhite:0.0f alpha:_backgroundOpacity];
        self.opaque = NO;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = YES;

        _scrollView = [[UIScrollView alloc] initWithFrame:self.bounds];
        _scrollView.backgroundColor = [UIColor clearColor];
        _scrollView.opaque = NO;
        _scrollView.userInteractionEnabled = YES;
        _scrollView.delegate = self;
        _scrollView.bounces = NO;  // keeps manual contentOffset values stable
        _scrollView.showsVerticalScrollIndicator = NO;
        _scrollView.showsHorizontalScrollIndicator = NO;
        _scrollView.scrollsToTop = NO;
        _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_scrollView];

        // A tap either seeks (inside a line) or asks Ecoute to hide the panel
        // (empty area). A single-finger pan still scrolls; the tap recognizer
        // only fires without movement.
        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleScrollViewTap:)];
        tap.cancelsTouchesInView = YES;
        [_scrollView addGestureRecognizer:tap];

        // A long press anywhere opens the settings sheet. Waiting for 0.6 s of
        // stillness means scrolling and taps are unaffected; once the long
        // press begins the tap recognizer fails on its own.
        UILongPressGestureRecognizer *longPress =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                          action:@selector(handleLongPress:)];
        longPress.minimumPressDuration = ECLLongPressDuration;
        longPress.cancelsTouchesInView = YES;
        [_scrollView addGestureRecognizer:longPress];

        _labels = [[NSMutableArray alloc] init];
        _regularFont = ECLFont(_fontSize, NO);
        _boldFont = ECLFont(_fontSize, YES);
        _inactiveColor = [UIColor colorWithWhite:1.0f alpha:ECLInactiveAlpha];
        _currentIndex = (NSUInteger)NSNotFound;
        _lastLayoutWidth = -1.0f;
        _needsRebuild = YES;
    }
    return self;
}

#pragma mark - Settings

+ (CGFloat)preferredFontSize
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:ECLFontSizeDefaultsKey] == nil) {
        return ECLDefaultFontSize;
    }
    CGFloat size = (CGFloat)[defaults doubleForKey:ECLFontSizeDefaultsKey];
    return ECLClampFloat(size, ECLMinFontSize, ECLMaxFontSize);
}

+ (CGFloat)preferredBackgroundOpacity
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:ECLBackgroundOpacityDefaultsKey] == nil) {
        return ECLDefaultBackgroundOpacity;
    }
    CGFloat opacity = (CGFloat)[defaults doubleForKey:ECLBackgroundOpacityDefaultsKey];
    return ECLClampFloat(opacity, ECLMinBackgroundOpacity, ECLMaxBackgroundOpacity);
}

+ (NSTimeInterval)preferredAutoScrollPause
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:ECLAutoScrollPauseDefaultsKey] == nil) {
        return ECLDefaultAutoScrollPause;
    }
    NSTimeInterval pause = [defaults doubleForKey:ECLAutoScrollPauseDefaultsKey];
    if (pause < ECLMinAutoScrollPause) {
        return ECLMinAutoScrollPause;
    }
    if (pause > ECLMaxAutoScrollPause) {
        return ECLMaxAutoScrollPause;
    }
    return pause;
}

- (void)setFontSize:(CGFloat)size
{
    CGFloat clamped = ECLClampFloat(size, ECLMinFontSize, ECLMaxFontSize);
    if (fabs((double)(clamped - _fontSize)) < 0.0001) {
        return;
    }
    _fontSize = clamped;
    _regularFont = ECLFont(clamped, NO);
    _boldFont = ECLFont(clamped, YES);
    [self updateLabelStyles];

    if (CGRectGetWidth(self.bounds) <= 0.0f) {
        _needsRebuild = YES;  // -layoutSubviews will measure with the new font
        return;
    }

    // Re-measure every label, then put the highlighted line back in the
    // middle so the change does not jump the panel to a different line.
    [self rebuildFrames];
    [self centerOnCurrentLineAnimated:NO];
}

- (void)setBackgroundOpacity:(CGFloat)opacity
{
    CGFloat clamped = ECLClampFloat(opacity, ECLMinBackgroundOpacity, ECLMaxBackgroundOpacity);
    if (fabs((double)(clamped - _backgroundOpacity)) < 0.0001) {
        return;
    }
    _backgroundOpacity = clamped;
    self.backgroundColor = [UIColor colorWithWhite:0.0f alpha:clamped];
}

- (void)setAutoScrollPause:(NSTimeInterval)pause
{
    NSTimeInterval clamped = pause;
    if (clamped < ECLMinAutoScrollPause) {
        clamped = ECLMinAutoScrollPause;
    }
    if (clamped > ECLMaxAutoScrollPause) {
        clamped = ECLMaxAutoScrollPause;
    }
    if (fabs(clamped - _autoScrollPause) < 0.0001) {
        return;
    }
    _autoScrollPause = clamped;
}

#pragma mark - Public API

- (void)setLines:(NSArray *)lines
{
    NSArray *source = [lines isKindOfClass:[NSArray class]] ? lines : [NSArray array];

    for (UILabel *label in _labels) {
        [label removeFromSuperview];
    }
    [_labels removeAllObjects];

    for (NSDictionary *line in source) {
        if (![line isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.backgroundColor = [UIColor clearColor];
        label.opaque = NO;
        label.font = _regularFont;
        label.textColor = _inactiveColor;
        label.numberOfLines = 0;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.text = [self textForLine:line];
        label.userInteractionEnabled = NO;
        [_scrollView addSubview:label];
        [_labels addObject:label];
    }

    _currentIndex = (NSUInteger)NSNotFound;
    _needsRebuild = YES;
    _userIsScrolling = NO;
    _resumeScrollTime = 0.0;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(resumeAutoScroll)
                                               object:nil];
    [self rebuildFrames];
    [_scrollView setContentOffset:CGPointZero animated:NO];
    [self setNeedsLayout];
}

- (void)setCurrentIndex:(NSUInteger)index animated:(BOOL)animated
{
    NSUInteger count = [_labels count];
    NSUInteger resolved = (index < count) ? index : (NSUInteger)NSNotFound;

    if (resolved == _currentIndex) {
        return;  // 10 Hz ticks with an unchanged line are free
    }

    _currentIndex = resolved;
    [self updateLabelStyles];

    if (resolved != (NSUInteger)NSNotFound) {
        [self scrollToCurrentLineAnimated:animated];
    }
}

#pragma mark - Layout

- (void)layoutSubviews
{
    [super layoutSubviews];

    _scrollView.frame = self.bounds;

    // Half-height insets on both ends: every line, including the first and
    // the last, can sit exactly in the vertical centre of the panel.
    CGFloat half = CGRectGetHeight(self.bounds) * 0.5f;
    _scrollView.contentInset = UIEdgeInsetsMake(half, 0.0f, half, 0.0f);

    CGFloat width = CGRectGetWidth(self.bounds);
    if (_needsRebuild || width != _lastLayoutWidth) {
        _lastLayoutWidth = width;
        [self rebuildFrames];
    }

    if (_currentIndex != (NSUInteger)NSNotFound && _currentIndex < [_labels count] &&
        !_userIsScrolling &&
        [NSDate timeIntervalSinceReferenceDate] >= _resumeScrollTime) {
        [self centerOnCurrentLineAnimated:NO];
    }
}

// Recomputes label frames and the scroll content size for the current bounds.
// Heights are measured with the bold font so a line does not grow when it
// becomes the current one.
- (void)rebuildFrames
{
    _needsRebuild = NO;

    CGFloat textWidth = CGRectGetWidth(self.bounds) - 2.0f * ECLSidePadding;
    if (textWidth < 20.0f) {
        textWidth = 20.0f;  // not laid out yet; -layoutSubviews will redo this
    }

    CGFloat y = 0.0f;
    for (UILabel *label in _labels) {
        CGSize size = [label.text sizeWithFont:_boldFont
                             constrainedToSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                                 lineBreakMode:(UILineBreakMode)NSLineBreakByWordWrapping];
        CGFloat height = ceilf(size.height);
        if (height < 1.0f) {
            height = ceilf(_boldFont.lineHeight);
        }
        label.frame = CGRectMake(ECLSidePadding, y, textWidth, height);
        y += height + ECLLineGap;
    }

    CGFloat contentHeight = ([_labels count] > 0) ? (y - ECLLineGap) : 0.0f;
    _scrollView.contentSize = CGSizeMake(CGRectGetWidth(self.bounds), contentHeight);
}

#pragma mark - Highlighting

- (void)updateLabelStyles
{
    NSUInteger count = [_labels count];
    for (NSUInteger i = 0; i < count; i++) {
        UILabel *label = (UILabel *)[_labels objectAtIndex:i];
        BOOL isCurrent = (i == _currentIndex);
        label.font = isCurrent ? _boldFont : _regularFont;
        label.textColor = isCurrent ? [UIColor whiteColor] : _inactiveColor;
    }
}

- (void)centerOnCurrentLineAnimated:(BOOL)animated
{
    if (_currentIndex == (NSUInteger)NSNotFound || _currentIndex >= [_labels count]) {
        return;
    }
    UILabel *label = (UILabel *)[_labels objectAtIndex:_currentIndex];
    CGFloat targetY = CGRectGetMidY(label.frame) - CGRectGetHeight(self.bounds) * 0.5f;
    [_scrollView setContentOffset:CGPointMake(0.0f, targetY) animated:animated];
}

- (void)scrollToCurrentLineAnimated:(BOOL)animated
{
    if (_userIsScrolling ||
        [NSDate timeIntervalSinceReferenceDate] < _resumeScrollTime) {
        return;  // respect the user's manual scroll for a few seconds
    }
    [self centerOnCurrentLineAnimated:animated];
}

#pragma mark - Tap handling

- (void)handleScrollViewTap:(UITapGestureRecognizer *)recognizer
{
    // A scroll view's bounds origin is its content offset, so locationInView:
    // already returns the touch in content coordinates. Label frames are in
    // the same space, which makes the hit test a plain CGRectContainsPoint.
    CGPoint contentPoint = [recognizer locationInView:_scrollView];

    NSUInteger count = [_labels count];
    for (NSUInteger i = 0; i < count; i++) {
        UILabel *label = (UILabel *)[_labels objectAtIndex:i];
        if (CGRectContainsPoint(label.frame, contentPoint)) {
            if (self.onLineTapped != nil) {
                self.onLineTapped(i);
            }
            return;
        }
    }

    if (self.onEmptyTapped != nil) {
        self.onEmptyTapped();
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer
{
    if (recognizer.state != UIGestureRecognizerStateBegan) {
        return;  // fire once per gesture, not on Ended / Cancelled
    }
    if (self.onLongPress != nil) {
        self.onLongPress();
    }
}

#pragma mark - Manual scrolling

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView
{
    _userIsScrolling = YES;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(resumeAutoScroll)
                                               object:nil];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate
{
    if (!decelerate) {
        [self scheduleAutoScrollResume];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView
{
    [self scheduleAutoScrollResume];
}

- (void)scheduleAutoScrollResume
{
    _userIsScrolling = NO;
    _resumeScrollTime = [NSDate timeIntervalSinceReferenceDate] + _autoScrollPause;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(resumeAutoScroll)
                                               object:nil];
    [self performSelector:@selector(resumeAutoScroll)
               withObject:nil
               afterDelay:_autoScrollPause];
}

- (void)resumeAutoScroll
{
    if (_userIsScrolling) {
        return;
    }
    if (_currentIndex != (NSUInteger)NSNotFound && _currentIndex < [_labels count]) {
        [self scrollToCurrentLineAnimated:YES];
    }
}

#pragma mark - Helpers

- (NSString *)textForLine:(NSDictionary *)line
{
    id text = [line objectForKey:ECLyricsTextKey];
    return [text isKindOfClass:[NSString class]] ? (NSString *)text : @"";
}

@end
