import DeviceActivity
import ExtensionKit
import SwiftUI

@main
struct ScreenTimeReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        ScreenTimeLabTotalReport { configuration in
            ScreenTimeLabTotalView(configuration: configuration)
        }

        DayTimelineScreenTimeRailReport { configuration in
            DayTimelineScreenTimeRailView(configuration: configuration)
        }
    }
}
