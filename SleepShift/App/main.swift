import Foundation

if CommandLine.arguments.contains("--probe-sleep-logs") {
    RootSleepProbe.runCLIAndExit(lookbackHours: 30.0, minGapMinutes: 90.0)
} else {
    SleepShiftApp.main()
}
