//
// AACFlutterPlugin+CardCount.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//
// The card-count observer, on the AtomicSwiftUISDK AACSession facade. It parses filters with
// AACSwiftUIFilterParser, shared with the card views.
//

import Flutter
import AtomicSwiftUISDK

private var kAACFlutterCardCountObserverId = 1

extension AACFlutterPlugin {
    func observeCardCount(_ containerId: String, atPollingInterval interval: NSNumber, filterJsonList filterJsons: [[String: Any]], result: @escaping FlutterResult) {
        let observer = AACFlutterCardCountObserver()

        let identifier = "AACFlutterCardCountObserver-\(kAACFlutterCardCountObserverId)"
        kAACFlutterCardCountObserverId += 1
        observer.identifier = identifier

        let filters = AACSwiftUIFilterParser.parseFilters(fromJson: filterJsons)

        DispatchQueue.main.async {
            let token = AACSession.observeCardCountForStreamContainer(withIdentifier: containerId,
                                                                      interval: interval.doubleValue,
                                                                      filters: filters) { cardCount in
                if let cardCount = cardCount {
                    DispatchQueue.main.async {
                        self.channel.invokeMethod("cardCountChanged", arguments: [
                            "streamContainerId": containerId,
                            "identifier": identifier,
                            "cardCount": cardCount
                        ])
                    }
                }
            }
            observer.token = token

            self.cardCountObservers[identifier] = observer
            result(identifier)
        }
    }

    func stopObservingCardCount(_ identifier: String, result: @escaping FlutterResult) {
        let observer = cardCountObservers[identifier]

        if let token = observer?.token {
            AACSession.stopObservingCardCount(token)
            cardCountObservers[identifier] = nil
        }

        result(true)
    }

    /// Stops every active card-count observer. Called from `logout` in the main plugin file.
    func stopAllCardCountObservers() {
        for (_, observer) in cardCountObservers {
            // The SDK matches stop calls by the token it returned from observe, so that is
            // what must be passed back.
            if let token = observer.token {
                AACSession.stopObservingCardCount(token)
            }
        }
        cardCountObservers.removeAll()
    }
}
