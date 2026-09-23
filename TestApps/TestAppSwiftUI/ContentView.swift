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
import AEPServices
import SwiftUI

#if os(iOS)
import AEPAssurance
#endif

struct ContentView: View {
    @State private var ecid: String = ""
    @State private var dataContent: String = "Data is displayed here (scrollable)"
    @State private var selectedRegion: RegionId = .nil_value
    @State private var version: String = ""
    @State private var mediaTrackerX: MediaTracker?
    @State private var mediaTrackerY: MediaTracker?
    @State private var mediaTrackerGap: MediaTracker?
    @State private var stressTrackers: [MediaTracker] = []

    #if os(iOS)
    let dividerColor = Color(.black)
    let secondaryBackgroundColor = Color("InputColor2")
    #elseif os(tvOS)
    let dividerColor = Color(.white)
    let secondaryBackgroundColor = Color(.clear)
    #endif

    var body: some View {
        NavigationView {
            VStack {
                edgeDetailsView
                ZStack {
                    ScrollView {
                        Text(dataContent)
                            .fixedSize(horizontal: false, vertical: false)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxHeight: 150)

                    VStack {
                        // Gradient at the top
                        LinearGradient(gradient: Gradient(colors: [Color.gray.opacity(0.2), Color.gray.opacity(0)]), startPoint: .top, endPoint: .bottom)
                                        .frame(height: 15)
                        Spacer()
                        // Gradient at the bottom
                        LinearGradient(gradient: Gradient(colors: [Color.gray.opacity(0), Color.gray.opacity(0.2)]), startPoint: .top, endPoint: .bottom)
                            .frame(height: 15)
                    }
                    .frame(maxHeight: 150)
                }

                Divider().background(Color.white)
                Spacer()
                ScrollView {
                    VStack {
                        #if os(iOS)
                        NavigationLink(destination: AssuranceView()) {
                            Text("Connect Assurance")
                        }
                        #endif
                        edgeView.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        optimizeSection.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        messagingSection.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        mediaSection.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        batch400Section.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        consentSection
                        Divider().background(dividerColor)
                        edgeIdentitySection.background(secondaryBackgroundColor)
                        Divider().background(dividerColor)
                        coreView
                        Divider().background(dividerColor)
                        identityDirectView.background(secondaryBackgroundColor)
                    }
                }
            }
        }
    }

    var edgeDetailsView: some View {
        Text("Edge Extension Version: \(version)")
            .onAppear(perform: getExtensionVersion)
            .frame(maxWidth: .infinity)
            .padding()
    }

    var edgeView: some View {
        VStack {
            Text("Edge").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            VStack {
                Button("Send Event", action: {
                    let experienceEvent = ExperienceEvent(xdm: ["xdmtest": "data"],
                                                          data: ["data": ["test": "data"]])
                    Edge.sendEvent(experienceEvent: experienceEvent, { (handles: [EdgeEventHandle]) in
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = .prettyPrinted
                        guard let data = try? encoder.encode(handles) else {
                            self.dataContent = "failed to encode EdgeEventHandle"
                            return
                        }
                        self.dataContent = String(data: data, encoding: .utf8) ?? "failed to encode JSON to string"
                    })
                }).padding()

                HStack {
                    Button("Get Location Hint", action: {
                        Edge.getLocationHint({ hint, error in
                            if error != nil {
                                dataContent = "Received error '\((error as? AEPError)?.localizedDescription ?? "nil")"
                            } else {
                                dataContent = "Location hint: '\(hint ?? "nil")'"
                                selectedRegion = RegionId(rawValue: hint ?? "nil") ?? .nil_value
                            }
                        })
                    }).padding()

                    Text("Set Location Hint:")
                    Picker("Set Location Hint", selection: $selectedRegion.onChange(changeLocationHint)) {
                        ForEach(RegionId.allCases) { regionId in
                            Text(regionId.rawValue.capitalized)
                        }
                    }
                }

                Button("Dispach Event & Send Complete", action: {
                    let event = Event(
                        name: "Edge Event Send Completion Request",
                        type: EventType.edge,
                        source: EventSource.requestContent,
                        data: ["xdm": ["testString": "xdm"], "request": [ "sendCompletion": true ]])

                    MobileCore.dispatch(event: event) { responseEvent in
                        guard let responseEvent = responseEvent else {
                            DispatchQueue.main.async {
                                self.dataContent = "Dispatch Event Failed"
                            }
                            return
                        }

                        DispatchQueue.main.async {
                            self.dataContent = "Completion Event received: \(String(describing: responseEvent.data))"
                        }
                    }
                }).padding()
            }
        }
    }

