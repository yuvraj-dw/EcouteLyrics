//
//  parser_tests.m
//  EcouteLyrics — host-side tests for ECLyricsParser
//
//  Plain main() with assertions, no XCTest. Build & run with run_tests.sh
//  (macOS or Linux + GNUstep Foundation):
//
//    clang -fobjc-arc -framework Foundation parser_tests.m \
//          ../tweak/ECLyricsParser.m -o /tmp/parser_tests && /tmp/parser_tests
//

#import <Foundation/Foundation.h>
#import <math.h>
#import <stdio.h>
#import <stdlib.h>

#import "../tweak/ECLyricsParser.h"

static int gChecks = 0;
static int gFailures = 0;

static void ECLCheckImpl(BOOL ok, const char *what, int line)
{
    gChecks++;
    if (!ok) {
        gFailures++;
        fprintf(stderr, "FAIL (line %d): %s\n", line, what);
    }
}

#define CHECK(cond, what) ECLCheckImpl((cond), (what), __LINE__)

#pragma mark - Helpers

static NSDictionary *LineAt(NSArray *lines, NSUInteger index)
{
    if (lines == nil || index >= [lines count]) {
        return nil;
    }
    return [lines objectAtIndex:index];
}

static double TimeAt(NSArray *lines, NSUInteger index)
{
    NSNumber *value = [LineAt(lines, index) objectForKey:ECLyricsTimeKey];
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : NAN;
}

static NSString *TextAt(NSArray *lines, NSUInteger index)
{
    id value = [LineAt(lines, index) objectForKey:ECLyricsTextKey];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static BOOL Near(double a, double b)
{
    return fabs(a - b) < 1e-6;
}

#pragma mark - Tests

static void TestBasicFormats(void)
{
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:12.00]Hello"];
    CHECK([lines count] == 1, "basic: one timed line");
    CHECK(Near(TimeAt(lines, 0), 12.0), "basic: [mm:ss.xx] -> 12.0s");
    CHECK([TextAt(lines, 0) isEqualToString:@"Hello"], "basic: text kept");

    // No fraction: [mm:ss]
    lines = [ECLyricsParser parseLRC:@"[01:05]Minute"];
    CHECK([lines count] == 1, "mm:ss: one line");
    CHECK(Near(TimeAt(lines, 0), 65.0), "mm:ss -> 65.0s");
    CHECK([TextAt(lines, 0) isEqualToString:@"Minute"], "mm:ss: text kept");

    // Three fraction digits.
    lines = [ECLyricsParser parseLRC:@"[00:01.234]Precise"];
    CHECK([lines count] == 1, "mm:ss.xxx: one line");
    CHECK(Near(TimeAt(lines, 0), 1.234), "mm:ss.xxx -> 1.234s");

    // One fraction digit.
    lines = [ECLyricsParser parseLRC:@"[00:02.5]Half"];
    CHECK([lines count] == 1, "mm:ss.x: one line");
    CHECK(Near(TimeAt(lines, 0), 2.5), "mm:ss.x -> 2.5s");

    // Two fraction digits, .50.
    lines = [ECLyricsParser parseLRC:@"[00:02.50]HalfTwo"];
    CHECK([lines count] == 1, "mm:ss.50: one line");
    CHECK(Near(TimeAt(lines, 0), 2.5), "mm:ss.50 -> 2.5s");

    // Timed line with no text is still a line.
    lines = [ECLyricsParser parseLRC:@"[00:01.00]"];
    CHECK([lines count] == 1, "empty timed line: kept");
    CHECK([TextAt(lines, 0) isEqualToString:@""], "empty timed line: empty text");
}

