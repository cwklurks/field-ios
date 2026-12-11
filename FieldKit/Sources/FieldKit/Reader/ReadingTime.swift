// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// How long an article takes to read, for the line under Reader's title.
/// Adults read non-fiction silently at about 238 words a minute (Brysbaert,
/// 2019). Scripts written without spaces count by character instead, at
/// about 500 a minute.
public enum ReadingTime {
    static let wordsPerMinute = 238.0
    static let charactersPerMinute = 500.0

    public static func words(in text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// At least one, rounded to the nearest minute.
    public static func minutes(for text: String) -> Int {
        var unspaced = 0
        var spaced = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if isUnspaced(scalar) {
                unspaced += 1
                spaced.append(" ")
            } else {
                spaced.append(scalar)
            }
        }
        let time = Double(words(in: String(spaced))) / wordsPerMinute + Double(unspaced) / charactersPerMinute
        return max(1, Int(time.rounded()))
    }

    public static func label(minutes: Int) -> String {
        "\(minutes) min read"
    }

    /// Han, kana, and Thai, Lao and Khmer, which don't put spaces between words.
    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F,
             0x0E00...0x0EFF, 0x1780...0x17FF:
            true
        default:
            false
        }
    }
}