    var optimizeSection: some View {
        VStack {
            Text("Optimize (Edge batching test)").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            VStack {
                HStack {
                    Button("Update Propositions A", action: {
                        updatePropositions(scopeName: scopeA, label: "A")
                    }).padding()

                    Button("Update Propositions B", action: {
                        updatePropositions(scopeName: scopeB, label: "B")
                    }).padding()
                }

                Button("Fire A + B together (batch test)", action: {
                    // Firing both back-to-back is NOT enough on its own: EdgeBatchingHitQueue drains
                    // opportunistically the instant anything is queued, rather than waiting to
                    // accumulate a batch, so two near-simultaneous calls usually each get processed
                    // alone before the other lands. To guarantee both land in the SAME batch, set
                    // consent to `pending` yourself (Collect Consent section below) BEFORE tapping this,
                    // then set it back to `yes` AFTER - that suspends/resumes the queue around both
                    // calls. See KNOWN_ISSUE_BATCHING_RACE.md on aepsdk-optimize-ios's dev_batching
                    // branch for the scenario this is meant to probe: Optimize's shared
                    // `propositionsInProgress` map is not scoped per in-flight request, so overlapping
                    // updatePropositions() calls landing in the same batch may cross-contaminate
                    // each other's results.
                    updatePropositions(scopeName: scopeA, label: "A (batched)")
                    updatePropositions(scopeName: scopeB, label: "B (batched)")
                }).padding()

                Divider().background(dividerColor)
                Text("Allow-list contrast test").font(.system(size: 14)).foregroundColor(.gray)
                Button("Send non-whitelisted xdm.eventType x2 (should NOT batch)", action: {
                    // xdm.eventType "notBatchableTest" is deliberately absent from the edge.batching
                    // config (see ADBMobileEdgeBatchingConfig.json). Even with batching enabled, these two
                    // should be sent as 2 separate network requests, not folded into 1 - a direct,
                    // contrasting proof that the xdm.eventType allow-list actually gates batching per
                    // event type, not just the enabled flag alone.
                    sendRawEdgeEvent(eventType: "notBatchableTest", label: "non-whitelisted #1")
                    sendRawEdgeEvent(eventType: "notBatchableTest", label: "non-whitelisted #2")
                }).padding()

                Divider().background(dividerColor)
                Text("Map-corruption probe: valid + non-matching scope together").font(.system(size: 14)).foregroundColor(.red)
                Button("Fire A + nonexistent scope together (error scenario)", action: {
                    // `nonexistentScope` is a well-formed decision scope (passes Optimize's client-side
                    // `DecisionScope.isValid` check, so it IS sent to Edge), but its activityId/placementId
                    // don't correspond to any real activity, so Edge returns zero propositions for it -
                    // this is a genuine "no results for this scope" server response, not a client-side
                    // filtered/dropped request. Fired alongside scopeA in the same pending/yes-suspended
                    // window so both land in ONE Optimize.updatePropositions() batch scenario at once.
                    // `propositionsInProgress` (Optimize.swift) is a single shared dict merged from every
                    // response handle across BOTH in-flight requests and wiped via `removeAll()` when
                    // EITHER completes - so this checks two things from the now-fully-parsed output below:
                    // (1) scopeA's callback must show ONLY scopeA's own proposition/offers, not bleed from
                    // or into the nonexistent scope's (empty) result: (2) the nonexistent-scope callback
                    // must complete with an empty/nil propositions map (not hang, not silently inherit
                    // scopeA's propositions).
                    updatePropositions(scopeName: scopeA, label: "A (error-scenario)")
                    updatePropositionsForScope(nonexistentScope, label: "nonexistent (error-scenario)")
                }).padding()
            }
        }
    }

