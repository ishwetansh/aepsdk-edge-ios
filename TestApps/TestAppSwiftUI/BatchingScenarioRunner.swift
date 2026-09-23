//
// Copyright 2026 Adobe. All rights reserved.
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
import AEPEdgeMedia
import AEPMessaging
import AEPOptimize
import Foundation
import os

/// Deterministic, headless driver for the Edge batching test scenarios, so they can be executed by
/// relaunching the app with `-batchingScenario <name>` instead of tapping the SwiftUI buttons. Each
/// scenario reproduces the same consent suspend/resume sequencing the UI buttons document: set collect
/// consent to `pending` (which suspends the Edge hit queue), fire the events (they accumulate while
/// suspended), then set consent to `yes` (which resumes the queue so the accumulated events drain and
/// coalesce into one batch cycle).
///
/// Markers are logged under the same `com.adobe.mobile.marketing.aep` subsystem so they interleave with
/// the SDK's own logs in a single `log stream`.
enum BatchingScenarioRunner {
    private static let marker = OSLog(subsystem: "com.adobe.mobile.marketing.aep", category: "BatchingScenario")

    // Real decision scopes / surfaces / eventTypes, matching ContentView's manual buttons.
    private static let scopeA = "eyJ4ZG06YWN0aXZpdHlJZCI6ImRwczpvZmZlci1hY3Rpdml0eToxYTc4OWFkYTE0ODQ1YjA2IiwieGRtOnBsYWNlbWVudElkIjoiZHBzOm9mZmVyLXBsYWNlbWVudDoxYTc4Njc0YWI1MDg1MDZjIn0="
    private static let scopeB = "eyJ4ZG06YWN0aXZpdHlJZCI6ImRwczpvZmZlci1hY3Rpdml0eToxY2U4ZDMwMjkzYjM1M2M4IiwieGRtOnBsYWNlbWVudElkIjoiZHBzOm9mZmVyLXBsYWNlbWVudDoxY2U4ZDA0MTI3YTNiYzg3In0="
    private static let surfaceHome = "shwetansh_inbox_mda"
    private static let surfaceCart = "shwetansh_cc_mda"

    private static func log(_ message: String) {
        os_log("%@", log: marker, type: .default, "[SCENARIO] \(message)")
    }

