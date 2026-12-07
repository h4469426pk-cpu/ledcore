import ActivityKit
import SwiftUI
import WidgetKit

struct LEDActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LEDControlAttributes.self) { context in
            LockScreenActivity(state: context.state)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { if let main = state.main { MasterToggle(state: state, item: main, size: 40) } }
                DynamicIslandExpandedRegion(.center) {
                    if let main = state.main { ActivityTitle(item: main).frame(maxWidth: .infinity, alignment: .leading).dynamicTypeSize(...DynamicTypeSize.large) }
                }
                DynamicIslandExpandedRegion(.trailing) { if let main = state.main { BrightnessButtons(state: state, item: main, showsValue: false) } }
                DynamicIslandExpandedRegion(.bottom) { IslandBottom(state: state) }
            } compactLeading: {
                IslandLeading(state: state)
            } compactTrailing: {
                IslandTrailing(state: state)
            } minimal: {
                IslandDot(state: state)
            }
            .keylineTint(state.look.keyline?.color)
            .widgetURL(state.main.map { SharedLights.url($0.id) })
        }
    }
}

private struct LockScreenActivity: View {
    let state: ActivityState
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        // Écran toujours allumé : un fond clair éblouirait.
        LockScreenView(state: state)
            .activityBackgroundTint(isDimmed ? .black : state.look.backgroundTint)
            .activitySystemActionForegroundColor(.primary)
            .widgetURL(state.main.map { SharedLights.url($0.id) })
    }
}
