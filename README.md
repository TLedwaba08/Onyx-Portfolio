# Onyx — AI Companion

## Overview

Onyx is a personal iOS project developed with AI assistance and previously published on the App Store. This repository contains a sanitised portfolio snapshot of the original application.

Onyx is a single-character companion. You can talk to it by text or voice, revisit a conversation and see memories drawn from earlier chats.

## Key Features

- Text conversations with saved history and pinned messages.
- Voice input through Apple’s Speech framework and spoken replies from Google Cloud Text-to-Speech. The character’s mouth moves with the playback volume.
- Local check-in notifications, daily streaks and activity summaries. Check-ins can use recent conversation context or a prewritten line.
- Sign in with Apple or Google, with subscription paywalls and daily message limits.

## Tech Stack

The iPhone app uses SwiftUI, Swift concurrency, AVFoundation, Speech, StoreKit 2 and Superwall. Firebase provides authentication, Firestore storage and callable Cloud Functions running on Node.js. The functions call DeepSeek for text generation and Google Cloud Text-to-Speech for audio.

## Architecture Notes

Views use view models and services for chat, account and audio operations. The iOS client calls authenticated Firebase functions. The backend holds the DeepSeek key and the character prompt. It can send messages, the user’s chosen name, local time, streak and saved memories to DeepSeek. Voice playback sends reply text to Google Cloud. Speech recognition can use Apple’s servers.

The client checks account and device message counts, reads StoreKit introductory offers and sends a subscription flag for voice selection. The functions do not independently verify the subscription or enforce those daily limits. Account deletion removes the Firebase sign-in account and profile document. Message and memory subcollections can remain.

## Screenshot

<img src="docs/screenshots/preview-1.webp" alt="Original App Store preview of the Onyx character on the home screen" width="250">

## Getting Started

Source review requires no accounts. Running the connected features requires your own development services.

1. Open `Onyx.xcodeproj` in Xcode with the iOS 26 SDK or later and resolve the pinned Swift packages. The iPhone target supports iOS 17 or later. Choose your own bundle identifier and signing team and configure Sign in with Apple.
2. Register that iOS bundle in a development Firebase project. Enable Apple and Google sign-in, create Firestore and configure access rules for your development users. This snapshot does not include deployed Firestore rules. Download your project’s `GoogleService-Info.plist` into `Onyx/`. The plist under `Config/` illustrates its fields.
3. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig`. Set the Google callback scheme from the plist’s `REVERSED_CLIENT_ID` and supply your own Superwall public SDK key. For paywalls, configure your own products, the `pro` entitlement and the `onboarding_complete`, `message_limit_reached` and `settings_upgrade` placements. The shared scheme includes a local StoreKit fixture.
4. For chat and speech, use Node.js 24 and run `npm ci` in `functions/`. Configure the callable functions in the same development project, set the server-side `DEEPSEEK_API_KEY` secret, and enable Google Cloud Text-to-Speech with a runtime identity permitted to use it. Keep server credentials out of the app. If using the Firebase CLI, explicitly select your development project. `Config/firebaserc.example` illustrates a named alias.
5. Build and run the Onyx scheme. Allow microphone and speech access to use voice input, and notifications to receive check-ins. The client uses the Firebase project in its plist. Starting the Functions emulator alone does not redirect the client.
