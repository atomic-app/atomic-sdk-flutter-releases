//
// NSDate+ISOString.swift
// Atomic SDK - Flutter
// Copyright © 2024 Atomic.io Limited. All rights reserved.
//

import Foundation

extension Date {

    /**
     Turns an NSDate into an ISO NSString
     */
    func aacFlutter_ISONSStringFromNSDate() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        let iso8601String = dateFormatter.string(from: self)
        return iso8601String
    }
}
