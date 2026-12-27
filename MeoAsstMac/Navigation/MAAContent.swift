//
//  MAAContent.swift
//  MAA
//
//  Created by hguandl on 19/4/2023.
//

import SwiftUI

struct MAAContent: View {
    @Binding var sidebar: SidebarEntry?
    @Binding var selection: ContentEntry

    var body: some View {
        Group {
            switch sidebar {
            case .daily:
                TasksContent(selection: $selection.task)
            case .schedule:
                ScheduleContent(selection: $selection.schedule)
            case .copilot:
                CopilotContent()
            case .utility:
                UtilityContent(selection: $selection.utility)
            case .none:
                Text("请从边栏选择功能")
            }
        }
        .frame(minWidth: 260)
    }
}

struct MAAContent_Previews: PreviewProvider {
    static var previews: some View {
        MAAContent(
            sidebar: .constant(.daily),
            selection: .constant(.init())
        )
        .environmentObject(MAAViewModel())
    }
}

struct ContentEntry: Codable {
    var task: UUID?
    var schedule: ScheduleSection = .calendar
    var utility: UtilityEntry?
}
