//
// NSString+ParsedDate.swift
// Atomic SDK - Flutter
// Copyright © 2024 Atomic.io Limited. All rights reserved.
//

import Foundation

extension String {

    /**
     Parses the string to a date
     */
    func aacFlutter_NSDateFromDateString() -> Date? {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        let date = dateFormatter.date(from: self)
        return date
    }
}