    var messagingSection: some View {
        VStack {
            Text("Messaging (Edge batching test)").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            VStack {
                HStack {
                    Button("Update Propositions Home", action: {
                        updateMessagingPropositions(surfacePath: "shwetansh_inbox_mda", label: "Home")
                    }).padding()

                    Button("Update Propositions Cart", action: {
                        updateMessagingPropositions(surfacePath: "shwetansh_cc_mda", label: "Cart")
                    }).padding()
                }

                Button("Fire Home + Cart together (batch test)", action: {
                    // Same technique as the Optimize batch test: set consent to `pending` yourself
                    // (Collect Consent section below) BEFORE tapping this, then back to `yes` AFTER, to
                    // suspend/resume the queue around both calls so they're guaranteed to land in the
                    // same batch. Messaging has the same class of bug as Optimize: `inProgressPropositions`
                    // is a single shared dictionary keyed only by Surface, not scoped per in-flight
                    // request, and gets wiped via `removeAll()`-equivalent logic when any one request
                    // completes - see the Messaging research notes for `endRequestFor(eventId:)` /
                    // `applyPropositionChangeFor(eventId:)`.
                    updateMessagingPropositions(surfacePath: "shwetansh_inbox_mda", label: "Home (batched)")
                    updateMessagingPropositions(surfacePath: "shwetansh_cc_mda", label: "Cart (batched)")
                }).padding()

                Divider().background(dividerColor)
                Text("Cross-extension batch test").font(.system(size: 14)).foregroundColor(.gray)
                Button("Fire Optimize + Messaging together (batch test)", action: {
                    // Proves/disproves whether two DIFFERENT downstream extensions' events land in the
                    // SAME Edge batch request. Both Optimize's and Messaging's update calls dispatch Edge
                    // events with xdm.eventType "decisioning.propositionFetch", whitelisted in the
                    // edge.batching config. Set consent
                    // to `pending` yourself BEFORE tapping this, then back to `yes` AFTER, so both are
                    // guaranteed to be queued together while suspended - Edge should then form one
                    // "Processing batch of 2 ExperienceEvent(s)" request carrying one Optimize event and
                    // one Messaging event. Check the device log for that exact line, and confirm the
                    // single Edge Network POST body contains both events.
                    updatePropositions(scopeName: scopeA, label: "Optimize A (cross-batched)")
                    updateMessagingPropositions(surfacePath: "shwetansh_inbox_mda", label: "Messaging Home (cross-batched)")
                }).padding()

                Divider().background(dividerColor)
                Text("Mix and match: 2 Optimize + 2 Messaging in ONE batch").font(.system(size: 14)).foregroundColor(.gray)
                Button("Fire A + B + Home + Cart together (4-way batch test)", action: {
                    // Stress test beyond the single-call cross-extension test above: TWO overlapping
                    // Optimize.updatePropositions() calls AND TWO overlapping
                    // Messaging.updatePropositionsForSurfaces() calls, all suspended/resumed together, so
                    // all 4 underlying Edge events ("Edge Optimize Personalization Request" x2, "Retrieve
                    // message definitions" x2) are expected to land in ONE Edge batch request (device log:
                    // "Processing batch of 4 ExperienceEvent(s)."). This is also the worst-case map-
                    // corruption probe: it puts BOTH extensions' shared in-progress maps under concurrent
                    // pressure at once - Optimize's `propositionsInProgress` (keyed by DecisionScope) and
                    // Messaging's `inProgressPropositions` (keyed by Surface) are each a single dict shared
                    // across whichever requests are in flight, not scoped per request, and each is cleared
                    // via `removeAll()` when ANY ONE of its own extension's in-flight requests completes.
                    // With the responses now fully parsed (offer content / proposition items, not just
                    // scope names or counts), confirm in the resulting 4 dataContent updates that: A's
                    // result contains only scopeA's content, B's only scopeB's, Home's only its own
                    // surface's propositions, and Cart's only its own - no cross-request bleed in either
                    // extension.
                    updatePropositions(scopeName: scopeA, label: "A (mix+match)")
                    updatePropositions(scopeName: scopeB, label: "B (mix+match)")
                    updateMessagingPropositions(surfacePath: "shwetansh_inbox_mda", label: "Home (mix+match)")
                    updateMessagingPropositions(surfacePath: "shwetansh_cc_mda", label: "Cart (mix+match)")
                }).padding()
            }
        }
    }

