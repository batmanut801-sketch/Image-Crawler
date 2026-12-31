//
//  AppLockGate.swift
//  Image Crawler
//
//  Covers the app with a lock screen while Require Face ID is on, asking for
//  Face ID or the device passcode at launch and when returning to the app.
//

import SwiftUI
import LocalAuthentication

struct AppLockGate<Content: View>: View {
    @EnvironmentObject private var lockStore: AppLockStore
    @Environment(\.scenePhase) private var scenePhase

    private let content: () -> Content

    @State private var isUnlocked = false
    @State private var isAuthenticating = false
    @State private var statusMessage: String?
    @State private var attemptedAutoUnlock = false

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    private var isShowingLock: Bool {
        lockStore.requireFaceID && !isUnlocked
    }

    var body: some View {
        ZStack {
            content()
                .allowsHitTesting(!isShowingLock)
                .accessibilityHidden(isShowingLock)
            if isShowingLock {
                lockedScreen
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isShowingLock)
        .onAppear {
            if isShowingLock && !attemptedAutoUnlock {
                attemptedAutoUnlock = true
                authenticate()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                if lockStore.requireFaceID {
                    isUnlocked = false
                    statusMessage = nil
                    attemptedAutoUnlock = false
                }
            case .active:
                if isShowingLock && !isAuthenticating && !attemptedAutoUnlock {
                    attemptedAutoUnlock = true
                    authenticate()
                }
            default:
                break
            }
        }
        .onChange(of: lockStore.requireFaceID) { _, _ in
            // Toggling the setting happens inside the app, so the current visit stays unlocked.
            isUnlocked = true
            statusMessage = nil
            attemptedAutoUnlock = false
        }
    }

    private var lockedScreen: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Image Crawler is locked")
                    .font(.headline)
                Text(statusMessage ?? "Use Face ID or your passcode to see your crawls.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button {
                    authenticate()
                } label: {
                    Label("Unlock", systemImage: "faceid")
                        .frame(minWidth: 140, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAuthenticating)
            }
        }
    }

    private func authenticate() {
        guard !isAuthenticating, lockStore.requireFaceID, !isUnlocked else { return }
        let context = LAContext()
        var error: NSError?
        let policy = LAPolicy.deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: &error) else {
            isUnlocked = false
            statusMessage = "Face ID or the passcode isn't available on this device."
            return
        }
        isAuthenticating = true
        statusMessage = nil
        Task { @MainActor in
            do {
                let success = try await evaluatePolicy(context: context, reason: "Unlock Image Crawler")
                if success {
                    isUnlocked = true
                    statusMessage = nil
                } else {
                    isUnlocked = false
                    statusMessage = "Authentication failed. Tap Unlock to try again."
                }
            } catch {
                isUnlocked = false
                statusMessage = "Authentication was cancelled or unavailable. Tap Unlock to try again."
            }
            isAuthenticating = false
        }
    }

    private func evaluatePolicy(context: LAContext, reason: String) async throws -> Bool {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }
}
