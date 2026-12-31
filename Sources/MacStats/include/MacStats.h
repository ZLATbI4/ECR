#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Serialized by Sampler. The SMC connection and its metadata are reused.
NSDictionary<NSString *, NSNumber *> *sensors(void);
NSDictionary<NSString *, NSNumber *> *readFanModes(BOOL single);
NSDictionary<NSString *, NSNumber *> *memoryStats(void);
NSDictionary<NSString *, NSArray<NSNumber *> *> *networkStats(void);
NSDictionary<NSString *, NSString *> *localAddresses(void);
NSDictionary<NSString *, NSNumber *> *batteryStats(void);
void enumerateMemoryLeaders(void (NS_NOESCAPE ^visit)(const char *name, int pid, uint64_t bytes));
NS_ASSUME_NONNULL_END

// Fixed-width scalar messages only. No privileged file paths or shell commands.
NS_ASSUME_NONNULL_BEGIN
@protocol ECRFanService
- (void)applyLeft:(int)left right:(int)right threshold:(int)threshold seconds:(int)seconds
            reply:(void (^)(int))reply NS_SWIFT_NAME(apply(_:right:threshold:seconds:reply:));
- (void)heartbeat:(void (^)(int))reply;
- (void)reset:(void (^)(int))reply;
@end
NS_ASSUME_NONNULL_END
