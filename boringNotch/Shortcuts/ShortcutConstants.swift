//
//  Constants.swift
//  boringNotch
//
//  Created by Richard Kunkli on 16/08/2024.
//

import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    static let clipboardHistoryPanel = Self("clipboardHistoryPanel", default: .init(.c, modifiers: [.shift, .command]))
    static let toggleMicrophone = Self("toggleMicrophone", default: .init(.f5, modifiers: [.function]))
    static let decreaseBacklight = Self("decreaseBacklight", default: .init(.f1, modifiers: [.command]))
    static let increaseBacklight = Self("increaseBacklight", default: .init(.f2, modifiers: [.command]))
    static let toggleSneakPeek = Self("toggleSneakPeek", default: .init(.h, modifiers: [.command, .shift]))
    static let toggleNotchOpen = Self("toggleNotchOpen", default: .init(.i, modifiers: [.command, .shift]))
    static let captureScreenshot = Self("captureScreenshot", default: .init(.s, modifiers: [.control, .option, .command]))
    static let captureRegion = Self("captureRegion", default: .init(.g, modifiers: [.control, .option, .command]))
    static let captureRecording = Self("captureRecording", default: .init(.r, modifiers: [.control, .option, .command]))
    static let stopRecording = Self("stopRecording", default: .init(.x, modifiers: [.control, .option, .command]))
}
