import SwiftUI
import RelayCore

struct Inspector: View {
    @ObservedObject var store: Store
    let entry: Entry
    var p: Project { entry.project }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6) {
                Label(p.section,systemImage:"folder").font(.system(size:13,weight:.medium))
                    .foregroundStyle(Color.quiet).lineLimit(1)
                if p.archived { Tag(text:"归档",color:.quiet) }
                Spacer(minLength:4)
                GlyphButton(icon:p.starred ? "star.fill" : "star",help:p.starred ? "取消星标" : "加星标",color:p.starred ? .star : .quiet) {
                    store.update(p.id) { $0.starred.toggle() }
                }
                if !store.demo {
                    GlyphButton(icon:"square.and.pencil",help:"编辑项目  ⌘E") { store.panel = .project(p) }
                }
                Menu {
                    if !store.demo {
                        Button("编辑资料与备注…") { store.panel = .project(p) }
                        Divider()
                    }
                    Menu("跟进状态") {
                        ForEach(Stage.allCases,id:\.self) { stage in
                            Button {
                                store.update(p.id) { $0.stage = stage; $0.edited = .now }
                            } label: {
                                if p.stage == stage { Label(stage.label,systemImage:"checkmark") }
                                else { Text(stage.label) }
                            }
                        }
                    }
                    Button(p.archived ? "恢复跟进" : "移到归档") { store.update(p.id) { $0.archived.toggle() } }
                    if !store.demo {
                        Divider()
                        Button("移出工作区…",role:.destructive) { store.panel = .remove(p) }
                    }
                } label: { Image(systemName:"ellipsis.circle").font(.system(size:16)).frame(width:25,height:30) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作").accessibilityLabel("更多操作")
            }.padding(.horizontal,24).frame(height:55).disabled(store.readOnly)
            ScrollView {
                VStack(alignment:.leading,spacing:21) {
                    HStack(alignment:.top,spacing:13) {
                        ProjectGlyph(icon:p.symbol,size:50)
                        VStack(alignment:.leading,spacing:9) {
                            Text(p.name).font(.system(size:23,weight:.bold)).fixedSize(horizontal:false,vertical:true)
                                .textSelection(.enabled).lineSpacing(3)
                            if !p.contact.isEmpty {
                                Label(p.contact,systemImage:"person.crop.circle")
                                    .font(.system(size:13)).foregroundStyle(Color.quiet)
                                    .lineLimit(2).help("跟进人　" + p.contact).textSelection(.enabled)
                            }
                            HStack(spacing:7) {
                                Tag(text:entry.stage.label,color:entry.stage.tone)
                                if let due = p.due {
                                    Label(ClockText.stamp(due,"M月d日") + " 复查",systemImage:"calendar")
                                        .foregroundStyle(entry.isDue ? Color.amberInk : .quiet).font(.system(size:12))
                                }
                                if entry.issue { Tag(text:"资料异常",color:.roseInk) }
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,11)
                    HStack(spacing:24) {
                        ForEach(InspectorTab.allCases) { tab in
                            let active = tab == store.tab
                            Button { store.tab = tab } label: {
                                HStack(spacing:5) {
                                    Text(tab.rawValue).font(.system(size:14,weight:active ? .semibold : .regular))
                                    if tab == .changes && entry.trail.unread {
                                        Circle().fill(Color.accentInk).frame(width:6,height:6)
                                    }
                                }.frame(height:38)
                                    .foregroundStyle(active ? Color.accentInk : .quiet)
                                    .overlay(alignment:.bottom) {
                                        if active { Capsule().fill(Color.accentInk).frame(height:2.5) }
                                    }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        Spacer()
                        if let at = entry.current?.modified {
                            Text(ClockText.stamp(at,"MM/dd HH:mm") + " 更新")
                                .lineLimit(1).font(.system(size:12)).foregroundStyle(Color.quiet)
                                .help(ClockText.stamp(at) + " 北京时间 · 最近资料修改")
                        }
                    }.background(alignment:.bottom) { Rule() }
                    switch store.tab {
                    case .overview: Overview(store:store,entry:entry)
                    case .changes: Changes(entry:entry)
                    case .history: History(entry:entry)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,28).padding(.bottom,24)
            }
            Rule()
            ViewThatFits(in:.horizontal) {
                actions(full:true)
                actions(full:false)
            }.padding(.horizontal,23).padding(.vertical,16).background(Color.paper)
        }.background(Color.canvas)
    }

    func actions(full: Bool) -> some View {
        HStack(spacing:9) {
            if !p.sources.isEmpty {
                Button { store.mark(entry) } label: {
                    Label(entry.trail.unread ? "标为已读" : "标为未读",systemImage:entry.trail.unread ? "checkmark.circle" : "envelope.badge")
                }.buttonStyle(SmallControl(compact:!full)).disabled(store.readOnly || entry.current == nil)
            }
            Spacer(minLength:0)
            if p.threadURL != nil && !store.demo {
                Button { store.openThread(p) } label: {
                    Label(full ? "打开原会话" : "原会话",systemImage:"bubble.left")
                }.buttonStyle(SmallControl(compact:!full)).help("仅跳转，不自动发送")
            }
            Button { store.panel = .share(entry) } label: {
                Label("生成交接单",systemImage:"doc.on.doc")
            }.buttonStyle(SmallControl(filled:true,compact:!full)).help("预览后再复制  ⇧⌘C")
        }.lineLimit(1)
    }
}

struct Overview: View {
    @ObservedObject var store: Store
    let entry: Entry
    var body: some View {
        let readings = entry.current?.readings ?? []
        let meta = readings.flatMap(\.facts).filter { $0.key != "大小" && $0.key != "类型" }
        VStack(alignment:.leading,spacing:21) {
            if entry.current?.needsDecision == true {
                Label("关联记录中有待确认事项",systemImage:"hand.raised")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(Color.amberInk)
            }
            if entry.project.archived {
                Text("已暂停读取资料。恢复跟进后重新核对。").font(.system(size:13)).foregroundStyle(Color.quiet)
            }
            if !entry.warnings.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(entry.warnings,id:\.self) { note in
                        Label(note,systemImage:"exclamationmark.circle")
                            .fixedSize(horizontal:false,vertical:true).lineSpacing(4).textSelection(.enabled)
                    }
                }.font(.system(size:13,weight:.medium)).foregroundStyle(Color.amberInk)
                    .padding(13).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color.amberTint,in:RoundedRectangle(cornerRadius:10))
            }
            if !entry.next.isEmpty {
                VStack(alignment:.leading,spacing:9) {
                    Label(entry.project.next.trim.isEmpty ? "记录中的下一步" : "我的下一步",systemImage:"arrow.turn.down.right")
                        .font(.system(size:13,weight:.semibold)).foregroundStyle(Color.accentInk)
                    if entry.project.next.trim.isEmpty, let origin = entry.current?.actionSource, readings.count > 1 {
                        Text(origin.label + (origin.modified.map { " · " + ClockText.stamp($0,"M/d HH:mm") } ?? ""))
                            .font(.system(size:12)).foregroundStyle(Color.quiet)
                    }
                    Text(entry.next).font(.system(size:16,weight:.medium)).lineSpacing(5).fixedSize(horizontal:false,vertical:true)
                        .textSelection(.enabled)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(17)
                    .background(Color.selectedRow,in:RoundedRectangle(cornerRadius:13))
                    .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Color.accentInk.opacity(0.16)))
            }
            if !meta.isEmpty {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:117),spacing:16,alignment:.topLeading)],alignment:.leading,spacing:12) {
                    ForEach(Array(meta.prefix(6).enumerated()),id:\.offset) { _,f in
                        VStack(alignment:.leading,spacing:5) {
                            Text(f.key).font(.system(size:12)).foregroundStyle(Color.quiet)
                            Text(f.value).font(.system(size:15,weight:.semibold)).lineLimit(2)
                                .help(f.value).textSelection(.enabled)
                        }.frame(maxWidth:.infinity,alignment:.topLeading)
                    }
                }
            }
            if !entry.project.note.trim.isEmpty {
                VStack(alignment:.leading,spacing:9) {
                    LabelHeader(name:"我的备注")
                    Text(entry.project.note).lineSpacing(5).font(.system(size:14)).textSelection(.enabled)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            if readings.isEmpty {
                VStack(alignment:.leading,spacing:11) {
                    LabelHeader(name:"关联资料")
                    Text("关联进度记录或交付文件，下次刷新即可对照变化。").foregroundStyle(Color.quiet)
                    if !store.demo { Button("添加资料…") { store.panel = .project(entry.project) }.buttonStyle(SmallControl()) }
                }
            } else {
                VStack(alignment:.leading,spacing:10) {
                    LabelHeader(name:"关联资料",value:"\(readings.count) 份")
                    ForEach(readings) { r in DocumentBlock(store:store,reading:r) }
                }
            }
            Text(store.demo ? "这是虚构示例。退出后不会保留任何示例更改。" : "来自本机文件，时间按北京时区显示。平台状态以原站为准。")
                .font(.system(size:12)).foregroundStyle(Color.quiet).lineSpacing(3)
        }
    }
}