    /// Reads the `-batchingScenario <name>` launch argument, if present.
    static func requestedScenario() -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-batchingScenario"), idx + 1 < args.count else {
            return nil
        }
        return args[idx + 1]
    }

    /// Runs the named scenario. `startDelay` gives the SDK time to finish configuration (Launch fetch +
    /// bundled config) before the first consent/event call.
    static func run(_ scenario: String, startDelay: TimeInterval = 6.0) {
        log("BEGIN \(scenario)")
        DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) {
            switch scenario {
            case "optimizeSoloBatch": optimizeSoloBatch()
            case "nonWhitelisted": nonWhitelisted()
            case "messagingSoloBatch": messagingSoloBatch()
            case "crossExtension": crossExtension()
            case "fourWay": fourWay()
            case "mediaWildcard": mediaWildcard()
            case "mediaGap": mediaGap()
            case "maxBatchSize": maxBatchSize()
            case "maxBatchSizeRaw": maxBatchSizeRaw()
            case "wildcardRaw": wildcardRaw()
            case "suffixWildcardRaw": suffixWildcardRaw()
            case "differingOverride": differingOverride()
            case "batch400": batch400()
            case "disabledOverride": disabledOverride()
            default: log("UNKNOWN scenario '\(scenario)' - nothing to run")
            }
        }
    }

    // MARK: - Consent helpers

    private static func consentPending() {
        log("consent -> pending (suspend queue)")
        Consent.update(with: ["consents": ["collect": ["val": "p"]]])
    }

    private static func consentYes() {
        log("consent -> yes (resume queue / drain)")
        Consent.update(with: ["consents": ["collect": ["val": "y"]]])
    }

    /// Common shape: suspend, fire `body`, resume after `fireGap`, then log END after `endGap`.
    private static func suspendFireResume(fireGap: TimeInterval = 2.0, endGap: TimeInterval = 6.0, _ body: @escaping () -> Void) {
        consentPending()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            body()
            DispatchQueue.main.asyncAfter(deadline: .now() + fireGap) {
                consentYes()
                DispatchQueue.main.asyncAfter(deadline: .now() + endGap) {
                    log("END")
                }
            }
        }
    }

    // MARK: - Optimize / Messaging scenarios

    private static func optimizeSoloBatch() {
        suspendFireResume {
            log("firing Optimize A + B (expect batch of 2, xdm.eventType decisioning.propositionFetch)")
            Optimize.updatePropositions(for: [DecisionScope(name: scopeA)], withXdm: nil)
            Optimize.updatePropositions(for: [DecisionScope(name: scopeB)], withXdm: nil)
        }
    }

    private static func nonWhitelisted() {
        suspendFireResume {
            log("firing 2 raw Edge events with non-whitelisted xdm.eventType 'notBatchableTest' (expect NO batch, 2 requests)")
            sendRawEdge(eventType: "notBatchableTest", tag: "1")
            sendRawEdge(eventType: "notBatchableTest", tag: "2")
        }
    }

    private static func messagingSoloBatch() {
        suspendFireResume {
            log("firing Messaging Home + Cart (expect batch of 2, decisioning.propositionFetch)")
            Messaging.updatePropositionsForSurfaces([Surface(path: surfaceHome)])
            Messaging.updatePropositionsForSurfaces([Surface(path: surfaceCart)])
        }
    }

    private static func crossExtension() {
        suspendFireResume {
            log("firing Optimize A + Messaging Home (expect batch of 2 across extensions)")
            Optimize.updatePropositions(for: [DecisionScope(name: scopeA)], withXdm: nil)
            Messaging.updatePropositionsForSurfaces([Surface(path: surfaceHome)])
        }
    }

    private static func fourWay() {
        suspendFireResume(endGap: 8.0) {
            log("firing Optimize A + B + Messaging Home + Cart (expect batch of 4)")
            Optimize.updatePropositions(for: [DecisionScope(name: scopeA)], withXdm: nil)
            Optimize.updatePropositions(for: [DecisionScope(name: scopeB)], withXdm: nil)
            Messaging.updatePropositionsForSurfaces([Surface(path: surfaceHome)])
            Messaging.updatePropositionsForSurfaces([Surface(path: surfaceCart)])
        }
    }

    // MARK: - Media scenarios

    private static func makeTracker(id: String) -> MediaTracker? {
        guard let mediaObject = Media.createMediaObjectWith(name: "Batching Test Video", id: id, length: 300, streamType: MediaConstants.StreamType.VOD, mediaType: MediaType.Video) else {
            return nil
        }
        let tracker = Media.createTracker()
        tracker.trackSessionStart(info: mediaObject, metadata: [:])
        return tracker
    }

    /// Two independent sessions established SEQUENTIALLY (each sessionStart sent alone and allowed to
    /// settle so its backend session id is assigned - starting both together would batch the two
    /// sessionStarts and break session establishment), then both trackPlay() calls suspended/resumed
    /// together. Same xdm.eventType (media.play) whitelisted via the `media.*` wildcard, same custom
    /// path -> safe batch of 2.
    private static func mediaWildcard() {
        log("establishing 2 media sessions sequentially (avoid sessionStart batching)")
        var trackerX: MediaTracker?
        var trackerY: MediaTracker?
        consentYes()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            trackerX = makeTracker(id: "batch-media-x")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                trackerY = makeTracker(id: "batch-media-y")
                DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                    self.suspendFireResume {
                        log("firing Play X + Y (expect batch of 2, media.play, single POST to /va/v1/play)")
                        trackerX?.trackPlay()
                        trackerY?.trackPlay()
                    }
                }
            }
        }
    }

    /// Clean wildcard test: raw Edge events with xdm.eventType "media.wildcardProbe" - matched ONLY by
    /// the `media.*` wildcard (no exact entry exists for it), and not gated by EdgeMedia session state.
    /// Expect a batch of 2, proving prefix-wildcard matching end-to-end.
    private static func wildcardRaw() {
        suspendFireResume {
            log("firing 2 raw Edge events (eventType media.wildcardProbe, matches media.* wildcard only) -> expect batch of 2")
            sendRawEdge(eventType: "media.wildcardProbe", tag: "1")
            sendRawEdge(eventType: "media.wildcardProbe", tag: "2")
        }
    }

    /// Clean leading-`*` (suffix) wildcard test: raw Edge events with xdm.eventType "custom.suffixProbe" -
    /// matched only by the `*.suffixProbe` suffix wildcard. Expect a batch of 2, proving suffix-wildcard
    /// matching end-to-end.
    private static func suffixWildcardRaw() {
        suspendFireResume {
            log("firing 2 raw Edge events (eventType custom.suffixProbe, matches *.suffixProbe wildcard) -> expect batch of 2")
            sendRawEdge(eventType: "custom.suffixProbe", tag: "1")
            sendRawEdge(eventType: "custom.suffixProbe", tag: "2")
        }
    }

    /// hasSameRequestConfig truncation: two events with the SAME whitelisted xdm.eventType but DIFFERENT
    /// `datastreamIdOverride` values. A single batch request carries only one datastream, so the run must
    /// truncate at the config boundary -> NO batch, each sent alone. (Both overrides are invalid, so each
    /// gets its own 400 independently; the point is that they are NOT combined into one request.)
    private static func differingOverride() {
        suspendFireResume(endGap: 8.0) {
            log("firing 2 events, same eventType, DIFFERENT datastreamIdOverride -> expect NO batch (truncate), 2 separate sends")
            sendExperienceEvent(override: "OverrideDatastreamA", eventType: "batchingManualTest", tag: "A")
            sendExperienceEvent(override: "OverrideDatastreamB", eventType: "batchingManualTest", tag: "B")
        }
    }

    /// Clean maxBatchSize test using raw Edge events with a whitelisted xdm.eventType (no EdgeMedia
    /// session-state gating): 12 events queued while suspended, then resumed. maxBatchSize=10 in the
    /// bundled config -> expect a batch of 10 followed by a batch of 2.
    private static func maxBatchSizeRaw() {
        suspendFireResume(endGap: 10.0) {
            log("firing 12 raw Edge events (eventType batchingManualTest) -> expect batch of 10 + batch of 2")
            for index in 0..<12 {
                sendRawEdge(eventType: "batchingManualTest", tag: "\(index)")
            }
        }
    }

    /// KNOWN GAP demo: sessionStart + play for the SAME session with different custom paths. Note: under
    /// consent-pending suspension EdgeMedia may not dispatch play until the sessionStart response sets the
    /// backend session id, so this scenario is best-effort - it exists to probe hasSameRequestConfig's
    /// blindness to `request.path`.
    private static func mediaGap() {
        var tracker: MediaTracker?
        suspendFireResume(fireGap: 3.0, endGap: 8.0) {
            log("firing sessionStart + play together (probe path-merge gap)")
            tracker = makeTracker(id: "batch-media-gap")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                tracker?.trackPlay()
            }
        }
    }

    /// 12 sessions settled, then 12 trackPlay() calls suspended/resumed together. maxBatchSize=10 in the
    /// bundled config, so expect a batch of 10 followed by a batch of 2.
    private static func maxBatchSize() {
        log("starting 12 media sessions; waiting for sessionStart round-trips to settle")
        var trackers: [MediaTracker] = []
        consentYes()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            for index in 0..<12 {
                if let tracker = makeTracker(id: "batch-stress-\(index)") {
                    trackers.append(tracker)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) {
                self.suspendFireResume(endGap: 10.0) {
                    log("firing 12 media.play together (expect batch of 10 + batch of 2)")
                    for tracker in trackers {
                        tracker.trackPlay()
                    }
                }
            }
        }
    }

    // MARK: - 400 explode / precedence scenarios

    private static func batch400() {
        suspendFireResume(endGap: 10.0) {
            log("firing 2 Edge.sendEvent w/ invalid datastreamIdOverride + eventType batchingManualTest (expect batch -> 400 -> explode to individual)")
            sendInvalidDatastream(tag: "1")
            sendInvalidDatastream(tag: "2")
        }
    }

    /// Proves Configuration shared state wins wholesale over the bundled file: set `edge.batching` with
    /// `enabled:false` at runtime, then run the Optimize solo batch. Expect NO batching (2 requests).
    private static func disabledOverride() {
        log("setting edge.batching = {enabled:false} via updateConfiguration (wholesale override of bundled)")
        MobileCore.updateConfigurationWith(configDict: [
            "edge.batching": ["enabled": false]
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            self.suspendFireResume {
                log("firing Optimize A + B with batching disabled (expect NO batch, 2 requests)")
                Optimize.updatePropositions(for: [DecisionScope(name: scopeA)], withXdm: nil)
                Optimize.updatePropositions(for: [DecisionScope(name: scopeB)], withXdm: nil)
            }
        }
    }

    // MARK: - Raw event helpers

    private static func sendRawEdge(eventType: String, tag: String) {
        let event = Event(name: "Raw Edge event (\(eventType)) \(tag)", type: EventType.edge, source: EventSource.requestContent, data: ["xdm": ["eventType": eventType, "testString": "xdm-\(tag)"]])
        MobileCore.dispatch(event: event)
    }

    private static func sendInvalidDatastream(tag: String) {
        sendExperienceEvent(override: "DummyDatastreamID", eventType: "batchingManualTest", tag: tag)
    }

    private static func sendExperienceEvent(override: String, eventType: String, tag: String) {
        let experienceEvent = ExperienceEvent(xdm: ["xdmtest": "data", "eventType": eventType],
                                              data: ["data": ["test": "data-\(tag)"]],
                                              datastreamIdOverride: override)
        Edge.sendEvent(experienceEvent: experienceEvent)
    }
}