    var mediaSection: some View {
        VStack {
            Text("Media (Edge batching test)").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            VStack {
                Text("Safe batch test (same event type -> same custom path)").font(.system(size: 14)).foregroundColor(.gray)
                HStack {
                    Button("Start Session X", action: {
                        startMediaSession(tracker: $mediaTrackerX, label: "X")
                    }).padding()

                    Button("Start Session Y", action: {
                        startMediaSession(tracker: $mediaTrackerY, label: "Y")
                    }).padding()
                }

                Button("Fire Play X + Y together (batch test)", action: {
                    // Safe to batch: both events are the SAME Media event type ("MediaEdge event - media.play"),
                    // which AEPEdgeMedia routes via the SAME custom `request.path` ("/va/v1/play").
                    // EdgeHitProcessor.hasSameRequestConfig() never inspects that path (it only compares
                    // the `configuration` snapshot + `event.config` overrides), and the final batch
                    // request's URL is built solely from the HEAD event's path - so batching is only
                    // correct here because both events happen to share a path. Start sessions X and Y
                    // above first so their sessionStart calls settle before this button. Then set consent
                    // to `pending` yourself (Collect Consent section below) BEFORE tapping this, then back
                    // to `yes` AFTER, to guarantee both trackPlay() calls land in the SAME batch. Expect
                    // one "Processing batch of 2 ExperienceEvent(s)" line and a single POST to /va/v1/play
                    // carrying both events.
                    trackMediaPlay(tracker: mediaTrackerX, label: "X (batched)")
                    trackMediaPlay(tracker: mediaTrackerY, label: "Y (batched)")
                }).padding()

                Divider().background(dividerColor)
                Text("KNOWN GAP demo: different event types -> different paths").font(.system(size: 14)).foregroundColor(.red)
                Button("Fire sessionStart + play together (unsafe merge)", action: {
                    // NOT safe to batch: "MediaEdge event - media.sessionStart" and "MediaEdge event - media.play" use
                    // DIFFERENT custom paths ("/va/v1/sessionStart" vs "/va/v1/play"). hasSameRequestConfig()
                    // has no visibility into event.data["request"]["path"], so if both land in the queue
                    // together (via the consent pending/yes trick below) with matching config, they'll
                    // still be judged "batchable" and folded into ONE request sent to only the HEAD event's
                    // path - silently dropping the second event's intended route. This button exists to
                    // empirically confirm that gap: set consent to `pending` BEFORE tapping, then back to
                    // `yes` AFTER, and inspect the device log/network call - a single POST to only one of
                    // the two paths would confirm the bug. This is a real gap in EdgeHitProcessor, not
                    // expected/desired behavior - see hasSameRequestConfig in EdgeHitProcessor.swift.
                    startMediaSession(tracker: $mediaTrackerGap, label: "gap-demo")
                    trackMediaPlay(tracker: mediaTrackerGap, label: "gap-demo")
                }).padding()

                Divider().background(dividerColor)
                Text("Stress test: lots of tracking events (maxBatchSize=10 cap)").font(.system(size: 14)).foregroundColor(.gray)
                Button("Start \(stressSessionCount) sessions", action: {
                    // Pre-warm N independent sessions so their sessionStart calls settle BEFORE the
                    // batch-test button below fires. This keeps the batch-test button's queue clean -
                    // only the N trackPlay() calls should be present when it suspends/resumes consent.
                    stressTrackers.removeAll()
                    for index in 0..<stressSessionCount {
                        guard let mediaObject = Media.createMediaObjectWith(name: "Stress Test Video", id: "stress-media-\(index)", length: 300, streamType: MediaConstants.StreamType.VOD, mediaType: MediaType.Video) else { continue }
                        let tracker = Media.createTracker()
                        tracker.trackSessionStart(info: mediaObject, metadata: [:])
                        stressTrackers.append(tracker)
                    }
                    self.dataContent = "Started \(stressTrackers.count) media sessions"
                }).padding()

                Button("Fire \(stressSessionCount) plays together (maxBatchSize test)", action: {
                    // Unlike the X+Y test above, this queues MORE events at once than
                    // `maxBatchSize` (10 in ADBMobileEdgeBatchingConfig.json) allows in a single
                    // request. All events are the SAME xdm.eventType ("media.play" -> same
                    // /va/v1/play path), so this is still a SAFE batching scenario (no path-merging risk
                    // like the KNOWN GAP demo above) - it isolates just the maxBatchSize cap. Tap
                    // "Start N sessions" first, then set consent to `pending` (Collect Consent section
                    // below), tap this button, then set consent back to `yes`. With N=\(stressSessionCount) > maxBatchSize=10,
                    // expect the device log to show the queue split into multiple
                    // "Processing batch of N ExperienceEvent(s)" lines (e.g. one batch of 10, one of
                    // \(stressSessionCount - 10)) rather than one oversized batch or N separate requests.
                    guard !stressTrackers.isEmpty else {
                        self.dataContent = "No active stress sessions - tap 'Start \(stressSessionCount) sessions' first"
                        return
                    }
                    for (index, tracker) in stressTrackers.enumerated() {
                        tracker.trackPlay()
                        self.dataContent = "Fired trackPlay() for \(index + 1)/\(stressTrackers.count) stress sessions"
                    }
                }).padding()

                Button("Complete \(stressSessionCount) sessions (cleanup)", action: {
                    for tracker in stressTrackers {
                        tracker.trackComplete()
                    }
                    self.dataContent = "Completed \(stressTrackers.count) media sessions"
                    stressTrackers.removeAll()
                }).padding()
            }
        }
    }

