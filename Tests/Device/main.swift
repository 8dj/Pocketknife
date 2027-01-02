import XCTest

XCTMain([
    testCase([
        ("testBattery", asyncTest(DeviceTests.testBattery)),
        ("testBatteryOnNewerVersions", asyncTest(DeviceTests.testBatteryOnNewerVersions)),
        ("testARefusalIsReported", asyncTest(DeviceTests.testARefusalIsReported)),
        ("testProcesses", asyncTest(DeviceTests.testProcesses)),
        ("testFrames", asyncTest(DeviceTests.testFrames)),
        ("testLog", asyncTest(DeviceTests.testLog)),
        ("testOddLogLines", asyncTest(DeviceTests.testOddLogLines)),
        ("testTheLogBook", DeviceTests.testTheLogBook),
        ("testApps", asyncTest(DeviceTests.testApps)),
        ("testIcons", asyncTest(DeviceTests.testIcons)),
        ("testALostConnectionIsReported", asyncTest(DeviceTests.testALostConnectionIsReported)),
        ("testASilentPhoneIsReported", asyncTest(DeviceTests.testASilentPhoneIsReported)),
        ("testAFeedThatStopsIsReported", asyncTest(DeviceTests.testAFeedThatStopsIsReported)),
        ("testEverythingSharesOneConnection", asyncTest(DeviceTests.testEverythingSharesOneConnection)),
        ("testAConnectionThatDiedIsReplaced", asyncTest(DeviceTests.testAConnectionThatDiedIsReplaced)),
        ("testARefusalIsNoReasonToConnectAgain", asyncTest(DeviceTests.testARefusalIsNoReasonToConnectAgain)),
        ("testBeingTurnedAway", asyncTest(DeviceTests.testBeingTurnedAway)),
        ("testEveryoneLearnsThatItFailed", asyncTest(DeviceTests.testEveryoneLearnsThatItFailed)),
        ("testInTheBackground", asyncTest(DeviceTests.testInTheBackground)),
        ("testLeavingWakesAStuckFeed", asyncTest(DeviceTests.testLeavingWakesAStuckFeed)),
        ("testOpeningAndClosingQuickly", asyncTest(DeviceTests.testOpeningAndClosingQuickly))
    ]),
    testCase([
        ("testEncryptedConnections", TrafficTests.testEncryptedConnections),
        ("testPages", TrafficTests.testPages),
        ("testWhatIsNoRequest", TrafficTests.testWhatIsNoRequest),
        ("testTheRules", TrafficTests.testTheRules),
        ("testNamesOfApps", TrafficTests.testNamesOfApps),
        ("testTheLog", TrafficTests.testTheLog),
        ("testALongLogForgetsTheOldest", TrafficTests.testALongLogForgetsTheOldest),
        ("testTheTable", TrafficTests.testTheTable),
        ("testTrackers", TrafficTests.testTrackers)
    ]),
    testCase([
        ("testReadingACertificate", PassTests.testReadingACertificate),
        ("testOtherFiles", PassTests.testOtherFiles),
        ("testBrokenCertificates", PassTests.testBrokenCertificates),
        ("testTheRequest", PassTests.testTheRequest),
        ("testAPass", PassTests.testAPass),
        ("testNumbersInNames", PassTests.testNumbersInNames)
    ]),
    testCase([
        ("testSavingAndRestoring", HomeScreenTests.testSavingAndRestoring),
        ("testNothingGetsLost", HomeScreenTests.testNothingGetsLost),
        ("testThePrivacyReport", HomeScreenTests.testThePrivacyReport)
    ]),
    testCase([
        ("testLinks", SaverTests.testLinks),
        ("testYouTube", SaverTests.testYouTube),
        ("testTikTok", SaverTests.testTikTok),
        ("testInstagram", SaverTests.testInstagram),
        ("testStories", SaverTests.testStories),
        ("testPages", SaverTests.testPages)
    ]),
    testCase([
        ("testOfficeFilesLoseTheirAuthor", FileTests.testOfficeFilesLoseTheirAuthor),
        ("testPicturesInsideDocumentsAreCleaned", FileTests.testPicturesInsideDocumentsAreCleaned),
        ("testDamagedFilesAreRefused", FileTests.testDamagedFilesAreRefused),
        ("testChecksum", FileTests.testChecksum),
        ("testMP3", FileTests.testMP3),
        ("testNotesInPDFs", FileTests.testNotesInPDFs),
        ("testARealPDFLosesItsNotes", FileTests.testARealPDFLosesItsNotes),
        ("testNotesInPhotos", FileTests.testNotesInPhotos)
    ]),
    testCase([
        ("testSubnets", LogicTests.testSubnets),
        ("testPing", LogicTests.testPing),
        ("testSpeed", LogicTests.testSpeed),
        ("testBlockProfile", LogicTests.testBlockProfile),
        ("testKnowsWhetherAdsAreBlocked", LogicTests.testKnowsWhetherAdsAreBlocked)
    ])
])
