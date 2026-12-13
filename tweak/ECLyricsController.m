//
//  ECLyricsController.m
//  EcouteLyrics
//

#import "ECLyricsController.h"

#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>  // CADisplayLink (QuartzCore is a UIKit dependency)

#import "ECLyricsParser.h"
#import "ECSyncedLyricsView.h"

// 60 Hz / 6 = 10 Hz. `frameInterval` is the iOS 6 way to throttle a link.
static const NSInteger ECLLinkFrameInterval = 6;

@class ECLyricsDisplayLinkTarget;

@interface ECLyricsController ()
{
    ECSyncedLyricsView *_view;      // reused across shows, never touches Ecoute's tree
    NSArray *_lines;                // ECLyricsParser output for _view
    CADisplayLink *_displayLink;
    ECLyricsDisplayLinkTarget *_linkTarget;
    BOOL _observing;
    BOOL _jumpImmediately;          // no scroll animation for the first position
}

- (NSArray *)linesForItem:(MPMediaItem *)item;
- (void)startDisplayLink;
- (void)stopDisplayLink;
- (void)displayLinkDidFire:(CADisplayLink *)link;
- (void)nowPlayingItemDidChange:(NSNotification *)note;
- (void)playbackStateDidChange:(NSNotification *)note;

@end

#pragma mark - Display link target

// CADisplayLink retains its target. This proxy holds the controller weakly so
// the link cannot create a retain cycle with the singleton.
@interface ECLyricsDisplayLinkTarget : NSObject
@property (nonatomic, weak) ECLyricsController *controller;
- (void)tick:(CADisplayLink *)link;
@end

@implementation ECLyricsDisplayLinkTarget

- (void)tick:(CADisplayLink *)link
{
    ECLyricsController *controller = self.controller;
    if (controller != nil) {
        [controller displayLinkDidFire:link];
    }
}

@end

#pragma mark - Controller

static ECLyricsController *sECSharedLyricsController = nil;

@implementation ECLyricsController

+ (instancetype)sharedController
{
    @synchronized ([ECLyricsController class]) {
        if (sECSharedLyricsController == nil) {
            sECSharedLyricsController = [[self alloc] init];
        }
    }
    return sECSharedLyricsController;
}

- (id)init
{
    self = [super init];
    if (self) {
        // The Ecoute hook supplies the lines from Ecoute's own lyrics text
        // view, so the now-playing notification must not reload from
        // MPMediaItemPropertyLyrics (nil on iOS 6). Only playback state is
        // observed here; the hook calls showWithLines:/hide directly.
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver:self
                   selector:@selector(playbackStateDidChange:)
                       name:MPMusicPlayerControllerPlaybackStateDidChangeNotification
                     object:nil];
        _observing = YES;
    }
    return self;
}

- (void)dealloc
{
    [self stopDisplayLink];
    if (_observing) {
        [[NSNotificationCenter defaultCenter] removeObserver:self];
    }
}

#pragma mark - Show / hide

- (BOOL)showForCurrentItemInContainer:(UIView *)container frame:(CGRect)frame
{
    if (container == nil || CGRectGetWidth(frame) < 1.0f || CGRectGetHeight(frame) < 1.0f) {
        [self hide];
        return NO;
    }

    MPMusicPlayerController *player = [MPMusicPlayerController iPodMusicPlayer];
    NSArray *lines = [self linesForItem:player.nowPlayingItem];
    if ([lines count] < 2) {
        [self hide];
        return NO;
    }

    if (_view == nil) {
        _view = [[ECSyncedLyricsView alloc] initWithFrame:frame];
    }
    _view.hidden = NO;
    _view.frame = frame;

    if (_view.superview != container) {
        [_view removeFromSuperview];
        [container addSubview:_view];
    }
    [container bringSubviewToFront:_view];

    _lines = lines;
    [_view setLines:lines];
    [_view layoutIfNeeded];

    [self startDisplayLink];
    _jumpImmediately = YES;
    [self refreshForTime:player.currentPlaybackTime];
    return YES;
}

