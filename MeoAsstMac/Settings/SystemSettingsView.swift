import SwiftUI

struct SystemSettingsView: View {
    @EnvironmentObject private var viewModel: MAAViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $viewModel.keepRunningAfterWindowClose) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("点击关闭后仅关闭窗口")
                    Text("关闭窗口后保持 MAA 在后台运行以继续执行任务或定时排班，点击程序坞图标可重新打开窗口，使用 ⌘Q 彻底退出")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $viewModel.preventSystemSleeping) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("阻止系统睡眠")
                    Text("日常任务定时执行会在系统休眠之后失效, 打开此功能可以阻止系统自动睡眠")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $viewModel.useWebGPU) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("使用WebGPU（实验功能）")
                    Text("修改后需重启MAA以生效")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
    }
}

struct SystemSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SystemSettingsView()
            .environmentObject(MAAViewModel())
    }
}
