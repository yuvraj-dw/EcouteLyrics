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

// Per-track offsets live in one defaults dictionary: { item key -> NSNumber }.
static NSString *const ECLOffsetsDefaultsKey = @"ECLOffsets";
static const NSTimeInterval ECLMaxOffset = 5.0;

@class ECLyricsDisplayLinkTarget;

@interface ECLyricsController ()
{
    ECSyncedLyricsView *_view;      // reused across shows, never touches Ecoute's tree
    NSArray *_lines;                // ECLyricsParser output for _view
    CADisplayLink *_displayLink;
    ECLyricsDisplayLinkTarget *_linkTarget;
    BOOL _observing;
    BOOL _jumpImmediately;          // no scroll animation for the first position

    // Cache so the 10 Hz refresh does not re-read defaults on every tick.
    NSString *_offsetCacheKey;
    NSTimeInterval _offsetCacheValue;
}

- (NSArray *)linesForItem:(MPMediaItem *)item;
- (void)startDisplayLink;
- (void)stopDisplayLink;
- (void)displayLinkDidFire:(CADisplayLink *)link;
- (void)nowPlayingItemDidChange:(NSNotification *)note;
- (void)playbackStateDidChange:(NSNotification *)note;

- (void)configureViewInteractions;
- (void)seekToLineAtIndex:(NSUInteger)index;
- (NSString *)offsetKeyForItem:(MPMediaItem *)item;
- (void)invalidateOffsetCache;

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
    [self configureViewInteractions];
    _view.hidden = NO;
    _view.frame = frame;

    if (_view.superview != container) {
        [_view removeFromSuperview];
        [container addSubview:_view];
    }
    [container bringSubviewToFront:_view];

    _lines = lines;
    [self invalidateOffsetCache];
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
    [self invalidateOffsetCache];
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
    [self configureViewInteractions];
    _view.hidden = NO;
    _view.frame = frame;

    if (_view.superview != container) {
        [_view removeFromSuperview];
        [container addSubview:_view];
    }
    [container bringSubviewToFront:_view];

    _lines = lines;
    [self invalidateOffsetCache];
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
    [self invalidateOffsetCache];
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

    // The per-track offset shifts lyric time, not playback: a +0.5 s offset
    // highlights each line half a second later than its timestamp says.
    NSTimeInterval adjusted = t + [self currentOffset];
    NSUInteger index = [ECLyricsParser indexForTime:adjusted inLines:_lines];
    BOOL animated = !_jumpImmediately;
    _jumpImmediately = NO;
    [_view setCurrentIndex:index animated:animated];
}

- (void)configureViewInteractions
{
    if (_view == nil) {
        return;
    }

    __weak ECLyricsController *weakSelf = self;
    _view.onLineTapped = ^(NSUInteger index) {
        [weakSelf seekToLineAtIndex:index];
    };
    _view.onEmptyTapped = ^{
        ECLyricsController *controller = weakSelf;
        if (controller != nil && controller.onPanelTapped != nil) {
            controller.onPanelTapped();
        }
    };
    _view.onLongPress = ^{
        ECLyricsController *controller = weakSelf;
        if (controller != nil && controller.onSettingsRequested != nil) {
            controller.onSettingsRequested();
        }
    };
}

