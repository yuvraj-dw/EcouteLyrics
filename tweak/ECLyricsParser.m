//
//  ECLyricsParser.m
//  EcouteLyrics
//

#import "ECLyricsParser.h"

NSString *const ECLyricsTimeKey = @"time";
NSString *const ECLyricsTextKey = @"text";

#pragma mark - Timestamps

// Parses the inside of a [..] tag as "mm:ss", "mm:ss.x", "mm:ss.xx" or
// "mm:ss.xxx". Returns NO when the tag is not a plain timestamp.
static BOOL ECLParseTimestamp(NSString *tag, NSTimeInterval *outSeconds)
{
    NSUInteger len = [tag length];
    if (len < 4 || len > 24) {
        return NO;
    }

    NSUInteger i = 0;
    NSUInteger start;

    double minutes = 0.0;
    start = i;
    while (i < len) {
        unichar c = [tag characterAtIndex:i];
        if (c < '0' || c > '9') {
            break;
        }
        minutes = minutes * 10.0 + (double)(c - '0');
        i++;
    }
    if (i == start || i >= len || [tag characterAtIndex:i] != ':') {
        return NO;
    }

    i++;  // ':'
    double seconds = 0.0;
    start = i;
    while (i < len) {
        unichar c = [tag characterAtIndex:i];
        if (c < '0' || c > '9') {
            break;
        }
        seconds = seconds * 10.0 + (double)(c - '0');
        i++;
    }
    if (i == start) {
        return NO;
    }

    double fraction = 0.0;
    if (i < len && [tag characterAtIndex:i] == '.') {
        i++;
        start = i;
        double scale = 1.0;
        while (i < len) {
            unichar c = [tag characterAtIndex:i];
            if (c < '0' || c > '9') {
                break;
            }
            fraction = fraction * 10.0 + (double)(c - '0');
            scale *= 10.0;
            i++;
        }
        if (i == start) {
            return NO;
        }
        fraction /= scale;
    }

    if (i != len) {
        return NO;
    }
    if (outSeconds != NULL) {
        *outSeconds = minutes * 60.0 + seconds + fraction;
    }
    return YES;
}

// Metadata tags whose whole line must be ignored.
static BOOL ECLIsMetadataKey(NSString *key)
{
    return [key isEqualToString:@"ar"]
        || [key isEqualToString:@"ti"]
        || [key isEqualToString:@"al"]
        || [key isEqualToString:@"by"]
        || [key isEqualToString:@"re"]
        || [key isEqualToString:@"ve"]
        || [key isEqualToString:@"length"]
        || [key isEqualToString:@"offset"];
}

#pragma mark - Enhanced (word) tags

