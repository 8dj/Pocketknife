import XCTest

XCTMain([
    testCase([
        ("testBattery", asyncTest(DeviceTests.testBattery)),
        ("testARefusalIsReported", asyncTest(DeviceTests.testARefusalIsReported)),
        ("testProcesses", asyncTest(DeviceTests.testProcesses)),
        ("testFrames", asyncTest(DeviceTests.testFrames)),
        ("testLog", asyncTest(DeviceTests.testLog)),
        ("testOddLogLines", asyncTest(DeviceTests.testOddLogLines)),
        ("testTraffic", asyncTest(DeviceTests.testTraffic)),
        ("testOldConnectionsOnlyCountFromNowOn", DeviceTests.testOldConnectionsOnlyCountFromNowOn),
        ("testTheLogBook", DeviceTests.testTheLogBook),
        ("testNamesOfPlaces", DeviceTests.testNamesOfPlaces),
        ("testApps", asyncTest(DeviceTests.testApps)),
        ("testIcons", asyncTest(DeviceTests.testIcons)),
        ("testALostConnectionIsReported", asyncTest(DeviceTests.testALostConnectionIsReported)),
        ("testASilentPhoneIsReported", asyncTest(DeviceTests.testASilentPhoneIsReported)),
        ("testAFeedThatAnsweredMayPause", asyncTest(DeviceTests.testAFeedThatAnsweredMayPause)),
        ("testLeavingWakesAStuckFeed", asyncTest(DeviceTests.testLeavingWakesAStuckFeed)),
        ("testOpeningAndClosingQuickly", asyncTest(DeviceTests.testOpeningAndClosingQuickly))
    ]),
    testCase([
        ("testOfficeFilesLoseTheirAuthor", FileTests.testOfficeFilesLoseTheirAuthor),
        ("testPicturesInsideDocumentsAreCleaned", FileTests.testPicturesInsideDocumentsAreCleaned),
        ("testDamagedFilesAreRefused", FileTests.testDamagedFilesAreRefused),
        ("testChecksum", FileTests.testChecksum),
        ("testMP3", FileTests.testMP3)
    ]),
    testCase([
        ("testSubnets", LogicTests.testSubnets),
        ("testPing", LogicTests.testPing),
        ("testSpeed", LogicTests.testSpeed),
        ("testBlockProfile", LogicTests.testBlockProfile),
        ("testKnowsWhetherAdsAreBlocked", LogicTests.testKnowsWhetherAdsAreBlocked)
    ])
])
