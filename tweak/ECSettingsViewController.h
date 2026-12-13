//
//  ECSettingsViewController.h
//  EcouteLyrics
//
//  Dark, full-screen sheet for the lyrics appearance controls and the
//  per-track sync offset. Built with plain frames (no Auto Layout) so it runs
//  on iOS 6 / 3.5" screens.
//

#import <UIKit/UIKit.h>

@interface ECSettingsViewController : UIViewController

// Presents a full-screen settings sheet from `vc` (normally the current
// ECPlayerViewController). No-op when `vc` is nil or already presenting
// another controller.
+ (void)presentFromViewController:(UIViewController *)vc;

@end