// Removes <mm:ss.xx> word tags from a line of text, keeping the words.
static NSString *ECLStripWordTags(NSString *text)
{
    NSUInteger len = [text length];
    if (len == 0 || [text rangeOfString:@"<"].location == NSNotFound) {
        return text;
    }

    NSMutableString *result = [NSMutableString stringWithCapacity:len];
    NSUInteger i = 0;
    NSUInteger copied = 0;
    BOOL stripped = NO;

    while (i < len) {
        if ([text characterAtIndex:i] != '<') {
            i++;
            continue;
        }
        NSRange searchRange = NSMakeRange(i + 1, len - (i + 1));
        NSRange close = [text rangeOfString:@">" options:0 range:searchRange];
        if (close.location == NSNotFound) {
            break;
        }
        NSString *tag = [text substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
        NSTimeInterval ignored = 0.0;
        if (!ECLParseTimestamp(tag, &ignored)) {
            i++;  // not a word tag: leave it in place
            continue;
        }
        [result appendString:[text substringWithRange:NSMakeRange(copied, i - copied)]];
        i = close.location + 1;
        copied = i;
        stripped = YES;
    }

    if (!stripped) {
        return text;
    }
    if (copied < len) {
        [result appendString:[text substringFromIndex:copied]];
    }
    return result;
}

#pragma mark - Line parsing

static BOOL ECLIsSpace(unichar c)
{
    return [[NSCharacterSet whitespaceCharacterSet] characterIsMember:c];
}

// Appends every timed line found in `rawLine` to rawTimes / lineTexts.
// Timestamps are stored without the global offset; the offset is applied
// once, after every line has been scanned. First [offset:] tag wins.
static void ECLParseLine(NSString *rawLine,
                         NSMutableArray *rawTimes,
                         NSMutableArray *lineTexts,
                         NSTimeInterval *offsetSeconds,
                         BOOL *hasOffset)
{
    NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSUInteger len = [line length];
    if (len == 0) {
        return;
    }

    NSMutableArray *times = [NSMutableArray arrayWithCapacity:2];
    NSUInteger i = 0;
    BOOL isMetadata = NO;

    while (i < len) {
        if ([line characterAtIndex:i] != '[') {
            break;
        }
        NSRange searchRange = NSMakeRange(i + 1, len - (i + 1));
        NSRange close = [line rangeOfString:@"]" options:0 range:searchRange];
        if (close.location == NSNotFound) {
            break;
        }
        NSString *tag = [line substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];

        NSTimeInterval stamp = 0.0;
        if (ECLParseTimestamp(tag, &stamp)) {
            [times addObject:[NSNumber numberWithDouble:stamp]];
            i = close.location + 1;
            while (i < len && ECLIsSpace([line characterAtIndex:i])) {
                i++;
            }
            continue;
        }

        NSString *lower = [tag lowercaseString];

        if ([lower hasPrefix:@"offset:"]) {
            if (!*hasOffset) {
                NSString *value = [[tag substringFromIndex:7] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                *offsetSeconds = [value doubleValue] / 1000.0;
                *hasOffset = YES;
            }
            i = close.location + 1;
            while (i < len && ECLIsSpace([line characterAtIndex:i])) {
                i++;
            }
            continue;
        }

        NSRange colon = [lower rangeOfString:@":"];
        if (colon.location != NSNotFound && ECLIsMetadataKey([lower substringToIndex:colon.location])) {
            isMetadata = YES;
        }
        break;  // unknown / metadata tag: not a timed line
    }

    if (isMetadata || [times count] == 0) {
        return;
    }

    NSString *text = (i < len) ? [line substringFromIndex:i] : @"";
    text = ECLStripWordTags(text);
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    for (NSNumber *stamp in times) {
        [rawTimes addObject:stamp];
        [lineTexts addObject:text];
    }
}

#pragma mark - Sorting

// Stable order: time ascending, then original input order.
static NSInteger ECLCompareLineIndexes(id a, id b, void *context)
{
    NSArray *rawTimes = (__bridge NSArray *)context;
    NSUInteger ia = [a unsignedIntegerValue];
    NSUInteger ib = [b unsignedIntegerValue];
    double ta = [[rawTimes objectAtIndex:ia] doubleValue];
    double tb = [[rawTimes objectAtIndex:ib] doubleValue];

    if (ta < tb) {
        return NSOrderedAscending;
    }
    if (ta > tb) {
        return NSOrderedDescending;
    }
    if (ia < ib) {
        return NSOrderedAscending;
    }
    if (ia > ib) {
        return NSOrderedDescending;
    }
    return NSOrderedSame;
}

#pragma mark - Public API

@implementation ECLyricsParser

+ (NSArray *)parseLRC:(NSString *)text
{
    if (![text isKindOfClass:[NSString class]] || [text length] == 0) {
        return [NSArray array];
    }

    // Some editors save LRC files with a UTF-8 BOM; drop it so the first
    // tag is still recognised.
    if ([text characterAtIndex:0] == 0xFEFF) {
        text = [text substringFromIndex:1];
    }

    NSArray *rawLines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray *rawTimes = [NSMutableArray array];
    NSMutableArray *lineTexts = [NSMutableArray array];
    NSTimeInterval offset = 0.0;
    BOOL hasOffset = NO;

    for (NSString *rawLine in rawLines) {
        ECLParseLine(rawLine, rawTimes, lineTexts, &offset, &hasOffset);
    }

    NSUInteger count = [rawTimes count];
    if (count == 0) {
        return [NSArray array];
    }

    NSMutableArray *order = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger k = 0; k < count; k++) {
        [order addObject:[NSNumber numberWithUnsignedInteger:k]];
    }
    [order sortUsingFunction:ECLCompareLineIndexes context:(__bridge void *)rawTimes];

    NSMutableArray *lines = [NSMutableArray arrayWithCapacity:count];
    for (NSNumber *boxedIndex in order) {
        NSUInteger k = [boxedIndex unsignedIntegerValue];
        double time = [[rawTimes objectAtIndex:k] doubleValue] + offset;
        [lines addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                          [NSNumber numberWithDouble:time], ECLyricsTimeKey,
                          [lineTexts objectAtIndex:k], ECLyricsTextKey,
                          nil]];
    }

    return [NSArray arrayWithArray:lines];
}

+ (NSUInteger)indexForTime:(NSTimeInterval)t inLines:(NSArray *)lines
{
    if (![lines isKindOfClass:[NSArray class]] || [lines count] == 0) {
        return NSNotFound;
    }

    NSUInteger low = 0;
    NSUInteger high = [lines count];
    while (low < high) {
        NSUInteger mid = low + (high - low) / 2;
        id line = [lines objectAtIndex:mid];
        double time = 0.0;
        if ([line isKindOfClass:[NSDictionary class]]) {
            id value = [(NSDictionary *)line objectForKey:ECLyricsTimeKey];
            if ([value isKindOfClass:[NSNumber class]]) {
                time = [value doubleValue];
            }
        }
        if (time <= t) {
            low = mid + 1;
        } else {
            high = mid;
        }
    }

    if (low == 0) {
        return NSNotFound;
    }
    return low - 1;
}

@end
