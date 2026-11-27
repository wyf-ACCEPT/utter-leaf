#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `block` and converts an Objective-C exception into an NSError.
/// AVAudioEngine reports some failures (e.g. "Input HW format is invalid" after a device vanishes)
/// by raising NSException. Swift cannot catch those; if one escapes an async task, AppKit swallows it
/// but the Swift concurrency state is left corrupted and the next button click crashes.
/// Keep the block small and free of Swift cleanup: unwinding skips Swift frames.
@interface ULObjC : NSObject
+ (BOOL)tryBlock:(NS_NOESCAPE void (^)(void))block error:(NSError *_Nullable *_Nullable)error NS_SWIFT_NAME(catching(_:));
@end

NS_ASSUME_NONNULL_END
