//
//  ECSyncedLyricsView.m
//  EcouteLyrics
//

#import "ECSyncedLyricsView.h"
#import "ECLyricsParser.h"

#import <math.h>  // ceilf

static const CGFloat ECLSidePadding = 14.0f;
static const CGFloat ECLLineGap = 6.0f;
static const CGFloat ECLFontSize = 20.0f;
static const CGFloat ECLInactiveAlpha = 0.55f;

static UIFont *ECLFont(BOOL bold)
{
    UIFont *font = [UIFont fontWithName:(bold ? @"Helvetica-Bold" : @"Helvetica")
                                   size:ECLFontSize];
    if (font == nil) {
        font = bold ? [UIFont boldSystemFontOfSize:ECLFontSize]
                    : [UIFont systemFontOfSize:ECLFontSize];
    }
    return font;
}

@interface ECSyncedLyricsView ()

- (void)rebuildFrames;
- (void)updateLabelStyles;
- (void)scrollToCurrentLineAnimated:(BOOL)animated;
- (NSString *)textForLine:(NSDictionary *)line;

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
        self.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.65f];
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

        // Tap the panel to ask Ecoute to hide its lyrics state. A single-finger
        // pan still scrolls; the tap recognizer only fires without movement.
        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelTap:)];
        tap.cancelsTouchesInView = YES;
        [_scrollView addGestureRecognizer:tap];

        _labels = [[NSMutableArray alloc] init];
        _regularFont = ECLFont(NO);
        _boldFont = ECLFont(YES);
        _inactiveColor = [UIColor colorWithWhite:1.0f alpha:ECLInactiveAlpha];
        _currentIndex = (NSUInteger)NSNotFound;
        _lastLayoutWidth = -1.0f;
        _needsRebuild = YES;
    }
    return self;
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
        [self scrollToCurrentLineAnimated:NO];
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

- (void)scrollToCurrentLineAnimated:(BOOL)animated
{
    if (_userIsScrolling ||
        [NSDate timeIntervalSinceReferenceDate] < _resumeScrollTime) {
        return;  // respect the user's manual scroll for a few seconds
    }
    if (_currentIndex >= [_labels count]) {
        return;
    }
    UILabel *label = (UILabel *)[_labels objectAtIndex:_currentIndex];
    CGFloat targetY = CGRectGetMidY(label.frame) - CGRectGetHeight(self.bounds) * 0.5f;
    [_scrollView setContentOffset:CGPointMake(0.0f, targetY) animated:animated];
}

#pragma mark - Manual scrolling

- (void)handlePanelTap:(UITapGestureRecognizer *)recognizer
{
    if (self.onTapBlock != nil) {
        self.onTapBlock();
    }
}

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
    _resumeScrollTime = [NSDate timeIntervalSinceReferenceDate] + 5.0;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(resumeAutoScroll)
                                               object:nil];
    [self performSelector:@selector(resumeAutoScroll) withObject:nil afterDelay:5.0];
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