    private let stressSessionCount = 12

    private func startMediaSession(tracker: Binding<MediaTracker?>, label: String) {
        guard let mediaObject = Media.createMediaObjectWith(name: "Batching Test Video", id: "test-media-\(label)", length: 300, streamType: MediaConstants.StreamType.VOD, mediaType: MediaType.Video) else {
            self.dataContent = "[\(label)] failed to create media object"
            return
        }
        let newTracker = Media.createTracker()
        newTracker.trackSessionStart(info: mediaObject, metadata: [:])
        tracker.wrappedValue = newTracker
        self.dataContent = "[\(label)] trackSessionStart dispatched"
    }

    private func trackMediaPlay(tracker: MediaTracker?, label: String) {
        guard let tracker = tracker else {
            self.dataContent = "[\(label)] no active tracker - start a session first"
            return
        }
        tracker.trackPlay()
        self.dataContent = "[\(label)] trackPlay dispatched"
    }

    private func updateMessagingPropositions(surfacePath: String, label: String) {
        let surface = Surface(path: surfacePath)
        Messaging.updatePropositionsForSurfaces([surface]) { success in
            DispatchQueue.main.async {
                self.dataContent = "[\(label)] Messaging.updatePropositionsForSurfaces completed, success: \(success)"
            }
        }
        Messaging.getPropositionsForSurfaces([surface]) { propositions, error in
            DispatchQueue.main.async {
                if let error = error {
                    self.dataContent = "[\(label)] getPropositionsForSurfaces error: \(error)"
                    return
                }
                guard let propositions = propositions, !propositions.isEmpty else {
                    self.dataContent = "[\(label)] getPropositionsForSurfaces: no propositions for surface \(surfacePath)"
                    return
                }
                // Parse each returned Proposition's own items so cross-request map bleed (a different
                // extension's surface/content ending up in this callback's result) would be visible here,
                // not just a proposition count.
                let summary = propositions.map { (querySurface, props) -> String in
                    let details = props.map { proposition -> String in
                        let itemIds = proposition.items.map { $0.itemId }
                        return "propositionId=\(proposition.uniqueId), scope=\(proposition.scope), itemIds=\(itemIds)"
                    }
                    return "\(querySurface.uri):\n  \(details.joined(separator: "\n  "))"
                }
                self.dataContent = "[\(label)] getPropositionsForSurfaces:\n\(summary.joined(separator: "\n"))"
            }
        }
    }

