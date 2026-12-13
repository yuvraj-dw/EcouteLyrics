//
//  ECSyncedLyricsView.h
//  EcouteLyrics
//
//  Read-only, auto-centring lyrics panel. One UILabel per timed line inside a
//  UIScrollView; the current line is bold white, every other line is dimmed.
//  The controller owns playback timing; this view only reacts to
//  -setCurrentIndex:animated:.
//
//  iOS 6 / armv7. UIKit only, no Auto Layout, no user interaction.
//

#import <UIKit/UIKit.h>

@interface ECSyncedLyricsView : UIView <UIScrollViewDelegate>

// Index of the highlighted line, or NSNotFound when nothing is highlighted
// (typically before the first timestamp has been reached).
@property (nonatomic, assign, readonly) NSUInteger currentIndex;

// Called when the user taps the panel. The tweak uses this to ask Ecoute to
// hide its lyrics state (the panel covers the cover, so the app's own tap
// never reaches it while the panel is visible).
@property (nonatomic, copy) void (^onTapBlock)(void);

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

@end