- (void)hide
{
    [self stopDisplayLink];
    [_view removeFromSuperview];
    [_view setLines:nil];
    _lines = nil;
}

- (BOOL)showWithLines:(NSArray *)lines inContainer:(UIView *)container frame:(CGRect)frame
{
    if (container == nil || [lines count] < 2 ||
        CGRectGetWidth(frame) < 1.0f || CGRectGetHeight(frame) < 1.0f) {
        [self hide];
        return NO;
    }

    if (_view == nil) {
        _view = [[ECSyncedLyricsView alloc] initWithFrame:frame];
    }
    __weak ECLyricsController *weakSelf = self;
    _view.onTapBlock = ^{
        if (weakSelf.onPanelTapped != nil) {
            weakSelf.onPanelTapped();
        }
    };
    _view.hidden = NO;
    _view.frame = frame;

    if (_view.superview != container) {
        [_view removeFromSuperview];
        [container addSubview:_view];
    }
    [container bringSubviewToFront:_view];

    _lines = lines;
    [_view setLines:lines];
    [_view layoutIfNeeded];

    [self startDisplayLink];
    _jumpImmediately = YES;
    [self refreshForTime:[[MPMusicPlayerController iPodMusicPlayer] currentPlaybackTime]];
    return YES;
}

- (void)reload
{
    if (_view == nil || _view.superview == nil) {
        return;
    }

    MPMusicPlayerController *player = [MPMusicPlayerController iPodMusicPlayer];
    NSArray *lines = [self linesForItem:player.nowPlayingItem];
    if ([lines count] < 2) {
        [self hide];
        return;
    }

    _lines = lines;
    [_view setLines:lines];
    [_view layoutIfNeeded];

    _jumpImmediately = YES;
    [self refreshForTime:player.currentPlaybackTime];
}

#pragma mark - Playback

- (void)refreshForTime:(NSTimeInterval)t
{
    if (_view == nil || _view.superview == nil || [_lines count] < 2) {
        return;
    }

    NSUInteger index = [ECLyricsParser indexForTime:t inLines:_lines];
    BOOL animated = !_jumpImmediately;
    _jumpImmediately = NO;
    [_view setCurrentIndex:index animated:animated];
}

- (NSArray *)linesForItem:(MPMediaItem *)item
{
    if (item == nil) {
        return [NSArray array];
    }
    id lyrics = [item valueForProperty:MPMediaItemPropertyLyrics];
    if (![lyrics isKindOfClass:[NSString class]] || [(NSString *)lyrics length] == 0) {
        return [NSArray array];
    }
    return [ECLyricsParser parseLRC:(NSString *)lyrics];
}

#pragma mark - Display link

- (void)startDisplayLink
{
    if (_displayLink != nil) {
        return;
    }

    ECLyricsDisplayLinkTarget *target = [[ECLyricsDisplayLinkTarget alloc] init];
    target.controller = self;

    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:target
                                                     selector:@selector(tick:)];
    link.frameInterval = ECLLinkFrameInterval;
    [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];

    _linkTarget = target;
    _displayLink = link;
}

- (void)stopDisplayLink
{
    [_displayLink invalidate];
    _displayLink = nil;
    _linkTarget = nil;
}

- (void)displayLinkDidFire:(CADisplayLink *)link
{
    if (_view == nil || _view.superview == nil) {
        [self stopDisplayLink];  // removed behind our back
        return;
    }

    MPMusicPlayerController *player = [MPMusicPlayerController iPodMusicPlayer];
    [self refreshForTime:player.currentPlaybackTime];
}

#pragma mark - Notifications

- (void)nowPlayingItemDidChange:(NSNotification *)note
{
    [self reload];
}

- (void)playbackStateDidChange:(NSNotification *)note
{
    if (_view == nil || _view.superview == nil) {
        return;
    }
    MPMusicPlayerController *player = [MPMusicPlayerController iPodMusicPlayer];
    [self refreshForTime:player.currentPlaybackTime];
}

@end