    private let scopeA = "eyJ4ZG06YWN0aXZpdHlJZCI6ImRwczpvZmZlci1hY3Rpdml0eToxYTc4OWFkYTE0ODQ1YjA2IiwieGRtOnBsYWNlbWVudElkIjoiZHBzOm9mZmVyLXBsYWNlbWVudDoxYTc4Njc0YWI1MDg1MDZjIn0="
    private let scopeB = "eyJ4ZG06YWN0aXZpdHlJZCI6ImRwczpvZmZlci1hY3Rpdml0eToxY2U4ZDMwMjkzYjM1M2M4IiwieGRtOnBsYWNlbWVudElkIjoiZHBzOm9mZmVyLXBsYWNlbWVudDoxY2U4ZDA0MTI3YTNiYzg3In0="
    
    private let scopeC = "eyJ4ZG06YWN0aXZpdHlJZCI6ImRwczpvZmZlci1hY3Rpdml0eToxY2U4ZDMwMjkzYjM1M2M4IiwieGRtOnBsYWNlbWVudElkIjoiZHBzOm9mZmVyLXBsYWNlbWVudDoxY2U4ZDA0MTI3YTNiYzg3In0="

    // Well-formed decision scope (passes `DecisionScope.isValid`, so it's actually sent to Edge) whose
    // activityId/placementId don't correspond to any real activity - used to probe a genuine "Edge
    // returned zero propositions for this scope" response, as opposed to a client-side filtered request.
    private let nonexistentScope = DecisionScope(activityId: "aep-test-nonexistent-activity", placementId: "aep-test-nonexistent-placement")

    private func updatePropositions(scopeName: String, label: String) {
        updatePropositionsForScope(DecisionScope(name: scopeName), label: label)
    }

    private func updatePropositionsForScope(_ scope: DecisionScope, label: String) {
        Optimize.updatePropositions(for: [scope], withXdm: nil) { propositions, error in
            DispatchQueue.main.async {
                if let error = error {
                    self.dataContent = "[\(label)] updatePropositions error: \(error)"
                    return
                }
                guard let propositions = propositions, !propositions.isEmpty else {
                    self.dataContent = "[\(label)] updatePropositions returned no propositions for scope \(scope.name)"
                    return
                }
                // Parse each returned OptimizeProposition's own offers so cross-request map bleed (another
                // in-flight scope's content ending up in this callback's result) would be visible here,
                // not just the scope name.
                let summary = propositions.map { (returnedScope, proposition) -> String in
                    let offerContents = proposition.offers.map { $0.content }
                    return "\(returnedScope.name) [propId=\(proposition.id)]: \(offerContents)"
                }
                self.dataContent = "[\(label)] updatePropositions:\n\(summary.joined(separator: "\n"))"
            }
        }
    }

