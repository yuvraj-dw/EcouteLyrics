#import <Foundation/Foundation.h>

// Compile-only placeholder so the scaffold builds before the real hook exists.
// The Ecoute cover-tap hook is added here by the integrator once ECProbe.xm has
// identified the entry point (see the design spec, Milestone 0).

%ctor {
    NSLog(@"EcouteLyrics loaded");
}
