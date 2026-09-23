//
// Copyright 2020 Adobe. All rights reserved.
// This file is licensed to you under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License. You may obtain a copy
// of the License at http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR REPRESENTATIONS
// OF ANY KIND, either express or implied. See the License for the specific language
// governing permissions and limitations under the License.
//

import AEPCore
import AEPEdge
import AEPEdgeConsent
import AEPEdgeIdentity
import AEPEdgeMedia
import AEPMessaging
import AEPOptimize
import Compression
import UIKit

#if os(iOS)
import AEPAssurance
#endif

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    // TODO: Set up the Environment File ID from your Launch property for the preferred environment
    private let LAUNCH_ENVIRONMENT_FILE_ID = "3149c49c3910/629a865c475d/launch-82c478370074"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Override point for customization after application launch.
        MobileCore.setLogLevel(.trace)
        MobileCore.configureWith(appId: LAUNCH_ENVIRONMENT_FILE_ID)
        var extensions: [NSObject.Type] = [Edge.self, Identity.self, Consent.self, Optimize.self, Messaging.self, Media.self]

        // MARK: TODO remove this once Assurance has tvOS support.
        #if os(iOS)
        extensions.append(contentsOf: [Assurance.self])
        #endif
        MobileCore.registerExtensions(extensions)

        // Batching config is intentionally NOT set here via `updateConfigurationWith` - it's supplied
        // by the bundled `ADBMobileEdgeBatchingConfig.json` file instead (see EdgeBundledBatchingConfig),
        // so this app exercises the real bundled-fallback path end-to-end. An `edge.batching` object set
        // here would win wholesale over the file, masking whether the file is actually being read.

        // Required for AEPEdgeMedia: MediaState.hasRequiredConfiguration() blocks
        // MediaRealTimeSession.processMediaEvents() (and so no "MediaEdge event - <type>" Edge event
        // is ever dispatched) unless both edgeMedia.channel and edgeMedia.playerName are present in the
        // Configuration shared state. This is unrelated to the Edge batching config above.
        MobileCore.updateConfigurationWith(configDict: [
            "edgeMedia.channel": "batching-test-app",
            "edgeMedia.playerName": "batching-test-player"
        ])

        // Headless batching-scenario driver: when launched with `-batchingScenario <name>`, run that
        // scenario end-to-end (consent suspend/resume sequencing) instead of relying on UI taps.
        if let scenario = BatchingScenarioRunner.requestedScenario() {
            BatchingScenarioRunner.run(scenario)
        }
        return true
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Called when a new scene session is being created.
        // Use this method to select a configuration to create the new scene with.
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    // To handle deeplink on iOS versions 12 and below
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        #if os(iOS)
        Assurance.startSession(url: url)
        #endif
        return true
    }
}
