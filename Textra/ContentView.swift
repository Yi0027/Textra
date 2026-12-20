//
//  ContentView.swift
//  Textra
//
//  Root content view hosting the Textra WorkspaceView.
//
#if os(macOS)
import SwiftUI

struct ContentView: View {
    @Bindable var workspace: WorkspaceState

    var body: some View {
        WorkspaceView(workspace: workspace)
            .preferredColorScheme(workspace.settings.themePreset.preferredColorScheme)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}
#endif
