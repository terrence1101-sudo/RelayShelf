import SwiftUI
import RelayCore

struct ProjectForm: View {
    @ObservedObject var store: Store
    @LocalState var project: Project
    @Environment(\.dismiss) private var dismiss
    @LocalState private var showOptions = false
    @LocalState private var due = Date()

    var body: some View {
        VStack(spacing:0) {
            HStack {
                ProjectGlyph(icon:project.symbol)
                Text(store.workspace.projects.contains { $0.id == project.id } ? "编辑项目" : "新建项目")
                    .font(.title2.bold())
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    store.save(project)
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(project.validationError != nil || store.readOnly)
            }.padding(18)
            Rule()
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    VStack(alignment:.leading,spacing:9) {
                        LabelHeader(name:"项目名称")
                        TextField("例如：春季特刊",text:$project.name)
                        HStack(spacing:7) {
                            ForEach(ProjectGlyph.icons,id:\.self) { icon in
                                Button { project.symbol = icon } label: {
                                    Image(systemName:icon).frame(width:25,height:25)
                                        .foregroundStyle(project.symbol == icon ? Color.accentInk : .quiet)
                                        .background(project.symbol == icon ? Color.accentTint : .clear,in:RoundedRectangle(cornerRadius:5))
                                }.buttonStyle(.plain).accessibilityLabel("图标 " + icon)
                            }
                        }
                    }
                    HStack {
                        TextField("工作组，留空时不分组",text:$project.group)
                        if !store.groups.isEmpty {
                            Menu("已有分组") {
                                ForEach(store.groups,id:\.self) { group in Button(group) { project.group = group } }
                            }.fixedSize()
                        }
                        Picker("跟进状态",selection:$project.stage) {
                            ForEach(Stage.allCases,id:\.self) { Text($0.label).tag($0) }
                        }.fixedSize()
                    }
                    HStack {
                        Toggle("加星标",isOn:$project.starred)
                        Toggle("复查日期",isOn:Binding(get:{ project.due != nil },set:{ project.due = $0 ? due : nil }))
                            .padding(.leading,10)
                        if project.due != nil {
                            DatePicker("日期",selection:Binding(get:{ project.due ?? due },set:{ due = $0; project.due = $0 }),
                                       displayedComponents:.date).labelsHidden()
                                .environment(\.timeZone,ClockText.calendar.timeZone)
                            Text("北京时间").foregroundStyle(Color.quiet).font(.caption)
                        }
                        Spacer()
                    }
                    TextField("跟进人或负责团队（可选）",text:Binding(get:{ project.owner ?? "" },set:{ project.owner = $0 }))
                    TextField("我的下一步，留空则使用资料中的下一步",text:$project.next,axis:.vertical).lineLimit(1...5)
                    TextField("本机备注",text:$project.note,axis:.vertical).lineLimit(2...8)
                    Rule()
                    HStack {
                        LabelHeader(name:"关联资料")
                        Button { chooseFiles() } label: { Label("选文件或目录",systemImage:"plus") }
                        Button("手填路径") { project.sources.append(Source(path:"")) }
                    }
                    Text("优先显示排在前面的记录。把最新进展放在第一位。只读本机文件，摘要保存在此 Mac。")
                        .font(.system(size:12)).foregroundStyle(Color.quiet).lineSpacing(4)
                    ForEach($project.sources) { $source in
                        VStack(alignment:.leading,spacing:9) {
                            HStack {
                                TextField("资料别名",text:$source.label)
                                Picker("读取",selection:$source.format) {
                                    ForEach(Format.allCases,id:\.self) { f in Text(f.label).tag(f) }
                                }.fixedSize()
                                GlyphButton(icon:"arrow.up",help:"上移") {
                                    if let index = project.sources.firstIndex(where: { $0.id == source.id }), index > 0 {
                                        project.sources.swapAt(index,index-1)
                                    }
                                }.disabled(project.sources.first?.id == source.id)
                                GlyphButton(icon:"minus.circle",help:"解除关联，保留原件") {
                                    let id = source.id
                                    project.sources.removeAll { $0.id == id }
                                }
                            }
                            TextField("~/Documents/…",text:$source.path,axis:.vertical).lineLimit(1...4)
                            if source.format == .json || (source.format == .auto && source.path.lowercased().hasSuffix(".json")) {
                                TextField("可选字段，例如 status,next,version,progress.total",text:$source.fields)
                            }
                        }.padding(12).background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
                    }
                    DisclosureGroup("高级设置 · 原会话与路径规则",isExpanded:$showOptions) {
                        VStack(alignment:.leading,spacing:9) {
                            TextField("Codex 会话编号（可不填）",text:$project.thread)
                            Text("只填 UUID。跳转使用本机 Codex，程序不会读取或发送聊天。\n资料路径支持一处带前缀或后缀的 *，如 ~/Documents/简报/周报*.md。按修改时间取最近匹配项，不递归。JSON 字段用英文逗号分隔，最多 12 个，填写后只显示指定字段。")
                                .font(.system(size:12)).lineSpacing(4).foregroundStyle(Color.quiet)
                        }.padding(.top,6)
                    }
                }.padding(22).textFieldStyle(.roundedBorder)
            }
            if let invalid = project.validationError, !project.name.trim.isEmpty {
                Text(invalid).foregroundStyle(Color.roseInk).padding(10)
            }
            if let failure = store.failure {
                Text(failure).foregroundStyle(Color.roseInk).padding(10)
            }
        }.frame(width:655,height:604).background(Color.paper)
            .onAppear { if let existing = project.due { due = existing } }
    }
    private func chooseFiles() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.prompt = "关联"
        picker.message = "只关联需要跟进的资料，不会修改原件。"
        if picker.runModal() == .OK {
            for url in picker.urls where !project.sources.contains(where: { $0.path == url.path }) {
                if project.name.trim.isEmpty { project.name = url.deletingPathExtension().lastPathComponent }
                project.sources.append(Source(path:url.path))
            }
        }
    }
}

