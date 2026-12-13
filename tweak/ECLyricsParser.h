//
//  ECLyricsParser.h
//  EcouteLyrics
//
//  Turns LRC text (plain or enhanced, as stored in the lyrics tag) into an
//  ordered array of timed lines. Foundation only; safe on iOS 6 / armv7.
//
//  Supported syntax:
//    [mm:ss]            [mm:ss.xx]            [mm:ss.xxx]
//    multiple timestamps per line:  [00:10.00][00:20.00]Chorus
//    [offset:+/-ms]     applied to every line (global, first tag wins)
//    metadata tags:     [ar:] [ti:] [al:] [by:] [re:] [ve:] [length:]
//    enhanced word tags: <mm:ss.xx> inside the text (stripped, text kept)
//    blank lines, LF / CRLF / CR line endings
//
//  A line is only kept when it starts with at least one valid timestamp and
//  is not a metadata tag.
//

#import <Foundation/Foundation.h>

// Keys of the dictionaries returned by +parseLRC:.
//   ECLyricsTimeKey -> NSNumber (double, seconds from the start of the track)
//   ECLyricsTextKey -> NSString (line text, never nil)
extern NSString *const ECLyricsTimeKey;  // @"time"
extern NSString *const ECLyricsTextKey;  // @"text"

@interface ECLyricsParser : NSObject

// Parses LRC text into an array of @{@"time": NSNumber, @"text": NSString},
// sorted ascending by time. Equal timestamps keep their input order.
// Returns an empty array for nil / empty input or when no valid timed line
// is found. Never returns nil.
+ (NSArray *)parseLRC:(NSString *)text;

// Index of the last line whose time is <= t, or NSNotFound when t is before
// the first line (or when `lines` is nil / empty). `lines` must be sorted, as
// returned by +parseLRC:. Runs a binary search.
+ (NSUInteger)indexForTime:(NSTimeInterval)t inLines:(NSArray *)lines;

@end
