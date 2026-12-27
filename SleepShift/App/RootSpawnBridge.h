#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RootSpawnBridge : NSObject

/// Spawns `executablePath` with `arguments` as UID 0 / GID 0 using TrollStore persona elevation.
/// Captures stdout cleanly into `outData` and returns exit status (0 = success), or negative on spawn error.
+ (int)spawnRootExecutable:(NSString *)executablePath
                 arguments:(NSArray<NSString *> *)arguments
                   outData:(NSData * _Nullable * _Nullable)outData
                 errorText:(NSString * _Nullable * _Nullable)errorText;

/// Returns current process effective UID (0 when running inside root probe child).
+ (uint32_t)currentEffectiveUID;

@end

NS_ASSUME_NONNULL_END
