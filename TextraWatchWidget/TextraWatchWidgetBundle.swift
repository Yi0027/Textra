//
//  TextraWatchWidgetBundle.swift
//  TextraWatchWidget
//
//  WidgetKit bundle exposing TextraWatch Complications & Smart Stack widgets.
//

import WidgetKit
import SwiftUI

@main
struct TextraWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuickDictateWidget()
        TasksStatusWidget()
    }
}