static void TestMultipleTimestamps(void)
{
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:10.00][00:20.50]Chorus"];
    CHECK([lines count] == 2, "multi-stamp: two lines");
    CHECK(Near(TimeAt(lines, 0), 10.0), "multi-stamp: first time 10.0");
    CHECK(Near(TimeAt(lines, 1), 20.5), "multi-stamp: second time 20.5");
    CHECK([TextAt(lines, 0) isEqualToString:@"Chorus"], "multi-stamp: first text");
    CHECK([TextAt(lines, 1) isEqualToString:@"Chorus"], "multi-stamp: second text");

    // Three stamps and a space between tags.
    lines = [ECLyricsParser parseLRC:@"[00:01.00] [00:02.00][00:03.00]Again"];
    CHECK([lines count] == 3, "three stamps: three lines");
    CHECK(Near(TimeAt(lines, 0), 1.0), "three stamps: 1.0");
    CHECK(Near(TimeAt(lines, 1), 2.0), "three stamps: 2.0");
    CHECK(Near(TimeAt(lines, 2), 3.0), "three stamps: 3.0");
}

static void TestOffset(void)
{
    // Positive offset: +500 ms added to every line.
    NSArray *lines = [ECLyricsParser parseLRC:@"[offset:+500]\n[00:01.00]A\n[00:02.00]B"];
    CHECK([lines count] == 2, "offset+: two lines");
    CHECK(Near(TimeAt(lines, 0), 1.5), "offset+500: 1.0 -> 1.5");
    CHECK(Near(TimeAt(lines, 1), 2.5), "offset+500: 2.0 -> 2.5");

    // Negative offset: -250 ms.
    lines = [ECLyricsParser parseLRC:@"[offset:-250]\n[00:01.00]A"];
    CHECK([lines count] == 1, "offset-: one line");
    CHECK(Near(TimeAt(lines, 0), 0.75), "offset-250: 1.0 -> 0.75");

    // Offset declared after the first line still applies globally.
    lines = [ECLyricsParser parseLRC:@"[00:01.00]A\n[offset:-100]\n[00:02.00]B"];
    CHECK([lines count] == 2, "late offset: two lines");
    CHECK(Near(TimeAt(lines, 0), 0.9), "late offset: 1.0 -> 0.9");
    CHECK(Near(TimeAt(lines, 1), 1.9), "late offset: 2.0 -> 1.9");
}

static void TestMetadataIgnored(void)
{
    NSString *text =
        @"[ar:The Strokes]\n"
        @"[ti:Reptilia]\n"
        @"[al:Room On Fire]\n"
        @"[by:lrc author]\n"
        @"[re:EcouteLyrics]\n"
        @"[ve:1.0]\n"
        @"[length:03:38]\n"
        @"[00:07.25]Real line";

    NSArray *lines = [ECLyricsParser parseLRC:text];
    CHECK([lines count] == 1, "metadata: only timed line kept");
    CHECK(Near(TimeAt(lines, 0), 7.25), "metadata: time preserved");
    CHECK([TextAt(lines, 0) isEqualToString:@"Real line"], "metadata: timed text preserved");

    // Metadata only -> empty array.
    lines = [ECLyricsParser parseLRC:@"[ti:Only tags]\n[ar:Nobody]"];
    CHECK([lines count] == 0, "metadata only: empty array");
}

static void TestBlankLinesAndCRLF(void)
{
    NSString *text = @"\r\n[00:01.00]A\r\n\r\n[00:02.00]B\r\n";
    NSArray *lines = [ECLyricsParser parseLRC:text];
    CHECK([lines count] == 2, "CRLF: two lines");
    CHECK(Near(TimeAt(lines, 0), 1.0), "CRLF: first time");
    CHECK([TextAt(lines, 0) isEqualToString:@"A"], "CRLF: first text (no \\r)");
    CHECK(Near(TimeAt(lines, 1), 2.0), "CRLF: second time");
    CHECK([TextAt(lines, 1) isEqualToString:@"B"], "CRLF: second text (no \\r)");

    // Lone CR and LF mixed.
    lines = [ECLyricsParser parseLRC:@"[00:03.00]C\r[00:04.00]D\n"];
    CHECK([lines count] == 2, "mixed newlines: two lines");
    CHECK([TextAt(lines, 0) isEqualToString:@"C"], "mixed newlines: first text");
    CHECK([TextAt(lines, 1) isEqualToString:@"D"], "mixed newlines: second text");

    // Blank / whitespace-only lines do not produce entries.
    lines = [ECLyricsParser parseLRC:@"   \n\n\t\n"];
    CHECK([lines count] == 0, "blank lines only: empty array");
}

