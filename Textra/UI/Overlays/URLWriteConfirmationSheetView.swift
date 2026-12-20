//
//  URLWriteConfirmationSheetView.swift
//  Textra
//
//  Non-bypassable confirmation modal displayed before external `textra://` URLs
//  create or append to Markdown notes when confirmation is enabled in Settings.
//

import SwiftUI

public nonisolated struct PendingURLWriteRequest: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let rawURLString: String
    public let action: TextraURLAction
    public let targetDescription: String
    public let contentPreview: String?

    public init(
        rawURLString: String,
        action: TextraURLAction,
        targetDescription: String,
        contentPreview: String?
    ) {
        self.rawURLString = rawURLString
        self.action = action
        self.targetDescription = targetDescription
        self.contentPreview = contentPreview
    }
}

public struct URLWriteConfirmationSheetView: View {
    public let request: PendingURLWriteRequest
    public let palette: TextraThemePalette
    public let onAllow: () -> Void
    public let onDeny: () -> Void

    public init(
        request: PendingURLWriteRequest,
        palette: TextraThemePalette,
        onAllow: @escaping () -> Void,
        onDeny: @escaping () -> Void
    ) {
        self.request = request
        self.palette = palette
        self.onAllow = onAllow
        self.onDeny = onDeny
    }

    public var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "link.badge.plus")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("url.confirmExternalURLAction")
                        .font(.headline)
                    Text(request.action.actionTitle)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("wysiwyg.target")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Text(request.targetDescription)
                    .font(.callout.monospaced())
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 6))
            }

            if let preview = request.contentPreview, !preview.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("url.contentToWrite")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    ScrollView {
                        Text(preview)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 130)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 6))
                }
            }

            Text("url.youCanAdjustURL")
                .font(.caption2)
                .foregroundStyle(palette.secondaryText)

            HStack {
                Spacer()
                Button("encryption.deny", role: .cancel, action: onDeny)
                    .keyboardShortcut(.cancelAction)
                Button("url.allowWrite", action: onAllow)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        #else
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label(request.action.actionTitle, systemImage: "link.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accent)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("wysiwyg.target")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)
                        Text(request.targetDescription)
                            .font(.callout.monospaced())
                            .foregroundStyle(palette.primaryText)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                    }

                    if let preview = request.contentPreview, !preview.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("url.contentToWrite")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            ScrollView {
                                Text(preview)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(palette.primaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                            }
                            .frame(maxHeight: 160)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    Text("url.youCanAdjustURL")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(16)
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("url.confirmExternalURLAction"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("encryption.deny", role: .cancel, action: onDeny)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("url.allowWrite", action: onAllow)
                }
            }
        }
        #endif
    }
}