struct Handoff: View {
    @ObservedObject var store: Store
    let entry: Entry?
    var brief: String = ""
    @Environment(\.dismiss) private var dismiss
    @LocalState private var paths = false
    @LocalState private var text = ""
    @LocalState private var original = ""
    @LocalState private var askReplace = false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label(entry == nil ? "当前列表简报" : "交接单预览",systemImage:"doc.on.doc").font(.title2.bold())
            Text("只复制到剪贴板，不发送。复制前请检查内容和隐私信息，修改不会写回原件。")
                .foregroundStyle(Color.quiet).lineSpacing(4)
            TextEditor(text:$text).font(.system(size:14)).lineSpacing(4)
                .scrollContentBackground(.hidden).padding(12)
                .background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.edge))
            HStack {
                if entry != nil {
                    Toggle("附本机路径",isOn:Binding(get:{ paths },set:{ _ in
                        if text == original { rebuild() } else { askReplace = true }
                    }))
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(entry == nil ? "复制简报" : "复制交接单") { store.copy(text) }.buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction).disabled(text.trim.isEmpty)
            }
        }.padding(24).frame(width:590,height:508).background(Color.paper)
            .onAppear { original = entry?.handoff() ?? brief; text = original }
            .confirmationDialog("切换路径选项会重建预览，替换本次手动编辑。",isPresented:$askReplace) {
                Button("重建预览") { rebuild() }
                Button("保留编辑",role:.cancel) {}
            }
    }
    private func rebuild() {
        guard let entry else { return }
        paths.toggle()
        original = entry.handoff(includePaths:paths)
        text = original
    }
}

struct RemovePanel: View {
    @ObservedObject var store: Store
    let project: Project
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("移出「\(project.name)」？").font(.headline)
            Text("从当前工作区移除卡片、备注与历史。原文件不动。上一次本地备份可能仍含这些数据。只想暂停跟进，可选归档。")
                .lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("移出工作区",role:.destructive) { store.remove(project) }
            }
        }.padding(22).frame(width:410)
    }
}

struct Guide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Emblem(size:41)
                Text("交接台 · RelayShelf").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            ForEach([
                ("01　关联自己的记录","按 ⌘N 或把文件拖进窗口。Markdown、TXT、日志默认取末段，JSON 看状态、版本和下一步。文档或成片默认只取文件信息。每个项目可以关联多份资料。"),
                ("02　看变化，别漏决定","启动、回到前台或按 ⌘R 时核对。圆点表示资料未读。手动选「待决定」或 JSON 字段 needs_decision、author_review_pending 为真会汇入待我决定。复查日期仅在应用里提示，含已过期项目。"),
                ("03　查证据，留交接","「变化」比较上次已读或上一条记录。已读只影响本机标记，不代表任何批准。点开资料查看原件。⇧⌘C 预览单项交接，⇧⌘B 汇总当前筛选结果。核对隐私后复制。"),
                ("04　跟进 GitHub","按 ⇧⌘G 连接公开仓库。需在本机登录 gh，首次导入静默。打开窗口期间按 GitHub 允许的间隔核对，暂停或关闭即停。点留言下方的「回复」或「指派给」并核对后提交。"),
                ("05　存放在哪里","项目保留最近 12 次变化的摘要和一份备份。GitHub 设置与摘要另存本机，项目文件不会发送给 GitHub。搜索 ⌘F，切换条目 ⌘↑ / ⌘↓。")
            ],id:\.0) { item in
                VStack(alignment:.leading,spacing:6) {
                    Text(item.0).font(.headline).foregroundStyle(Color.accentInk)
                    Text(item.1).font(.system(size:14)).fixedSize(horizontal:false,vertical:true).lineSpacing(4)
                }
            }
        }.padding(26).frame(width:550).background(Color.paper)
    }
}
