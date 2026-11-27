//
//  Item.swift
//  iPili
//
//  Created by iCerya on 2026/11/27.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