struct DocumentBlock: View {
    @ObservedObject var store: Store
    let reading: Reading
    @LocalState private var expanded = false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:7) {
                Image(systemName:reading.issue == nil ? "doc.text" : "exclamationmark.triangle")
                    .foregroundStyle(reading.issue == nil ? Color.accentInk : .roseInk)
                Text(reading.label).font(.system(size:14,weight:.semibold)).lineLimit(1)
                Spacer(minLength:3)
                if let date = reading.modified {
                    Text(ClockText.stamp(date,"M/d HH:mm")).monospacedDigit().font(.system(size:12)).foregroundStyle(Color.quiet)
                }
                Button { expanded.toggle() } label: {
                    Image(systemName:expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size:12,weight:.medium)).frame(width:22,height:22).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(expanded ? "收起详情" : "展开详情")
            }
            if let issue = reading.issue {
                Text(issue).foregroundStyle(Color.roseInk).textSelection(.enabled)
            } else {
                Text(reading.excerpt).font(.system(size:14)).lineSpacing(5).lineLimit(expanded ? nil : 4)
                    .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
            if expanded {
                if !reading.next.isEmpty {
                    Text("下一步  " + reading.next).font(.system(size:13)).textSelection(.enabled)
                }
                ForEach(Array(reading.facts.enumerated()),id:\.offset) { _,fact in
                    Text(fact.key + "  " + fact.value).textSelection(.enabled)
                }
                if !reading.fingerprint.hasPrefix("meta:") && reading.issue == nil {
                    Text("SHA-256  " + reading.fingerprint).font(.system(size:12,design:.monospaced))
                        .foregroundStyle(Color.quiet).textSelection(.enabled)
                }
                if !reading.path.isEmpty {
                    Text(reading.path).font(.system(size:12)).foregroundStyle(Color.quiet).textSelection(.enabled)
                }
            }
            if !store.demo && reading.issue == nil {
                HStack(spacing:14) {
                    Button { store.open(reading,reveal:false) } label: {
                        Label("查看原件",systemImage:"arrow.up.right.square")
                    }.help("文档直接打开，其他文件在 Finder 中定位")
                    Button { store.open(reading,reveal:true) } label: { Label("定位",systemImage:"folder") }
                    Spacer()
                }.font(.system(size:12,weight:.medium)).buttonStyle(.plain).foregroundStyle(Color.accentInk)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(15).background(Color.paper,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.edge))
    }
}