static void TestEnhancedWordTags(void)
{
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:05.00]<00:05.00>Hello <00:06.50>world"];
    CHECK([lines count] == 1, "enhanced: one line");
    CHECK(Near(TimeAt(lines, 0), 5.0), "enhanced: line time kept");
    CHECK([TextAt(lines, 0) isEqualToString:@"Hello world"], "enhanced: word tags stripped, words kept");

    lines = [ECLyricsParser parseLRC:@"[00:01.00]<00:01.00>One"];
    CHECK([TextAt(lines, 0) isEqualToString:@"One"], "enhanced: leading tag stripped");

    // Non-timestamp angle brackets must survive.
    lines = [ECLyricsParser parseLRC:@"[00:01.00]a <b> c"];
    CHECK([TextAt(lines, 0) isEqualToString:@"a <b> c"], "enhanced: non-timestamp angle brackets kept");
}

static void TestSortingAndDuplicates(void)
{
    NSString *text = @"[00:30.00]C\n[00:10.00]A\n[00:20.00]B\n[00:10.00]A2";
    NSArray *lines = [ECLyricsParser parseLRC:text];
    CHECK([lines count] == 4, "sorting: four lines");
    CHECK(Near(TimeAt(lines, 0), 10.0), "sorting: 10 first");
    CHECK(Near(TimeAt(lines, 1), 10.0), "sorting: second 10");
    CHECK(Near(TimeAt(lines, 2), 20.0), "sorting: 20 next");
    CHECK(Near(TimeAt(lines, 3), 30.0), "sorting: 30 last");
    CHECK([TextAt(lines, 0) isEqualToString:@"A"], "duplicates: first stays first");
    CHECK([TextAt(lines, 1) isEqualToString:@"A2"], "duplicates: second stays second");
    CHECK([TextAt(lines, 2) isEqualToString:@"B"], "sorting: B at index 2");
    CHECK([TextAt(lines, 3) isEqualToString:@"C"], "sorting: C at index 3");
}

static void TestTextEdgeCases(void)
{
    // Brackets after the leading timestamps belong to the text.
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:01.00]Hello [world]"];
    CHECK([lines count] == 1, "brackets in text: one line");
    CHECK([TextAt(lines, 0) isEqualToString:@"Hello [world]"], "brackets in text: preserved");

    // Text with colons is fine.
    lines = [ECLyricsParser parseLRC:@"[00:01.00]Time: 4:44"];
    CHECK([TextAt(lines, 0) isEqualToString:@"Time: 4:44"], "colon in text: preserved");

    // Untimed lines are dropped entirely.
    lines = [ECLyricsParser parseLRC:@"Just plain lyrics\nNo timing here"];
    CHECK([lines count] == 0, "untimed text: empty array");

    lines = [ECLyricsParser parseLRC:@"[Verse 1]\n[Chorus]"];
    CHECK([lines count] == 0, "non-timestamp tags: empty array");

    lines = [ECLyricsParser parseLRC:@"[00:xx]Malformed"];
    CHECK([lines count] == 0, "malformed timestamp: dropped");

    lines = [ECLyricsParser parseLRC:@"[00:12.00]A\n[bad]B\n[00:13.00]C"];
    CHECK([lines count] == 2, "mixed good/bad lines: good ones kept");

    // Leading whitespace before a timestamp is tolerated.
    lines = [ECLyricsParser parseLRC:@"   [00:01.00]Indented"];
    CHECK([lines count] == 1, "leading whitespace: one line");
    CHECK([TextAt(lines, 0) isEqualToString:@"Indented"], "leading whitespace: trimmed text");

    // A UTF-8 BOM before the first tag must not hide it.
    lines = [ECLyricsParser parseLRC:@"\uFEFF[00:02.00]BOM"];
    CHECK([lines count] == 1, "BOM: first timestamp still parsed");
    CHECK([TextAt(lines, 0) isEqualToString:@"BOM"], "BOM: text preserved");
}

