#import <FlutterMacOS/FlutterMacOS.h>

NS_ASSUME_NONNULL_BEGIN

/// Preserves injected Command shortcuts and invalidates native text fields
/// before Flutter tears down their accessibility tree. Initializing the
/// class also stops Flutter's back buffer cache from handing out a surface
/// of the wrong size (copied from Séance's SeanceFlutterViewController,
/// docs/SHARED.md).
@interface KlabautermannFlutterViewController : FlutterViewController
@end

NS_ASSUME_NONNULL_END
