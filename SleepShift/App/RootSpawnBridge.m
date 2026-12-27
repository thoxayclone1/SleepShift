#import "RootSpawnBridge.h"
#import <errno.h>
#import <spawn.h>
#import <stdlib.h>
#import <string.h>
#import <sys/wait.h>
#import <unistd.h>

#define POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE 1
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t * __restrict, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t * __restrict, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t * __restrict, uid_t);

@implementation RootSpawnBridge

+ (uint32_t)currentEffectiveUID {
    return (uint32_t)geteuid();
}

+ (int)spawnRootExecutable:(NSString *)executablePath
                 arguments:(NSArray<NSString *> *)arguments
                   outData:(NSData * _Nullable * _Nullable)outData
                 errorText:(NSString * _Nullable * _Nullable)errorText {
    NSMutableArray<NSString *> *fullArgs = [NSMutableArray arrayWithObject:executablePath];
    if (arguments.count > 0) {
        [fullArgs addObjectsFromArray:arguments];
    }

    NSUInteger count = fullArgs.count;
    char **argv = (char **)calloc(count + 1, sizeof(char *));
    if (!argv) {
        if (errorText) *errorText = @"Memory allocation failed";
        return -1;
    }
    for (NSUInteger i = 0; i < count; i++) {
        argv[i] = strdup(fullArgs[i].UTF8String);
    }
    argv[count] = NULL;

    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE);
    posix_spawnattr_set_persona_uid_np(&attr, 0);
    posix_spawnattr_set_persona_gid_np(&attr, 0);

    int outPipe[2] = { -1, -1 };
    int errPipe[2] = { -1, -1 };
    if (pipe(outPipe) != 0 || pipe(errPipe) != 0) {
        if (outPipe[0] >= 0) { close(outPipe[0]); close(outPipe[1]); }
        if (errPipe[0] >= 0) { close(errPipe[0]); close(errPipe[1]); }
        posix_spawnattr_destroy(&attr);
        for (NSUInteger i = 0; i < count; i++) free(argv[i]);
        free(argv);
        if (errorText) *errorText = @"Failed to create pipes";
        return -2;
    }

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, errPipe[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, outPipe[0]);
    posix_spawn_file_actions_addclose(&actions, outPipe[1]);
    posix_spawn_file_actions_addclose(&actions, errPipe[0]);
    posix_spawn_file_actions_addclose(&actions, errPipe[1]);

    pid_t pid = 0;
    int spawnErr = posix_spawn(&pid, executablePath.UTF8String, &actions, &attr, (char * const *)argv, NULL);

    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    for (NSUInteger i = 0; i < count; i++) free(argv[i]);
    free(argv);

    // Close write ends in parent immediately so reads terminate cleanly with EOF when child exits
    close(outPipe[1]);
    close(errPipe[1]);

    if (spawnErr != 0) {
        close(outPipe[0]);
        close(errPipe[0]);
        if (errorText) {
            *errorText = [NSString stringWithFormat:@"posix_spawn failed (%d: %s)", spawnErr, strerror(spawnErr)];
        }
        return -spawnErr;
    }

    // Drain stdout and stderr concurrently to avoid pipe buffer deadlocks
    NSMutableData *stdoutBuffer = [NSMutableData data];
    NSMutableData *stderrBuffer = [NSMutableData data];
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    int stdoutFD = outPipe[0];
    int stderrFD = errPipe[0];

    dispatch_group_async(group, q, ^{
        uint8_t buf[8192];
        ssize_t n = 0;
        NSUInteger total = 0;
        const NSUInteger maxBytes = 8 * 1024 * 1024;
        while ((n = read(stdoutFD, buf, sizeof(buf))) > 0) {
            if (total < maxBytes) {
                NSUInteger toAppend = (NSUInteger)MIN((NSUInteger)n, maxBytes - total);
                [stdoutBuffer appendBytes:buf length:toAppend];
                total += toAppend;
            }
        }
        close(stdoutFD);
    });

    dispatch_group_async(group, q, ^{
        uint8_t buf[4096];
        ssize_t n = 0;
        NSUInteger total = 0;
        const NSUInteger maxBytes = 256 * 1024;
        while ((n = read(stderrFD, buf, sizeof(buf))) > 0) {
            if (total < maxBytes) {
                NSUInteger toAppend = (NSUInteger)MIN((NSUInteger)n, maxBytes - total);
                [stderrBuffer appendBytes:buf length:toAppend];
                total += toAppend;
            }
        }
        close(stderrFD);
    });

    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
        // Retry if interrupted
    }
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

    if (outData) {
        *outData = [stdoutBuffer copy];
    }
    if (errorText && stderrBuffer.length > 0) {
        *errorText = [[NSString alloc] initWithData:stderrBuffer encoding:NSUTF8StringEncoding];
    }

    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    return -3;
}

@end