    /// Dispatches a raw Edge request-content event carrying a controllable `xdm.eventType`, so the
    /// allow-list gate (`edge.batching` config, matched by `xdm.eventType`) can be tested directly -
    /// unlike `Optimize.updatePropositions`, whose xdm.eventType is fixed internally to
    /// "decisioning.propositionFetch".
    private func sendRawEdgeEvent(eventType: String, label: String) {
        let event = Event(name: "Raw Edge event (\(eventType))", type: EventType.edge, source: EventSource.requestContent, data: ["xdm": ["eventType": eventType, "testString": "xdm-\(label)"]])
        MobileCore.dispatch(event: event)
        self.dataContent = "Dispatched raw Edge event with xdm.eventType '\(eventType)' (\(label))"
    }

    var batch400Section: some View {
        VStack {
            Text("Batch 400 repro (real Edge Network error)").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            VStack {
                Text("Genuine HTTP 400 from Edge Network, not a mock").font(.system(size: 14)).foregroundColor(.gray)
                Button("Fire 2 events w/ invalid datastream (400 batch test)", action: {
                    // Both events below carry the xdm.eventType "batchingManualTest", whitelisted in the
                    // `batchTest` group of ADBMobileEdgeBatchingConfig.json, so they are eligible to batch.
                    // They also carry the SAME invalid `datastreamIdOverride` ("DummyDatastreamID"), which
                    // Tests/UpstreamIntegrationTests/UpstreamIntegrationTests.swift:536-558 and
                    // ConfigOverrideTests.swift:312 confirm makes the REAL Edge Network genuinely reject
                    // the request with HTTP 400 (error type EXEG-0003-400) - this is not a client-side or
                    // mocked failure. Because both events share the same override, hasSameRequestConfig()
                    // groups them into ONE batch request. Set consent to `pending` yourself (Collect
                    // Consent section below) BEFORE tapping this, then back to `yes` AFTER, so both land
                    // in the queue together. Expect in the device log: "Processing batch of 2
                    // ExperienceEvent(s)" -> one POST that comes back 400 -> "Batch of 2 events received
                    // 400; nothing ingested, exploding to individual requests." (EdgeHitProcessor.swift)
                    // -> 2 separate individual POSTs to the same invalid datastream, each failing with its
                    // own 400 independently (confirming the explode-to-individual fallback, not a single
                    // batch-wide drop).
                    sendInvalidDatastreamEvent(label: "1 (batched)")
                    sendInvalidDatastreamEvent(label: "2 (batched)")
                }).padding()
            }
        }
    }

    private func sendInvalidDatastreamEvent(label: String) {
        // xdm.eventType "batchingManualTest" is whitelisted in ADBMobileEdgeBatchingConfig.json's
        // `batchTest` group, so these events are eligible for batching under the xdm.eventType allow-list.
        let experienceEvent = ExperienceEvent(xdm: ["xdmtest": "data", "eventType": "batchingManualTest"],
                                              data: ["data": ["test": "data"]],
                                              datastreamIdOverride: "DummyDatastreamID")
        Edge.sendEvent(experienceEvent: experienceEvent) { (handles: [EdgeEventHandle]) in
            DispatchQueue.main.async {
                self.dataContent = "[\(label)] onComplete with \(handles.count) handle(s) - check device log for the 400/explode behavior"
            }
        }
        self.dataContent = "[\(label)] dispatched (invalid datastreamIdOverride)"
    }

    var consentSection: some View {
        VStack {
            Text("Collect Consent").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            HStack {
                Spacer()
                Button("Yes", action: {
                    Consent.update(with: ["consents": ["collect": ["val": "y"]]])
                    self.getConsents()
                })

                Spacer()
                Button("No", action: {
                    Consent.update(with: ["consents": ["collect": ["val": "n"]]])
                    self.getConsents()
                })

                Spacer()
                Button("Pending", action: {
                    Consent.update(with: ["consents": ["collect": ["val": "p"]]])
                    self.getConsents()
                })

                Spacer()
                Button("Get Consents", action: {
                    self.getConsents()
                })

                Spacer()
            }.padding()
        }
    }

