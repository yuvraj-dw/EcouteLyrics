//
//  Tweak.xm
//  EcouteLyrics
//
//  Hooks Ecoute's cover-tap / lyrics update and replaces its plain UITextView
//  with a time-synced panel. Ecoute already loads the embedded LRC into that
//  text view, so we parse it directly instead of relying on
//  MPMediaItemPropertyLyrics (which is nil for library items on iOS 6).
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <dispatch/dispatch.h>

#import "ECLyricsParser.h"
#import "ECLyricsController.h"
#import "ECSettingsViewController.h"

// Private Ecoute API used by the hook.
@interface ECPlayerViewController : UIViewController
- (UITextView *)lyricsTextView;
- (BOOL)areLyricsHidden;
- (void)__updateLyricsContentWithNowPlayingItem:(id)item;
- (void)__tapGestureReceived:(id)sender;
- (void)setLyricsHidden:(BOOL)hidden;
- (void)setLyricsHidden:(BOOL)hidden animated:(BOOL)animated;
@end

// The text view we hid, so we only restore our own change.
static __unsafe_unretained UITextView *gECLHiddenTextView = nil;
static __unsafe_unretained ECPlayerViewController *gECLCurrentVC = nil;

// reveal == YES: put Ecoute's plain lyrics back (no LRC / show failed).
// reveal == NO: leave the text view hidden because Ecoute itself is hiding
// the lyrics state.
static void ECLResolveHiddenTextView(BOOL reveal)
{
    if (gECLHiddenTextView != nil) {
        if (reveal) {
            gECLHiddenTextView.hidden = NO;
        }
        gECLHiddenTextView = nil;
    }
}

static void ECLSyncLyrics(__unsafe_unretained ECPlayerViewController *vc)
{
    if (vc == nil) {
        return;
    }

    UITextView *tv = nil;
    BOOL lyricsHidden = YES;
    @try {
        tv = [vc lyricsTextView];
        lyricsHidden = [vc areLyricsHidden];
    } @catch (NSException *e) {
        return;
    }

    if (![tv isKindOfClass:[UITextView class]]) {
        return;
    }

    ECLyricsController *controller = [ECLyricsController sharedController];
    gECLCurrentVC = vc;
    controller.onPanelTapped = ^{
        ECPlayerViewController *target = gECLCurrentVC;
        if (target != nil) {
            [target setLyricsHidden:YES animated:YES];
        }
    };
    controller.onSettingsRequested = ^{
        [ECSettingsViewController presentFromViewController:gECLCurrentVC];
    };

    if (lyricsHidden || tv.superview == nil) {
        [controller hide];
        ECLResolveHiddenTextView(NO);
        return;
    }

    NSArray *lines = [ECLyricsParser parseLRC:tv.text];
    if ([lines count] < 2) {
        [controller hide];
        ECLResolveHiddenTextView(YES);
        return;
    }

    UIView *container = tv.superview;
    CGRect frame = tv.frame;
    if (container != nil &&
        [controller showWithLines:lines inContainer:container frame:frame]) {
        tv.hidden = YES;
        gECLHiddenTextView = tv;
    } else {
        [controller hide];
        ECLResolveHiddenTextView(YES);
    }
}

static void ECLScheduleSync(__unsafe_unretained ECPlayerViewController *vc, double delay)
{
    __unsafe_unretained ECPlayerViewController *target = vc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ECLSyncLyrics(target);
    });
}

%hook ECPlayerViewController

// The artwork tap toggles the lyrics overlay. Let Ecoute run its animation,
// then swap in the synced panel if the current lyrics contain timestamps.
- (void)__tapGestureReceived:(id)sender
{
    BOOL wasHidden = YES;
    @try { wasHidden = [self areLyricsHidden]; } @catch (NSException *e) {}

    %orig;

    // If lyrics were hidden, this tap is probably showing them: swap
    // immediately so Ecoute's static text does not flash before our panel.
    if (wasHidden) {
        ECLScheduleSync(self, 0.0);
    }
    // Ecoute waits briefly to distinguish single from double taps, then
    // animates the lyrics state. Check both before and after that.
    ECLScheduleSync(self, 0.10);
    ECLScheduleSync(self, 0.55);
}

// Track change / lyrics refresh: Ecoute rewrites _lyricsTextView.text here.
- (void)__updateLyricsContentWithNowPlayingItem:(id)item
{
    %orig;
    ECLScheduleSync(self, 0.10);
}

// Keep the panel in sync when Ecoute changes the lyrics state directly.
- (void)setLyricsHidden:(BOOL)hidden
{
    %orig;
    ECLScheduleSync(self, 0.10);
    ECLScheduleSync(self, 0.45);
}

- (void)setLyricsHidden:(BOOL)hidden animated:(BOOL)animated
{
    %orig;
    ECLScheduleSync(self, 0.10);
    ECLScheduleSync(self, 0.55);
}

- (void)viewWillDisappear:(BOOL)animated
{
    %orig;
    [[ECLyricsController sharedController] hide];
    ECLResolveHiddenTextView(NO);
}

// A full-screen modal (the settings sheet) also makes the player disappear, so
// the panel is torn down in viewWillDisappear. Re-run the sync when the player
// comes back; it is a no-op unless Ecoute currently shows its lyrics.
- (void)viewWillAppear:(BOOL)animated
{
    %orig;
    ECLScheduleSync(self, 0.0);
    ECLScheduleSync(self, 0.30);
}

%end
