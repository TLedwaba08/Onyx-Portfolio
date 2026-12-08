//
//  APIMessage.swift
//  Onyx
//
//  Created on 2026/06/16.
//


import Foundation

// MARK: - Request / Response Models

struct APIMessage: Codable {
    let role: String
    let content: String
}

struct APIRequest: Codable {
    let model: String
    let messages: [APIMessage]
    let temperature: Double
    let max_tokens: Int
}

struct APIResponse: Codable {
    struct Choice: Codable {
        struct Message: Codable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}
