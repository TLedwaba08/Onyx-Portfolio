//
//  CharacterDisplayState.swift
//  Onyx
//
//  Created on 2026/06/18.
//

import Foundation

// MARK: - Character Display State
/// What the character should visually communicate right now.
/// CharacterStage computes this from ChatViewModel and passes it down —
/// errored always wins, since errors are abrupt and should override
/// whatever else was happening immediately.
///
/// .reacting and .daydreaming are NEW — unlike the other states, these
/// aren't driven by ChatViewModel's conversation state at all, they're
/// purely home-screen idle-time flourishes, only ever shown when
/// nothing conversational is actually happening.
enum CharacterDisplayState {
    case idle
    case listening
    case thinking
    case speaking
    case errored
    case reacting
    case daydreaming
}

/*
import Foundation

// MARK: - Character Display State
/// What the character should visually communicate right now.
/// CharacterStage computes this from ChatViewModel and passes it down —
/// errored always wins, since errors are abrupt and should override
/// whatever else was happening immediately.
enum CharacterDisplayState {
    case idle
    case listening
    case thinking
    case speaking
    case errored
}
*/