- (void)seekToLineAtIndex:(NSUInteger)index
{
    if (index >= [_lines count]) {
        return;
    }

    id line = [_lines objectAtIndex:index];
    id value = [line isKindOfClass:[NSDictionary class]]
        ? [(NSDictionary *)line objectForKey:ECLyricsTimeKey]
        : nil;
    NSTimeInterval t = [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : 0.0;

    // refreshForTime: adds the track's offset to the playback time. Seek to
    // (lineTime - offset) so the tapped line, not the next one, is highlighted.
    NSTimeInterval target = t - [self currentOffset];
    if (target < 0.0) {
        target = 0.0;
    }
    [MPMusicPlayerController iPodMusicPlayer].currentPlaybackTime = target;
    [self refreshForTime:target];
}

#pragma mark - Per-track offset

- (NSString *)offsetKeyForItem:(MPMediaItem *)item
{
    if (item == nil) {
        return nil;
    }

    id persistentID = [item valueForProperty:MPMediaItemPropertyPersistentID];
    NSString *key = nil;
    if ([persistentID isKindOfClass:[NSNumber class]]) {
        key = [(NSNumber *)persistentID stringValue];
        if ([key isEqualToString:@"0"]) {
            key = nil;  // not in the library; fall back to artist|title
        }
    } else if ([persistentID isKindOfClass:[NSString class]] &&
               [(NSString *)persistentID length] > 0) {
        key = (NSString *)persistentID;
    }
    if ([key length] > 0) {
        return key;
    }

    id artist = [item valueForProperty:MPMediaItemPropertyArtist];
    id title = [item valueForProperty:MPMediaItemPropertyTitle];
    NSString *artistText = [artist isKindOfClass:[NSString class]] ? (NSString *)artist : @"";
    NSString *titleText = [title isKindOfClass:[NSString class]] ? (NSString *)title : @"";
    if ([artistText length] == 0 && [titleText length] == 0) {
        return nil;
    }
    return [[NSString stringWithFormat:@"%@|%@", artistText, titleText] lowercaseString];
}

- (void)invalidateOffsetCache
{
    _offsetCacheKey = nil;
    _offsetCacheValue = 0.0;
}

- (NSTimeInterval)currentOffset
{
    NSString *key = [self offsetKeyForItem:[[MPMusicPlayerController iPodMusicPlayer] nowPlayingItem]];
    if (key == nil) {
        [self invalidateOffsetCache];
        return 0.0;
    }
    if (_offsetCacheKey != nil && [_offsetCacheKey isEqualToString:key]) {
        return _offsetCacheValue;
    }

    NSDictionary *offsets = [[NSUserDefaults standardUserDefaults] dictionaryForKey:ECLOffsetsDefaultsKey];
    id stored = [offsets isKindOfClass:[NSDictionary class]] ? [offsets objectForKey:key] : nil;
    NSTimeInterval value = [stored isKindOfClass:[NSNumber class]] ? [stored doubleValue] : 0.0;
    if (value < -ECLMaxOffset) {
        value = -ECLMaxOffset;
    }
    if (value > ECLMaxOffset) {
        value = ECLMaxOffset;
    }

    _offsetCacheKey = key;
    _offsetCacheValue = value;
    return value;
}

- (void)setCurrentOffset:(NSTimeInterval)offset
{
    if (offset < -ECLMaxOffset) {
        offset = -ECLMaxOffset;
    }
    if (offset > ECLMaxOffset) {
        offset = ECLMaxOffset;
    }

    NSString *key = [self offsetKeyForItem:[[MPMusicPlayerController iPodMusicPlayer] nowPlayingItem]];
    if (key != nil) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSDictionary *stored = [defaults dictionaryForKey:ECLOffsetsDefaultsKey];
        NSMutableDictionary *offsets = [stored isKindOfClass:[NSDictionary class]]
            ? [NSMutableDictionary dictionaryWithDictionary:stored]
            : [NSMutableDictionary dictionary];
        [offsets setObject:[NSNumber numberWithDouble:offset] forKey:key];
        [defaults setObject:offsets forKey:ECLOffsetsDefaultsKey];
        [defaults synchronize];

        _offsetCacheKey = key;
        _offsetCacheValue = offset;
    }

    [self refreshForTime:[[MPMusicPlayerController iPodMusicPlayer] currentPlaybackTime]];
}

- (void)resetCurrentOffset
{
    NSString *key = [self offsetKeyForItem:[[MPMusicPlayerController iPodMusicPlayer] nowPlayingItem]];
    if (key != nil) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSDictionary *stored = [defaults dictionaryForKey:ECLOffsetsDefaultsKey];
        if ([stored isKindOfClass:[NSDictionary class]] && [stored objectForKey:key] != nil) {
            NSMutableDictionary *offsets = [NSMutableDictionary dictionaryWithDictionary:stored];
            [offsets removeObjectForKey:key];
            [defaults setObject:offsets forKey:ECLOffsetsDefaultsKey];
            [defaults synchronize];
        }
        _offsetCacheKey = key;
        _offsetCacheValue = 0.0;
    } else {
        [self invalidateOffsetCache];
    }

    [self refreshForTime:[[MPMusicPlayerController iPodMusicPlayer] currentPlaybackTime]];
}

#pragma mark - Appearance settings

- (void)applySettings
{
    if (_view == nil) {
        return;
    }

    [_view setFontSize:[ECSyncedLyricsView preferredFontSize]];
    [_view setBackgroundOpacity:[ECSyncedLyricsView preferredBackgroundOpacity]];
    [_view setAutoScrollPause:[ECSyncedLyricsView preferredAutoScrollPause]];

    if (_view.superview != nil) {
        [self refreshForTime:[[MPMusicPlayerController iPodMusicPlayer] currentPlaybackTime]];
    }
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