struct Changes: View {
    let entry: Entry
    var body: some View {
        let latest = entry.current
        let previous = entry.trail.records.dropFirst().first
        let base = entry.trail.unread ? entry.trail.seen ?? previous : previous
        VStack(alignment:.leading,spacing:14) {
            if let base, let latest {
                Text((entry.trail.unread && entry.trail.seen != nil ? "与上次已读对照  " : "与上一次记录对照  ") + ClockText.stamp(base.at))
                    .font(.system(size:13)).foregroundStyle(Color.quiet)
                let differences = latest.changes(since:base)
                if differences.isEmpty { Text("没有可见差异。") }
                ForEach(Array(differences.enumerated()),id:\.offset) { _,change in
                    VStack(alignment:.leading,spacing:9) {
                        Text(change.title).font(.system(size:13,weight:.medium))
                        Text("−  " + change.before).foregroundStyle(Color.roseInk)
                        Text("+  " + change.after).foregroundStyle(Color.accentInk)
                    }.textSelection(.enabled).lineSpacing(4).frame(maxWidth:.infinity,alignment:.leading)
                        .padding(15).background(Color.paper,in:RoundedRectangle(cornerRadius:10))
                }
            } else {
                LabelHeader(name:latest == nil ? "尚未关联资料" : "这是第一份记录")
                Text("下次刷新发现变化时，这里会列出更新前后的摘要、字段与资料位置。")
                    .foregroundStyle(Color.quiet).lineSpacing(5)
            }
        }
    }
}

struct History: View {
    let entry: Entry
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            LabelHeader(name:"资料快照",value:"最多保留 12 次变更")
            if entry.trail.records.isEmpty { Text("暂无记录").foregroundStyle(Color.quiet) }
            ForEach(entry.trail.records) { record in
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        Image(systemName:"clock").foregroundStyle(Color.accentInk)
                        Text(ClockText.stamp(record.at)).font(.headline.monospacedDigit())
                        if record.id == entry.trail.seen?.id { Tag(text:"上次已读",color:.accentInk) }
                    }
                    ForEach(record.readings) { r in
                        Text(r.label + "　" + r.excerpt).lineSpacing(4).textSelection(.enabled)
                        if !r.summary.isEmpty && !r.facts.isEmpty {
                            Text(r.facts.map { $0.key + " " + $0.value }.joined(separator:" · "))
                                .foregroundStyle(Color.accentInk).lineSpacing(4).textSelection(.enabled)
                        }
                        if !r.next.isEmpty { Text("下一步　" + r.next).foregroundStyle(Color.quiet).textSelection(.enabled) }
                    }
                    Rule()
                }
            }
        }
    }
}
