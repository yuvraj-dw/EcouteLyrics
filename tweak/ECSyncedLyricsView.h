//
//  ECSyncedLyricsView.h
//  EcouteLyrics
//
//  Read-only, auto-centring lyrics panel. One UILabel per timed line inside a
//  UIScrollView; the current line is bold white, every other line is dimmed.
//  The controller owns playback timing; this view only reacts to
//  -setCurrentIndex:animated:.
//
//  Gestures: tap a lyric line -> onLineTapped(index), tap the empty area
//  (gaps, top/bottom insets, background) -> onEmptyTapped, long press (0.6 s)
//  anywhere -> onLongPress. Single-finger vertical scrolling still works.
//
//  Appearance defaults live in NSUserDefaults so they survive relaunch; the
//  settings sheet writes the keys declared below and calls the controller's
//  -applySettings.
//
//  iOS 6 / armv7. UIKit only, no Auto Layout.
//

#import <UIKit/UIKit.h>

// NSUserDefaults keys shared with ECSettingsViewController.
extern NSString *const ECLFontSizeDefaultsKey;           // @"ECLFontSize"
extern NSString *const ECLBackgroundOpacityDefaultsKey;  // @"ECLBackgroundOpacity"
extern NSString *const ECLAutoScrollPauseDefaultsKey;    // @"ECLAutoScrollPause"

@interface ECSyncedLyricsView : UIView <UIScrollViewDelegate>

// Index of the highlighted line, or NSNotFound when nothing is highlighted
// (typically before the first timestamp has been reached).
@property (nonatomic, assign, readonly) NSUInteger currentIndex;

// Called when the user taps inside a lyric line. `index` is the line's index
// in the array passed to -setLines:.
@property (nonatomic, copy) void (^onLineTapped)(NSUInteger index);

// Called when the user taps the scroll view's empty area: the gaps between
// lines, the half-height top/bottom insets or the background beside the text.
@property (nonatomic, copy) void (^onEmptyTapped)(void);

// Called once when a 0.6 s long press is recognised anywhere in the panel.
@property (nonatomic, copy) void (^onLongPress)(void);

// Current settings, read from NSUserDefaults with the documented defaults and
// clamped to the supported range. Used by ECSettingsViewController to seed its
// controls.
+ (CGFloat)preferredFontSize;            // 14..26, default 22
+ (CGFloat)preferredBackgroundOpacity;   // 0.20..0.95, default 0.65
+ (NSTimeInterval)preferredAutoScrollPause;  // 2..10, default 5

// Replaces every line. `lines` is the ECLyricsParser output:
// @{@"time": NSNumber, @"text": NSString}. nil / empty clears the panel.
// The first and last lines can be centred because the scroll view uses
// half-height top and bottom content insets.
- (void)setLines:(NSArray *)lines;

// Highlights `index` and, when the index changes, scrolls that line to the
// vertical centre. NSNotFound clears the highlight without scrolling.
// Out-of-range indexes are treated as NSNotFound. `animated` uses
// -[UIScrollView setContentOffset:animated:] (system duration, ~0.25 s).
- (void)setCurrentIndex:(NSUInteger)index animated:(BOOL)animated;

// Live appearance. Each setter clamps its argument, updates the view
// immediately and keeps the current line centred where applicable.
- (void)setFontSize:(CGFloat)size;
- (void)setBackgroundOpacity:(CGFloat)opacity;
- (void)setAutoScrollPause:(NSTimeInterval)pause;

@end
