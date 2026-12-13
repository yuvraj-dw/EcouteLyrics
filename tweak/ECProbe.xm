// ECProbe.xm - Milestone 0 diagnostic probe for Ecoute 1.2.5 (iOS 6.1.6).
// Read-only observation: appends to /tmp/ecoute_probe.log and NSLog.
// Excluded from the shipping dylib by the Makefile's filter-out.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import <stdarg.h>
#import <dispatch/dispatch.h>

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
static void ECLDumpViewTree(UIView *view); static void ECLDumpNowPlaying(void);
@interface ECLTapObserver : NSObject <UIGestureRecognizerDelegate> @end
@implementation ECLTapObserver
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o {
    return YES;  // never block Ecoute's own cover tap
}
- (void)handleTap:(UITapGestureRecognizer *)g {
    ECLProbeLog(@"ARTWORK TAPPED recognizer=%@ state=%d", NSStringFromClass([g class]), (int)g.state);
    [self performSelector:@selector(dumpAfterTap) withObject:nil afterDelay:0.8];
}
- (void)dumpAfterTap {
    ECLProbeLog(@"---- post-tap key window tree ----");
    @try { ECLDumpViewTree([[UIApplication sharedApplication] keyWindow]); }
    @catch (NSException *e) { ECLProbeLog(@"key window dump failed: %@", e); }
    ECLProbeLog(@"---- now playing after tap ----");
    ECLDumpNowPlaying();
}
@end
static ECLTapObserver *gTap = nil;  // recognizer targets are unretained
static void ECLAppendViewNode(UIView *v, NSMutableString *out, int depth, int *budget) {
    if (!v || depth > 12 || *budget <= 0) return;
    (*budget)--;
    NSString *pad = [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0];
    NSString *extra = @"";
    if ([v respondsToSelector:@selector(text)]) {
        @try { NSString *t = [v valueForKey:@"text"];
            if ([t isKindOfClass:[NSString class]] && t.length)
                extra = [NSString stringWithFormat:@" text=\"%@\"", ECLTrunc(t, 80)];
        } @catch (NSException *e) {}
    }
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
static void ECLDumpRecognizers(UIView *view) {
    @try {
        NSArray *recs = view.gestureRecognizers;
        ECLProbeLog(@"gestureRecognizers on %@: %lu", NSStringFromClass([view class]), (unsigned long)recs.count);
        for (UIGestureRecognizer *g in recs) {
            ECLProbeLog(@"  %@ enabled=%d state=%d", NSStringFromClass([g class]), (int)g.enabled, (int)g.state);
            @try {
                for (id t in [g valueForKey:@"_targets"]) {
                    Class tc = object_getClass(t);
                    Ivar ti = tc ? class_getInstanceVariable(tc, "_target") : NULL;
                    Ivar ai = tc ? class_getInstanceVariable(tc, "_action") : NULL;
                    id tgt = ti ? object_getIvar(t, ti) : nil;
                    SEL act = ai ? *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(ai)) : NULL;
                    ECLProbeLog(@"    targetClass=%@ action=%s", tgt ? NSStringFromClass([(NSObject *)tgt class]) : @"(nil)",
                                act ? sel_getName(act) : "(nil)");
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
    ECLProbeLog(@"EC* classes (%lu): %@", (unsigned long)ec.count, [ec componentsJoinedByString:@", "]);
    ECLProbeLog(@"*Player* classes (%lu): %@", (unsigned long)pl.count, [pl componentsJoinedByString:@", "]);
}
static void ECLProbeViewController(__unsafe_unretained UIViewController *vc, const char *phase) {
    @try {
        Class cls = [vc class];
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
        ECLProbeLog(@"=== ECProbe start ===");
        ECLProbeLog(@"log path=%@", ECLLogPath());
        NSProcessInfo *pi = [NSProcessInfo processInfo];
        ECLProbeLog(@"process=%@ pid=%d", pi.processName, pi.processIdentifier);
        ECLProbeLog(@"bundle=%@", [[NSBundle mainBundle] bundleIdentifier]);
        ECLEnumerateECClasses();
        Class cls = objc_getClass("ECPlayerViewController");
        ECLProbeLog(@"ECPlayerViewController=%@ superclass=%@", cls ? @"present" : @"MISSING",
                    cls ? NSStringFromClass(class_getSuperclass(cls)) : @"(nil)");
        if (cls) {
            @try {
                %init(ECProbeGroup); ECLProbeLog(@"hooks installed");
            } @catch (NSException *e) { ECLProbeLog(@"%%init failed: %@", e); }
        } else {
            ECLProbeLog(@"ECPlayerViewController missing; hooks NOT installed");
        }
    }
}
