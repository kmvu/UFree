//
//  UFreeLog.swift
//  UFree
//
//  Debug-only logging. Messages stay off release builds so names and ids never ship in device logs.
//

import os

enum UFreeLog {
    static func debug(_ message: String) {
        #if DEBUG
        Logger(subsystem: "com.khangvu.UFree", category: "debug")
            .debug("\(message, privacy: .private)")
        #endif
    }
}
