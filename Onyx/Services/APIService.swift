//
//  APIService.swift
//  Onyx
//
//  Created on 2026/06/16.
//

import Foundation
import FirebaseFunctions

final class APIService {

    private lazy var functions = Functions.functions()

    // MARK: - Shared context helper
    // Computes the user's own local date/time as a readable string,
    // sent with every LLM-facing call so the server never has to guess
    // (or wrongly assume its own server-clock time) what time it
    // actually is for this specific user.
    static func localDateTimeString() -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .short
        formatter.locale = Locale.current
        formatter.timeZone = TimeZone.current
        return formatter.string(from: Date())
    }

    func send(
        messages: [APIMessage],
        userName: String = "",
        streakCount: Int = 0,
        activeMemories: [String] = []
    ) async throws -> String {
        let messagePayload = messages.map { message in
            ["role": message.role, "content": message.content]
        }

        let payload: [String: Any] = [
            "messages": messagePayload,
            "userName": userName,
            "localDateTime": Self.localDateTimeString(),
            "streakCount": streakCount,
            "activeMemories": activeMemories,
        ]

        do {
            let result = try await functions.httpsCallable("sendMessage").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            throw URLError(.badServerResponse)
        }
    }

    /// Now richer than a single notableText — also accepts active
    /// memories, so a contextual message is the default outcome rather
    /// than requiring one narrow condition (a fresh notable moment) to
    /// be met. Pass an empty notableText and non-empty activeMemories
    /// (or vice versa) — at least one needs real content.
    func generateProactiveCallback(
        referencing notableText: String,
        userName: String,
        streakCount: Int = 0,
        activeMemories: [String] = []
    ) async throws -> String {
        let payload: [String: Any] = [
            "notableText": notableText,
            "userName": userName,
            "localDateTime": Self.localDateTimeString(),
            "streakCount": streakCount,
            "activeMemories": activeMemories,
        ]

        do {
            let result = try await functions.httpsCallable("generateProactiveCallback").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            throw URLError(.badServerResponse)
        }
    }

    /// New — for when the user opens the app by tapping the proactive
    /// notification specifically. Generates a self-aware reaction to
    /// having gotten their attention, rather than repeating the exact
    /// notification text as the in-app message.
    func generateNotificationTapReaction(
        originalNotificationText: String,
        userName: String,
        streakCount: Int = 0,
        activeMemories: [String] = []
    ) async throws -> String {
        let payload: [String: Any] = [
            "originalNotificationText": originalNotificationText,
            "userName": userName,
            "localDateTime": Self.localDateTimeString(),
            "streakCount": streakCount,
            "activeMemories": activeMemories,
        ]

        do {
            let result = try await functions.httpsCallable("generateNotificationTapReaction").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            throw URLError(.badServerResponse)
        }
    }

    /// New — the genuine "how's your day" opener for a brand new
    /// calendar day, when there's no pending notification message to
    /// show instead. The concrete implementation of Onyx greeting the
    /// user rather than passively waiting for them to type first.
    func generateNewDayGreeting(
        userName: String,
        streakCount: Int = 0,
        activeMemories: [String] = []
    ) async throws -> String {
        let payload: [String: Any] = [
            "userName": userName,
            "localDateTime": Self.localDateTimeString(),
            "streakCount": streakCount,
            "activeMemories": activeMemories,
        ]

        do {
            let result = try await functions.httpsCallable("generateNewDayGreeting").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            throw URLError(.badServerResponse)
        }
    }
}

/*
import Foundation
import FirebaseFunctions

// MARK: - Service
/// Calls Onyx's Cloud Function proxy instead of DeepSeek directly — the
/// API key and system prompt now live server-side, never in this app's
/// compiled binary. Firebase's callable functions automatically attach
/// and verify the signed-in user's auth token, so no manual token
/// handling is needed here.
final class APIService {

    private lazy var functions = Functions.functions()

    func send(messages: [APIMessage], userName: String = "") async throws -> String {
        // Convert to plain dictionaries — callable functions pass data
        // as [String: Any], not custom Codable types directly.
        let messagePayload = messages.map { message in
            ["role": message.role, "content": message.content]
        }

        let payload: [String: Any] = [
            "messages": messagePayload,
            "userName": userName,
        ]

        do {
            let result = try await functions.httpsCallable("sendMessage").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            // Surface a consistent error type regardless of whether this
            // was a network issue or a Cloud Function-thrown error —
            // ChatViewModel's existing catch blocks already handle this.
            throw URLError(.badServerResponse)
        }
    }

    /// Restored — dropped accidentally during the initial Cloud Function
    /// migration. ProactiveMessageService depends on this for generating
    /// a one-off check-in message referencing a specific notable moment,
    /// rather than falling back to a generic pre-written line.
    func generateProactiveCallback(referencing notableText: String, userName: String) async throws -> String {
        let payload: [String: Any] = [
            "notableText": notableText,
            "userName": userName,
        ]

        do {
            let result = try await functions.httpsCallable("generateProactiveCallback").call(payload)

            guard
                let data = result.data as? [String: Any],
                let reply = data["reply"] as? String
            else {
                throw URLError(.cannotParseResponse)
            }

            return reply

        } catch {
            throw URLError(.badServerResponse)
        }
    }
}
*/
