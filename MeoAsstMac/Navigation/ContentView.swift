//
//  ContentView.swift
//  MAA
//
//  Created by hguandl on 13/4/2023.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: MAAViewModel

    @State private var selectedSidebar: SidebarEntry? = .daily
    @State private var selectedContent = ContentEntry()

    @AppStorage("CaptureNoticeIgnored") private var captureNoticeIgnored = false
    @Environment(\.openSettings) private var openSettings
    @State private var showCaptureNotice = false

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selectedSidebar, showUpdate: $viewModel.showResourceUpdate) {
                try await viewModel.reloadResources(channel: viewModel.clientChannel)
            }
        } content: {
            MAAContent(sidebar: $selectedSidebar, selection: $selectedContent)
        } detail: {
            MAADetail(sidebar: $selectedSidebar, selection: $selectedContent)
        }
        .task {
            do {
                try await viewModel.initialize()
            } catch {
                viewModel.logError("初始化失败: \(error.localizedDescription)")
            }
        }
        .alert("兼容性提示", isPresented: $showCaptureNotice) {
            Button("去设置…") {
                openSettings()
            }
            Button("不再提示") {
                captureNoticeIgnored = true
            }
        } message: {
            Text(
                """
                自macOS 27.3起，PlayTools的部分截图方式可能失效。

                建议将“设置” > “连接设置” > “截图模式”切换为“系统屏幕捕捉”。
                """)
        }
        .onAppear {
            if #available(macOS 27.3, *),
                !captureNoticeIgnored,
                viewModel.touchMode == .MacPlayTools,
                [.RGBA, .BGR].contains(viewModel.toolsMode)
            {
                showCaptureNotice = true
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(MAAViewModel())
    }
}
