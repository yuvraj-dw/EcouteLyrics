// ECProbe.xm - Milestone 0 diagnostic probe for Ecoute 1.2.5 (iOS 6.1.6).
// Read-only observation: appends to the app temp log (path shown on screen) and NSLog.
// Excluded from the shipping dylib by the Makefile's filter-out.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import <stdarg.h>
#import <dispatch/dispatch.h>
#import <string.h>

// Logos does not declare the hooked class's superclass; tell the compiler it is
// a UIViewController so `self` converts to the helper's parameter type.
@interface ECPlayerViewController : UIViewController
@end

static NSString *ECLLogPath(void) {
    static NSString *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ecoute_probe.log"];
    });
    return path;
}
static NSMutableString *gSummaryHeader = nil;
static NSMutableString *gArtworkSummary = nil;
static __unsafe_unretained UIViewController *gPlayerVC = nil;
static void ECLProbeLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[ECProbe] %@", msg);
    static NSLock *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    [lock lock];
    @try {
        NSString *logPath = ECLLogPath();
        if (![[NSFileManager defaultManager] fileExistsAtPath:logPath])
            [@"" writeToFile:logPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
        [fh seekToEndOfFile];
        [fh writeData:[[NSString stringWithFormat:@"%@ %@\n", [NSDate date], msg]
                       dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    } @catch (NSException *e) {}
    [lock unlock];
}
static NSString *ECLTrunc(NSString *s, NSUInteger max) {
    if (!s) return @"(nil)";
    NSString *flat = [s stringByReplacingOccurrencesOfString:@"\n" withString:@"\\n"];
    return flat.length <= max ? flat : [flat substringToIndex:max];
}
static NSString *ECLViewText(UIView *v) {
    if (![v respondsToSelector:@selector(text)]) return nil;
    @try {
        id t = [v valueForKey:@"text"];
        if ([t isKindOfClass:[NSString class]] && [t length]) return t;
    } @catch (NSException *e) {}
    return nil;
}
static void ECLDumpViewTree(UIView *view); static void ECLDumpNowPlaying(void);
static void ECLShowSummary(void);
static void ECLSummaryAppendRecognizers(UIView *art, NSMutableString *s);
static void ECLSummaryAppendNowPlaying(NSMutableString *s);
@interface ECLTapObserver : NSObject <UIGestureRecognizerDelegate> @end
@implementation ECLTapObserver
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o {
    return YES;  // never block Ecoute's own cover tap
}
- (void)handleTap:(UITapGestureRecognizer *)g {
    ECLProbeLog(@"ARTWORK TAPPED recognizer=%@ state=%d", NSStringFromClass([g class]), (int)g.state);
    gArtworkSummary = [NSMutableString string];
    UIView *art = g.view;
    if (art) {
        [gArtworkSummary appendFormat:@"artwork=%@ frame=%@\n", NSStringFromClass([art class]),
                                    NSStringFromCGRect(art.frame)];
        ECLSummaryAppendRecognizers(art, gArtworkSummary);
    } else {
        [gArtworkSummary appendString:@"artwork=(not found)\n"];
    }
    ECLSummaryAppendNowPlaying(gArtworkSummary);
    [self performSelector:@selector(dumpAfterTap) withObject:nil afterDelay:0.8];
}
- (void)dumpAfterTap {
    ECLProbeLog(@"---- post-tap key window tree ----");
    @try { ECLDumpViewTree([[UIApplication sharedApplication] keyWindow]); }
    @catch (NSException *e) { ECLProbeLog(@"key window dump failed: %@", e); }
    ECLProbeLog(@"---- now playing after tap ----");
    ECLDumpNowPlaying();
    ECLShowSummary();
}
- (void)closeSummary:(UIButton *)sender {
    UIWindow *win = sender.window;
    if (!win) win = [[UIApplication sharedApplication] keyWindow];
    [[win viewWithTag:9999] removeFromSuperview];
    [sender removeFromSuperview];
}
- (void)showSummary:(id)sender {
    ECLShowSummary();
}
@end
static ECLTapObserver *gTap = nil;  // recognizer targets are unretained
static void ECLAppendViewNode(UIView *v, NSMutableString *out, int depth, int *budget) {
    if (!v || depth > 12 || *budget <= 0) return;
    (*budget)--;
    NSString *pad = [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0];
    NSString *text = ECLViewText(v);
    NSString *extra = text ? [NSString stringWithFormat:@" text=\"%@\"", ECLTrunc(text, 80)] : @"";
    [out appendFormat:@"%@%@ frame=%@ hidden=%d%@\n", pad, NSStringFromClass([v class]),
                     NSStringFromCGRect(v.frame), v.hidden ? 1 : 0, extra];
    for (UIView *sub in v.subviews) ECLAppendViewNode(sub, out, depth + 1, budget);
}
static void ECLDumpViewTree(UIView *view) {
    if (!view) { ECLProbeLog(@"view tree: (nil)"); return; }
    NSMutableString *out = [NSMutableString string]; int budget = 300;
    ECLAppendViewNode(view, out, 0, &budget);
    ECLProbeLog(@"view tree from %@:\n%@", NSStringFromClass([view class]), out);
}
static NSString *ECLDescribeClass(Class cls) {
    NSMutableString *s = [NSMutableString string]; unsigned int n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    [s appendFormat:@"methods=%u", n];
    for (unsigned int i = 0; i < n; i++)
        [s appendFormat:@"\n    - %s types=%s", sel_getName(method_getName(ms[i])), method_getTypeEncoding(ms[i])];
    free(ms);
    Ivar *ivs = class_copyIvarList(cls, &n); [s appendFormat:@"\nivars=%u", n];
    for (unsigned int i = 0; i < n; i++)
        [s appendFormat:@"\n    - %s types=%s", ivar_getName(ivs[i]), ivar_getTypeEncoding(ivs[i])];
    free(ivs);
    return s;
}
static UIView *ECLFindArtwork(UIView *root, int depth) {
    if (!root || depth > 10) return nil;
    if ([NSStringFromClass([root class]) rangeOfString:@"Artwork" options:NSCaseInsensitiveSearch].location != NSNotFound)
        return root;
    for (UIView *sub in root.subviews) { UIView *f = ECLFindArtwork(sub, depth + 1); if (f) return f; }
    return nil;
}
static UIView *ECLArtworkView(UIViewController *vc) {
    UIView *art = nil;
    @try { id v = [vc valueForKey:@"artworkView"]; if ([v isKindOfClass:[UIView class]]) art = v; }
    @catch (NSException *e) {}
    return art ?: ECLFindArtwork(vc.view, 0);
}
static NSString *ECLTargetLine(id t) {
    Class tc = object_getClass(t);
    Ivar ti = tc ? class_getInstanceVariable(tc, "_target") : NULL;
    Ivar ai = tc ? class_getInstanceVariable(tc, "_action") : NULL;
    id tgt = ti ? object_getIvar(t, ti) : nil;
    SEL act = ai ? *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(ai)) : NULL;
    return [NSString stringWithFormat:@"targetClass=%@ action=%s",
            tgt ? NSStringFromClass([(NSObject *)tgt class]) : @"(nil)",
            act ? sel_getName(act) : "(nil)"];
}
static void ECLDumpRecognizers(UIView *view) {
    @try {
        NSArray *recs = view.gestureRecognizers;
        ECLProbeLog(@"gestureRecognizers on %@: %lu", NSStringFromClass([view class]), (unsigned long)recs.count);
        for (UIGestureRecognizer *g in recs) {
            ECLProbeLog(@"  %@ enabled=%d state=%d", NSStringFromClass([g class]), (int)g.enabled, (int)g.state);
            @try {
                for (id t in [g valueForKey:@"_targets"]) {
                    ECLProbeLog(@"    %@", ECLTargetLine(t));
                }
            } @catch (NSException *e) { ECLProbeLog(@"    _targets read failed: %@", e); }
        }
    } @catch (NSException *e) { ECLProbeLog(@"gestureRecognizers read failed: %@", e); }
}
static const void *ECLProbeTapKey = &ECLProbeTapKey;
static void ECLAttachProbeTap(UIView *art) {
    if (!art || objc_getAssociatedObject(art, ECLProbeTapKey)) return;
    if (!gTap) gTap = [ECLTapObserver new];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:gTap action:@selector(handleTap:)];
    tap.cancelsTouchesInView = NO; tap.delaysTouchesEnded = NO; tap.delegate = gTap;
    [art addGestureRecognizer:tap];
    objc_setAssociatedObject(art, ECLProbeTapKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ECLProbeLog(@"probe tap installed on %@", NSStringFromClass([art class]));
}
static void ECLSummaryHeaderInit(void) {
    gSummaryHeader = [NSMutableString string];
    [gSummaryHeader appendString:@"ECPROBE SUMMARY\n"];
    NSProcessInfo *pi = [NSProcessInfo processInfo];
    [gSummaryHeader appendFormat:@"process=%@\nbundle=%@\n", pi.processName,
                                [[NSBundle mainBundle] bundleIdentifier]];
}
static void ECLSummaryAppendClasses(NSArray *ec) {
    if (!gSummaryHeader) return;
    NSUInteger total = ec.count;
    NSUInteger shown = total > 40 ? 40 : total;
    NSMutableString *names = [NSMutableString string];
    for (NSUInteger i = 0; i < shown; i++) {
        if (i) [names appendString:@", "];
        [names appendString:[ec objectAtIndex:i]];
    }
    [gSummaryHeader appendFormat:@"EC* classes (%lu): %@", (unsigned long)total,
                                names.length ? names : @"(none)"];
    if (total > shown)
        [gSummaryHeader appendFormat:@" ... (+%lu more)", (unsigned long)(total - shown)];
    [gSummaryHeader appendString:@"\n"];
}
static NSArray *ECLInterestingKeys(void) {
    static NSArray *keys = nil;
    if (!keys) keys = @[@"Label", @"Text", @"Lyric", @"Overlay", @"Flip", @"Artwork",
                        @"Player", @"Scroll", @"Cover", @"Rating", @"Star"];
    return keys;
}
static BOOL ECLIsInterestingView(UIView *v, NSString *text) {
    if (text.length) return YES;
    NSString *cls = NSStringFromClass([v class]);
    for (NSString *key in ECLInterestingKeys()) {
        if ([cls rangeOfString:key options:NSCaseInsensitiveSearch].location != NSNotFound)
            return YES;
    }
    return NO;
}
static void ECLSummaryAppendInteresting(UIView *v, NSMutableString *s, int depth, int *budget) {
    if (!v || depth > 30 || *budget <= 0) return;
    NSString *text = ECLViewText(v);
    if (ECLIsInterestingView(v, text)) {
        (*budget)--;
        NSUInteger spaces = (NSUInteger)((depth > 10 ? 10 : depth) * 2);
        NSString *pad = [@"" stringByPaddingToLength:spaces withString:@" " startingAtIndex:0];
        [s appendFormat:@"%@%@ frame=%@ hidden=%d", pad, NSStringFromClass([v class]),
                        NSStringFromCGRect(v.frame), v.hidden ? 1 : 0];
        if (text) [s appendFormat:@" text=\"%@\"", ECLTrunc(text, 80)];
        [s appendString:@"\n"];
    }
    for (UIView *sub in v.subviews) ECLSummaryAppendInteresting(sub, s, depth + 1, budget);
}
static void ECLSummaryAppendRecognizers(UIView *art, NSMutableString *s) {
    @try {
        NSArray *recs = art.gestureRecognizers;
        [s appendFormat:@"recognizers=%lu\n", (unsigned long)recs.count];
        for (UIGestureRecognizer *g in recs) {
            [s appendFormat:@"  %@ enabled=%d state=%d\n", NSStringFromClass([g class]),
                            (int)g.enabled, (int)g.state];
            @try {
                NSArray *targets = [g valueForKey:@"_targets"];
                if (![targets isKindOfClass:[NSArray class]]) {
                    [s appendString:@"    _targets unavailable\n"];
                    continue;
                }
                for (id t in targets) [s appendFormat:@"    %@\n", ECLTargetLine(t)];
            } @catch (NSException *e) {
                [s appendFormat:@"    _targets read failed: %@\n", e];
            }
        }
    } @catch (NSException *e) { [s appendFormat:@"recognizers read failed: %@\n", e]; }
}
static void ECLSummaryAppendNowPlaying(NSMutableString *s) {
    @try {
        MPMusicPlayerController *p = [MPMusicPlayerController iPodMusicPlayer];
        MPMediaItem *item = p.nowPlayingItem;
        if (!item) {
            [s appendFormat:@"nowPlaying=(nil) state=%d\n", (int)p.playbackState];
            return;
        }
        NSString *title = [item valueForProperty:MPMediaItemPropertyTitle];
        NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist];
        NSString *lyrics = [item valueForProperty:MPMediaItemPropertyLyrics];
        [s appendFormat:@"nowPlaying: \"%@\" - \"%@\"\n", title ?: @"(nil)", artist ?: @"(nil)"];
        [s appendFormat:@"lyrics: length=%lu prefix=\"%@\"\n",
                        (unsigned long)lyrics.length, ECLTrunc(lyrics, 80)];
    } @catch (NSException *e) { [s appendFormat:@"nowPlaying read failed: %@\n", e]; }
}
static NSString *ECLSummaryCompose(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendString:gSummaryHeader ?: @"ECPROBE SUMMARY\n(header missing)\n"];
    UIView *root = gPlayerVC ? gPlayerVC.view : nil;
    if (gArtworkSummary) {
        [s appendString:gArtworkSummary];
    } else {
        UIView *art = gPlayerVC ? ECLArtworkView(gPlayerVC) : nil;
        if (art) {
            [s appendFormat:@"artwork=%@ frame=%@\n", NSStringFromClass([art class]),
                            NSStringFromCGRect(art.frame)];
            ECLSummaryAppendRecognizers(art, s);
        } else {
            [s appendString:@"artwork=(not found)\n"];
        }
        ECLSummaryAppendNowPlaying(s);
    }
    if (root) {
        [s appendString:@"\n--- post-tap views ---\n"];
        int budget = 80;
        ECLSummaryAppendInteresting(root, s, 0, &budget);
        if (budget <= 0) [s appendString:@"... (80-node cap reached)\n"];
    } else {
        [s appendString:@"\npost-tap views: ECPlayerViewController not captured\n"];
    }
    [s appendFormat:@"\nlog file: %@\n", ECLLogPath()];
    return s;
}
static void ECLShowSummary(void) {
    UIWindow *win = [[UIApplication sharedApplication] keyWindow];
    if (!win) return;
    UIView *old = [win viewWithTag:9999];
    if (old) {
        if ([old isKindOfClass:[UITextView class]]) ((UITextView *)old).text = ECLSummaryCompose();
        return;
    }
    CGRect b = win.bounds;
    CGFloat top = 50.0f;
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(0, top, b.size.width, b.size.height - top)];
    tv.tag = 9999;
    tv.text = ECLSummaryCompose();
    tv.editable = NO;
    tv.scrollEnabled = YES;
    tv.backgroundColor = [UIColor colorWithWhite:0.05f alpha:0.97f];
    tv.textColor = [UIColor whiteColor];
    UIFont *courier = [UIFont fontWithName:@"Courier" size:10.0f];
    tv.font = courier ? courier : [UIFont systemFontOfSize:10.0f];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:tv];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.tag = 9998;
    close.frame = CGRectMake(b.size.width - 84.0f, 22.0f, 76.0f, 26.0f);
    close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    [close setTitle:@"Close" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    close.backgroundColor = [UIColor colorWithWhite:0.3f alpha:1.0f];
    close.titleLabel.font = [UIFont boldSystemFontOfSize:12.0f];
    if (!gTap) gTap = [ECLTapObserver new];
    [close addTarget:gTap action:@selector(closeSummary:) forControlEvents:UIControlEventTouchUpInside];
    [win addSubview:close];
}
static UIButton *gProbeButton = nil;
static void ECLInstallProbeButton(void) {
    if (gProbeButton) return;
    UIWindow *win = [[UIApplication sharedApplication] keyWindow];
    if (!win) return;
    if (!gTap) gTap = [ECLTapObserver new];
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(8.0f, 26.0f, 54.0f, 26.0f);
    b.backgroundColor = [UIColor colorWithWhite:0.15f alpha:0.85f];
    [b setTitle:@"Probe" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:10.0f];
    [b addTarget:gTap action:@selector(showSummary:) forControlEvents:UIControlEventTouchUpInside];
    [win addSubview:b];
    [win bringSubviewToFront:b];
    gProbeButton = b;
}
static void ECLDumpNowPlaying(void) {
    @try {
        MPMusicPlayerController *p = [MPMusicPlayerController iPodMusicPlayer];
        MPMediaItem *item = p.nowPlayingItem;
        if (!item) { ECLProbeLog(@"nowPlayingItem=(nil) state=%d t=%.2f", (int)p.playbackState, p.currentPlaybackTime); return; }
        NSString *lyrics = [item valueForProperty:MPMediaItemPropertyLyrics];
        ECLProbeLog(@"nowPlaying: \"%@\" - \"%@\" t=%.2f state=%d", [item valueForProperty:MPMediaItemPropertyTitle],
                    [item valueForProperty:MPMediaItemPropertyArtist], p.currentPlaybackTime, (int)p.playbackState);
        ECLProbeLog(@"lyrics: length=%lu prefix=\"%@\"", (unsigned long)lyrics.length, ECLTrunc(lyrics, 80));
    } @catch (NSException *e) { ECLProbeLog(@"nowPlaying read failed: %@", e); }
}
static void ECLEnumerateECClasses(void) {
    int count = objc_getClassList(NULL, 0);
    Class *classes = count > 0 ? (Class *)malloc(sizeof(Class) * (size_t)count) : NULL;
    count = classes ? objc_getClassList(classes, count) : 0;
    NSMutableArray *ec = [NSMutableArray array], *pl = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        NSString *name = [NSString stringWithUTF8String:class_getName(classes[i])];
        if ([name hasPrefix:@"EC"]) [ec addObject:name];
        if ([name rangeOfString:@"Player" options:NSCaseInsensitiveSearch].location != NSNotFound) [pl addObject:name];
    }
    free(classes);
    [ec sortUsingSelector:@selector(compare:)]; [pl sortUsingSelector:@selector(compare:)];
    ECLSummaryAppendClasses(ec);
    ECLProbeLog(@"EC* classes (%lu): %@", (unsigned long)ec.count, [ec componentsJoinedByString:@", "]);
    ECLProbeLog(@"*Player* classes (%lu): %@", (unsigned long)pl.count, [pl componentsJoinedByString:@", "]);
}
static void ECLProbeViewController(__unsafe_unretained UIViewController *vc, const char *phase) {
    @try {
        Class cls = [vc class];
        if (strcmp(phase, "viewDidAppear") == 0) gPlayerVC = vc;
        ECLProbeLog(@"==== %s %@ (%p) ====", phase, NSStringFromClass(cls), vc);
        ECLProbeLog(@"[%@] %@", NSStringFromClass(cls), ECLDescribeClass(cls));
        ECLDumpViewTree(vc.view);
        UIView *art = ECLArtworkView(vc);
        ECLProbeLog(@"artworkView: %@", art ? NSStringFromClass([art class]) : @"(not found)");
        if (art) {
            ECLProbeLog(@"artwork frame=%@", NSStringFromCGRect(art.frame));
            ECLDumpRecognizers(art);
            ECLAttachProbeTap(art);
        }
        ECLInstallProbeButton();
        ECLDumpNowPlaying();
    } @catch (NSException *e) { ECLProbeLog(@"probe failed in %s: %@", phase, e); }
}
%group ECProbeGroup
%hook ECPlayerViewController
- (void)viewDidLoad {
    %orig;
    @try { ECLProbeViewController(self, "viewDidLoad"); }
    @catch (NSException *e) { ECLProbeLog(@"viewDidLoad probe failed: %@", e); }
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    @try { ECLProbeViewController(self, "viewDidAppear"); }
    @catch (NSException *e) { ECLProbeLog(@"viewDidAppear probe failed: %@", e); }
}
%end
%end
%ctor {
    @autoreleasepool {
        ECLSummaryHeaderInit();
        ECLProbeLog(@"=== ECProbe start ===");
        ECLProbeLog(@"log path=%@", ECLLogPath());
        NSProcessInfo *pi = [NSProcessInfo processInfo];
        ECLProbeLog(@"process=%@ pid=%d", pi.processName, pi.processIdentifier);
        ECLProbeLog(@"bundle=%@", [[NSBundle mainBundle] bundleIdentifier]);
        ECLEnumerateECClasses();
        Class cls = objc_getClass("ECPlayerViewController");
        ECLProbeLog(@"ECPlayerViewController=%@ superclass=%@", cls ? @"present" : @"MISSING",
                    cls ? NSStringFromClass(class_getSuperclass(cls)) : @"(nil)");
        [gSummaryHeader appendFormat:@"ECPlayerViewController=%@", cls ? @"present" : @"MISSING"];
        if (cls) [gSummaryHeader appendFormat:@" superclass=%@", NSStringFromClass(class_getSuperclass(cls))];
        [gSummaryHeader appendString:@"\n"];
        if (cls) {
            @try {
                %init(ECProbeGroup); ECLProbeLog(@"hooks installed");
            } @catch (NSException *e) { ECLProbeLog(@"%%init failed: %@", e); }
        } else {
            ECLProbeLog(@"ECPlayerViewController missing; hooks NOT installed");
        }
    }
}
