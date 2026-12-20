//
//  OnboardingView.swift
//  Textra
//
//  Compact first-launch welcome sheet offering to create an interactive
//  multi-folder Tutorial Vault or skip straight to an empty workspace.
//

import SwiftUI

public struct OnboardingView: View {
    public let palette: TextraThemePalette
    public let onStartTutorial: () -> Bool
    public let onSkip: () -> Void

    public init(
        palette: TextraThemePalette,
        onStartTutorial: @escaping () -> Bool,
        onSkip: @escaping () -> Void
    ) {
        self.palette = palette
        self.onStartTutorial = onStartTutorial
        self.onSkip = onSkip
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.accent.opacity(0.16))
                        .frame(width: 54, height: 54)
                    Image(systemName: "book.pages.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("empty.noVault.title")
                        .font(.title2.bold())
                        .foregroundStyle(palette.primaryText)
                    Text("onboarding.interactiveTutorialStarterGuide")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Text("onboarding.takeAGuidedTour")
                .font(.callout)
                .foregroundStyle(palette.primaryText.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Spacer()

                Button("onboarding.skip") {
                    onSkip()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    _ = onStartTutorial()
                } label: {
                    Label("onboarding.startTutorial", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(maxWidth: 480)
        .background(palette.windowBackground)
        .tint(palette.accent)
    }
}
