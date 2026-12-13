//
//  ECLyricsController.h
//  EcouteLyrics
//
//  Owns the synced lyrics panel and drives it from the iPod music player.
//  Main-thread only. The controller never touches Ecoute's own views: it only
//  adds / removes its own ECSyncedLyricsView inside the container it is given.
//

#import <UIKit/UIKit.h>

@interface ECLyricsController : NSObject

+ (instancetype)sharedController;

// Called when the user taps the lyrics panel. The tweak points this at
// Ecoute's setLyricsHidden:animated: so tapping the panel hides the lyrics.
@property (nonatomic, copy) void (^onPanelTapped)(void);

// Shows synced lyrics for the now-playing item inside `container`, positioned
// at `frame` (container coordinates). The panel is added on top of the
// container's subviews and starts following playback.
//
// Returns NO and removes any panel it was already showing when there is no
// now-playing item, no MPMediaItemPropertyLyrics, or the parsed LRC contains
// fewer than two timed lines. Callers should then leave Ecoute's original
// lyrics/overlay path untouched.
- (BOOL)showForCurrentItemInContainer:(UIView *)container frame:(CGRect)frame;

// Shows an explicit set of parsed LRC lines (ECLyricsParser output) in
// `container` at `frame`. Used by the Ecoute hook, which reads the raw LRC
// from Ecoute's own lyrics text view instead of MPMediaItemPropertyLyrics
// (nil on iOS 6). Returns NO and hides when fewer than two lines are given.
- (BOOL)showWithLines:(NSArray *)lines
          inContainer:(UIView *)container
                frame:(CGRect)frame;

// Removes the panel from its container, releases its lines and stops the
// display link. Safe to call when nothing is shown.
- (void)hide;

// Re-reads the now-playing item's lyrics and rebuilds the panel. Called
// automatically on MPMusicPlayerControllerNowPlayingItemDidChangeNotification;
// hides the panel when the new item has no timed lyrics. No-op while hidden.
- (void)reload;

// Updates the highlight for playback position `t` (seconds). Driven at ~10 Hz
// by the internal CADisplayLink; exposed for integration and tests.
- (void)refreshForTime:(NSTimeInterval)t;

@end
