//
// NSString+FlutterHexData.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Foundation

extension String {

    /**
     Scans each character in this string, converting it to a hexidecimal digit,
     and returning the result as an NSData instance.

     If a character does not represent a valid hex digit, the character is skipped.
     */
    // From https://stackoverflow.com/a/13627835
    func aacFlutter_dataFromHexString() -> Data {
        let hex = lowercased()
        var data = Data()

        var byteChars: [CChar] = [0, 0, 0]

        var i = 0
        let units = Array(hex.utf16)
        let length = units.count

        while i < length - 1 {
            // Int8(truncatingIfNeeded:) reproduces the Objective-C `char c = [hex
            // characterAtIndex:i]` truncation of the UTF-16 code unit (sign included).
            let c = Int8(truncatingIfNeeded: units[i])
            i += 1

            // '0' = 0x30, '9' = 0x39, 'a' = 0x61, 'f' = 0x66.
            if c < 0x30 || (c > 0x39 && c < 0x61) || c > 0x66 {
                continue
            }

            byteChars[0] = c
            // Second character consumed unvalidated, as in the Objective-C original.
            byteChars[1] = Int8(truncatingIfNeeded: units[i])
            i += 1
            let wholeByte = UInt8(truncatingIfNeeded: strtol(byteChars, nil, 16))
            data.append(wholeByte)
        }

        return data
    }
}