static void TestNilAndEmpty(void)
{
    CHECK([[ECLyricsParser parseLRC:nil] count] == 0, "nil input: empty array");
    CHECK([[ECLyricsParser parseLRC:@""] count] == 0, "empty input: empty array");
    CHECK([[ECLyricsParser parseLRC:@"\n"] count] == 0, "newline-only input: empty array");

    NSArray *lines = [ECLyricsParser parseLRC:nil];
    CHECK(lines != nil && [lines isKindOfClass:[NSArray class]], "nil input: returns an NSArray");
}

static void TestDictionaryShape(void)
{
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:01.00]Shape"];
    CHECK([lines count] == 1, "shape: one line");
    NSDictionary *line = LineAt(lines, 0);
    CHECK([line isKindOfClass:[NSDictionary class]], "shape: entry is a dictionary");
    CHECK([[line objectForKey:ECLyricsTimeKey] isKindOfClass:[NSNumber class]], "shape: time is NSNumber");
    CHECK([[line objectForKey:ECLyricsTextKey] isKindOfClass:[NSString class]], "shape: text is NSString");
    CHECK([[line allKeys] count] == 2, "shape: exactly time and text keys");
}

static void TestIndexForTime(void)
{
    NSArray *lines = [ECLyricsParser parseLRC:@"[00:10.00]A\n[00:10.00]A2\n[00:20.00]B\n[00:30.00]C"];

    CHECK([ECLyricsParser indexForTime:5.0 inLines:lines] == NSNotFound, "index: before first -> NSNotFound");
    CHECK([ECLyricsParser indexForTime:9.999 inLines:lines] == NSNotFound, "index: just before first -> NSNotFound");
    CHECK([ECLyricsParser indexForTime:10.0 inLines:lines] == 1, "index: exactly 10 -> last of duplicates (1)");
    CHECK([ECLyricsParser indexForTime:19.99 inLines:lines] == 1, "index: between 10 and 20 -> 1");
    CHECK([ECLyricsParser indexForTime:20.0 inLines:lines] == 2, "index: exactly 20 -> 2");
    CHECK([ECLyricsParser indexForTime:25.0 inLines:lines] == 2, "index: between 20 and 30 -> 2");
    CHECK([ECLyricsParser indexForTime:30.0 inLines:lines] == 3, "index: exactly 30 -> 3");
    CHECK([ECLyricsParser indexForTime:9999.0 inLines:lines] == 3, "index: after last -> last");

    // Single line.
    NSArray *single = [ECLyricsParser parseLRC:@"[00:05.00]Only"];
    CHECK([ECLyricsParser indexForTime:4.9 inLines:single] == NSNotFound, "index single: before -> NSNotFound");
    CHECK([ECLyricsParser indexForTime:5.0 inLines:single] == 0, "index single: equal -> 0");
    CHECK([ECLyricsParser indexForTime:6.0 inLines:single] == 0, "index single: after -> 0");

    // Empty / nil.
    CHECK([ECLyricsParser indexForTime:1.0 inLines:[NSArray array]] == NSNotFound, "index: empty array -> NSNotFound");
    CHECK([ECLyricsParser indexForTime:1.0 inLines:nil] == NSNotFound, "index: nil array -> NSNotFound");

    // A line without a time key behaves as time 0 (defensive, does not crash).
    NSArray *defensive = [NSArray arrayWithObject:[NSDictionary dictionaryWithObject:@"no time" forKey:ECLyricsTextKey]];
    CHECK([ECLyricsParser indexForTime:1.0 inLines:defensive] == 0, "index: missing time key treated as 0");
    CHECK([ECLyricsParser indexForTime:-1.0 inLines:defensive] == NSNotFound, "index: missing time key before 0 -> NSNotFound");
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        TestBasicFormats();
        TestMultipleTimestamps();
        TestOffset();
        TestMetadataIgnored();
        TestBlankLinesAndCRLF();
        TestEnhancedWordTags();
        TestSortingAndDuplicates();
        TestTextEdgeCases();
        TestNilAndEmpty();
        TestDictionaryShape();
        TestIndexForTime();
    }

    if (gFailures == 0) {
        printf("All parser tests passed (%d checks).\n", gChecks);
        return EXIT_SUCCESS;
    }

    fprintf(stderr, "%d of %d checks FAILED.\n", gFailures, gChecks);
    return EXIT_FAILURE;
}