    var edgeIdentitySection: some View {
        VStack {
            Text("Edge Identity").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            HStack(alignment: .top) {
                Spacer()
                Button("Update", action: {
                    self.updateIdentities()
                })

                Spacer()
                Button("Remove", action: {
                    self.removeIdentities()
                })

                Spacer()
                Button("Get Identities", action: {
                    self.getIdentities()
                })

                Spacer()
            }.padding()
        }
    }

    var coreView: some View {
        VStack {
            Text("Mobile Core").frame(maxWidth: .infinity, alignment: .leading).padding(10).font(.system(size: 20))
            HStack {
                Button("Reset IDs", action: {
                    MobileCore.resetIdentities()
                }).padding()

            }
        }
    }

    var identityDirectView: some View {
        VStack {
            Text("ECID:").bold().frame(maxWidth: .infinity, alignment: .leading).padding(10)
            Text(ecid)
        }
        .onAppear {
            self.getECID()
        }
    }

    private func getExtensionVersion() {
        version = Edge.extensionVersion
    }

    /// Set the Edge Network location hint based on the 'selectedRegion' state variable.
    /// - Parameter tag: the region id
    private func changeLocationHint(_ tag: RegionId) {
        var hint: String?
        switch selectedRegion {
        case .nil_value:
            hint = nil
        case .empty_value:
            hint = ""
        default:
            hint = selectedRegion.rawValue
        }

        Edge.setLocationHint(hint)
    }

    private func getECID() {
        Identity.getExperienceCloudId { value, error in
            if error != nil {
                self.ecid = ""
                return
            }

            self.ecid = value ?? ""
        }
    }

    private func updateIdentities() {
        let map = IdentityMap()
        map.add(item: IdentityItem.init(id: "primary@email.com", authenticatedState: .ambiguous, primary: true), withNamespace: "Email")
        map.add(item: IdentityItem(id: "secondary@email.com"), withNamespace: "Email")
        map.add(item: IdentityItem(id: "zzzyyyxxx"), withNamespace: "UserId")
        map.add(item: IdentityItem(id: "John Doe"), withNamespace: "UserName")
        Identity.updateIdentities(with: map)
        getIdentities()
    }

    private func removeIdentities() {
        Identity.removeIdentity(item: IdentityItem(id: "secondary@email.com"), withNamespace: "Email")
        getIdentities()
    }

    private func getIdentities() {
        Identity.getIdentities { identityMap, _ in
            if let identityMap = identityMap {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .prettyPrinted
                guard let data = try? encoder.encode(identityMap) else {
                    self.dataContent = "failed to encode IdentityMap"
                    return
                }
                self.dataContent = String(data: data, encoding: .utf8) ?? "failed to encode JSON to string"
            } else {
                self.dataContent = "IdentityMap was nil"
            }
        }
    }

    private func getConsents() {
        Consent.getConsents { consents, error in
            guard error == nil, let consents = consents else { return }
            guard let jsonData = try? JSONSerialization.data(withJSONObject: consents, options: .prettyPrinted) else { return }
            guard let jsonStr = String(data: jsonData, encoding: .utf8) else { return }
            self.dataContent = jsonStr
        }
    }

}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().preferredColorScheme(ColorScheme.dark)
    }
}

/// Location hint region ids
enum RegionId: String, CaseIterable, Identifiable {
    case or2, va6, irl1, ind1, jpn3, sgp3, aus3, nil_value = "nil", empty_value = "empty", invalid
    var id: Self { self }
}

extension Binding {
    func onChange(_ handler: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(
            get: { self.wrappedValue },
            set: { newValue in
                self.wrappedValue = newValue
                handler(newValue)
            }
        )
    }
}
