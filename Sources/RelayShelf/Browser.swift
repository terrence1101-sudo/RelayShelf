import SwiftUI
import RelayCore

struct Desk: View {
    @ObservedObject var store: Store
    @ObservedObject var hub: GitHubCenter
    private var inGitHub:Bool { hub.showing && (!store.demo || hub.previewing) }
    @LocalState private var hideRail = false
    @LocalState private var targeted = false
    var body: some View {
        GeometryReader { g in
            HStack(spacing:0) {
                if !hideRail {
                    Sidebar(store:store,hub:hub).frame(width: g.size.width < 1150 ? 180 : 204)
                    Divider()
                }
                if inGitHub {
                    GitHubList(hub:hub,hideRail:$hideRail) {store.panel = .github}
                        .frame(width:max(316,min(388,g.size.width * 0.30)))
                    Divider()
                    GitHubInfo(hub:hub,settings:{store.panel = .github}) {target in
                        store.panel = .compose(target)
                    }
                } else {
                    Inbox(store:store,hideRail:$hideRail)
                        .frame(width:max(304,min(388,g.size.width * 0.30)))
                    Divider()
                    if let entry = store.current {
                        Inspector(store:store,entry:entry).id(entry.id)
                    } else {
                        Blank(store:store)
                    }
                }
            }
            .overlay {
                if targeted { RoundedRectangle(cornerRadius:12).strokeBorder(Color.accentInk,lineWidth:4).allowsHitTesting(false) }
            }
        }
        .frame(minWidth:990,minHeight:646)
        .background(Color.paper)
        .foregroundStyle(Color.ink)
        .tint(Color.accentFill)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !inGitHub && !files.isEmpty && !store.demo && store.panel == nil && !store.readOnly else { return false }
            store.add(files:files)
            return true
        } isTargeted: { targeted = $0 && !store.demo && !inGitHub }
        .overlay(alignment:.bottom) {
            if !store.message.isEmpty {
                Text(store.message).font(.system(size:13,weight:.medium)).padding(.horizontal,18).padding(.vertical,11)
                    .background(Color.ink,in:Capsule()).foregroundStyle(Color.paper).shadow(radius:6,y:2)
                    .padding(.bottom,23).allowsHitTesting(false)
            }
        }
        .overlay(alignment:.top) {
            if !hub.banner.isEmpty && !store.demo {
                Button {hub.visitBanner()} label: {
                    HStack(spacing:10) {
                        Image(systemName:"bell.badge")
                        Text(verbatim:hub.banner).font(.system(size:13,weight:.medium)).lineLimit(2)
                    }.padding(.horizontal,15).padding(.vertical,11)
                        .background(Color.ink,in:RoundedRectangle(cornerRadius:12))
                        .foregroundStyle(Color.paper).shadow(radius:5,y:2)
                }.buttonStyle(.plain).frame(maxWidth:540).padding(.top,12)
            }
        }
        .sheet(item:$store.panel) { panel in
            switch panel {
            case .project(let p): ProjectForm(store:store,project:p)
            case .guide: Guide()
            case .github: GitHubSettings(hub:hub)
            case .compose(let target): GitHubCompose(hub:hub,target:target)
            case .share(let e): Handoff(store:store,entry:e)
            case .brief(let list, let at): Handoff(store:store,entry:nil,brief:Briefing.make(entries:list,refreshed:at))
            case .remove(let p): RemovePanel(store:store,project:p)
            }
        }
        .alert("请检查工作区",isPresented:Binding(get:{ store.failure != nil && store.panel == nil },set:{ if !$0 { store.failure = nil } })) {
            if store.readOnly {
                Button("重新载入") { store.load() }
                Button("在 Finder 中查看") { store.showData() }
            }
            Button("关闭",role:.cancel) { store.failure = nil }
        } message: { Text(store.failure ?? "") }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in store.activate(); hub.checkPermission() }
    }
}

struct Sidebar: View {
    @ObservedObject var store: Store
    @ObservedObject var hub: GitHubCenter
    private func row(_ scope: Scope, _ icon: String, entries: [Entry]) -> some View {
        let selected = !hub.showing && store.scope == scope
        let count = entries.filter { $0.matches(scope) }.count
        return Button { hub.showing=false; store.filter(scope) } label: {
            HStack(spacing:10) {
                Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:18)
                Text(scope.name).font(.system(size:14,weight:selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength:1)
                if count != 0 {
                    Text(String(count)).monospacedDigit().font(.system(size:12,weight:.medium))
                        .foregroundStyle(selected ? Color.accentInk : .quiet)
                }
            }.padding(.horizontal,11).frame(height:37).contentShape(Rectangle())
                .background(selected ? Color.accentTint : .clear,in:RoundedRectangle(cornerRadius:9))
                .foregroundStyle(selected ? Color.accentInk : .ink)
        }.buttonStyle(.plain).help(scope.name).accessibilityLabel("\(scope.name)，\(count) 项")
    }
    var body: some View {
        let entries = store.entries
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Emblem(size:36)
                VStack(alignment:.leading,spacing:2) {
                    Text("交接台").font(.system(size:19,weight:.bold))
                    Text("RelayShelf").font(.system(size:12,weight:.medium)).foregroundStyle(Color.quiet)
                }
            }.padding(.leading,11).padding(.top,47).padding(.bottom,26)
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    row(.all,"square.grid.2x2",entries:entries)
                    row(.unread,"tray",entries:entries)
                    row(.decision,"hand.raised",entries:entries)
                    row(.due,"calendar",entries:entries)
                    row(.starred,"star",entries:entries)
                    row(.issue,"exclamationmark.circle",entries:entries)
                    row(.archived,"archivebox",entries:entries)
                    if !store.demo || hub.previewing {
                        GitHubRail(hub:hub)
                    }
                    if !store.groups.isEmpty {
                        Rule().padding(.horizontal,10).padding(.vertical,15)
                        Text("工作组").font(.system(size:12,weight:.semibold)).foregroundStyle(Color.quiet)
                            .padding(.leading,11).padding(.bottom,4)
                        ForEach(store.groups,id:\.self) { name in
                            row(.group(name),"folder",entries:entries)
                        }
                    }
                }
            }
            Rule().padding(.bottom,10)
            HStack {
                Button {
                    hub.showing=false
                    if store.demo { store.load() } else { store.startDemo() }
                } label: {
                    Label(store.demo ? "回到我的工作区" : "试用示例",systemImage:store.demo ? "arrow.uturn.left" : "sparkles.rectangle.stack")
                        .font(.system(size:12,weight:.medium)).lineLimit(1).frame(height:32)
                }.buttonStyle(.plain).disabled(store.readOnly)
                Spacer(minLength:0)
                GlyphButton(icon:"questionmark.circle",help:"使用说明") { store.panel = .guide }
            }.padding(.horizontal,6).padding(.bottom,14)
        }.padding(.horizontal,12).background(Color.rail)
    }
}

struct Inbox: View {
    @ObservedObject var store: Store
    @Binding var hideRail: Bool
    @FocusState private var focus: Bool
    var body: some View {
        let list = store.visible
        let current = store.current?.id
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6) {
                GlyphButton(icon:"sidebar.left",help:"切换侧边栏") { hideRail.toggle() }
                if store.demo { Tag(text:"示例 · 不保存",color:.amberInk) }
                else if store.readOnly { Tag(text:"只读",color:.roseInk) }
                else if store.busy { ProgressView().controlSize(.small) }
                else if let time = store.refreshed {
                    Text(ClockText.stamp(time,"HH:mm") + " 刷新").font(.system(size:12)).foregroundStyle(Color.quiet)
                }
                Spacer(minLength:3)
                if !store.demo {
                    GlyphButton(icon:"arrow.clockwise",help:"刷新资料  ⌘R") {
                        if store.readOnly { store.load() } else { store.refresh(manual:true) }
                    }.disabled(store.busy)
                }
                Button { store.add() } label: {
                    Image(systemName:"plus").font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
                        .frame(width:30,height:30).background(Color.accentFill,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).accessibilityLabel("新建项目").help("新建项目  ⌘N").disabled(store.readOnly || store.demo)
            }.padding(.leading,hideRail ? 78 : 11).padding(.trailing,17).frame(height:55)
            HStack(alignment:.firstTextBaseline,spacing:9) {
                Text(store.scope.name).font(.system(size:23,weight:.bold)).lineLimit(1)
                Text(String(list.count)).foregroundStyle(Color.quiet).font(.system(size:15,weight:.medium))
                Spacer(minLength:0)
                Button { store.panel = .brief(list,store.refreshed) } label: {
                    Label("简报",systemImage:"doc.plaintext").font(.system(size:13,weight:.medium)).fixedSize()
                }.buttonStyle(.plain).foregroundStyle(Color.accentInk)
                    .disabled(list.isEmpty).help("汇总当前列表，预览后复制  ⇧⌘B")
            }.padding(.horizontal,20).padding(.top,6)
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.quiet)
                TextField("搜索项目、版本或跟进人",text:$store.query)
                    .textFieldStyle(.plain).font(.system(size:13)).focused($focus)
                    .onChange(of:store.searchFocus) { _,_ in focus = true }
                    .onSubmit { store.select(list.first?.id); focus = false }
                    .onExitCommand { store.query = ""; focus = false }
                if !store.query.isEmpty {
                    Button { store.query = "" } label: { Image(systemName:"xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("清空搜索")
                } else {
                    Text("⌘F").font(.system(size:12)).foregroundStyle(Color.quiet)
                }
            }.padding(.horizontal,11).frame(height:35)
                .background(Color.canvas,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(focus ? Color.accentInk : .edge))
                .padding(.horizontal,17).padding(.top,13).padding(.bottom,14)
            Rule()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        if list.isEmpty {
                            Text(store.query.isEmpty ? "这里暂时没有项目" : "没有匹配的项目")
                                .foregroundStyle(Color.quiet).frame(maxWidth:.infinity).padding(.top,55)
                            if !store.query.isEmpty {
                                Button("清空搜索") { store.query = "" }.frame(maxWidth:.infinity)
                            }
                        }
                        ForEach(list) { item in
                            Button { store.select(item.id); focus = false } label: {
                                ProjectRow(item:item,selected:current == item.id)
                            }.buttonStyle(.plain).id(item.id)
                                .contextMenu {
                                    Button(item.project.starred ? "取消星标" : "加星标") { store.update(item.id) { $0.starred.toggle() } }
                                    Button("编辑项目") { store.panel = .project(item.project) }.disabled(store.demo)
                                    Button(item.project.archived ? "恢复跟进" : "移到归档") { store.update(item.id) { $0.archived.toggle() } }
                                }.disabled(store.readOnly)
                            Rule().padding(.leading,18)
                        }
                    }
                }
                .onChange(of:current) { _,new in if let new { proxy.scrollTo(new) } }
            }
            if store.scope == .due {
                Text("含逾期未办结项目 · 北京时间").font(.system(size:12)).foregroundStyle(Color.quiet).padding(14)
            }
        }.background(Color.paper)
    }
}

struct ProjectRow: View {
    let item: Entry
    let selected: Bool
    @LocalState private var hover = false
    var body: some View {
        let modified = item.current?.modified ?? item.project.edited
        HStack(alignment:.top,spacing:11) {
            ProjectGlyph(icon:item.project.symbol,size:34)
                .overlay(alignment:.topTrailing) {
                    if item.trail.unread {
                        Circle().fill(Color.accentInk).frame(width:9,height:9)
                            .overlay(Circle().stroke(Color.paper,lineWidth:1.5)).offset(x:2,y:-2)
                            .accessibilityLabel("未读")
                    }
                }
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:5) {
                    Text(item.project.name).font(.system(size:15,weight:.semibold)).lineLimit(1)
                    Spacer(minLength:2)
                    if item.project.starred {
                        Image(systemName:"star.fill").font(.system(size:12)).foregroundStyle(Color.star)
                    }
                }
                Text(item.summary).font(.system(size:13)).foregroundStyle(Color.quiet)
                    .lineLimit(2,reservesSpace:true).lineSpacing(3).multilineTextAlignment(.leading)
                HStack(spacing:5) {
                    if item.issue { Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(Color.roseInk) }
                    Text(item.stage.label).foregroundStyle(item.stage.tone).fontWeight(.medium)
                    Text("· " + item.project.section).foregroundStyle(Color.quiet).lineLimit(1)
                    Spacer(minLength:4)
                    Text(ClockText.stamp(modified,ClockText.calendar.isDateInToday(modified) ? "HH:mm" : "M月d日"))
                        .monospacedDigit().foregroundStyle(Color.quiet)
                }.font(.system(size:12)).padding(.top,2)
            }
        }.padding(.horizontal,17).padding(.vertical,15).frame(maxWidth:.infinity,alignment:.leading)
            .background(selected ? Color.selectedRow : (hover ? Color.canvas : Color.paper))
            .overlay(alignment:.leading) { if selected { Rectangle().fill(Color.accentInk).frame(width:3) } }
            .contentShape(Rectangle()).onHover { hover = $0 }.help(item.project.name)
    }
}

struct Blank: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(spacing:16) {
            Emblem(size:64)
            if store.readOnly {
                Text("本地文件需要核对").font(.title2.bold())
                Button("重新载入") { store.load() }
            } else if store.workspace.projects.isEmpty && !store.demo {
                Text("从一份进度记录开始").font(.title.bold())
                Text("把 Markdown、TXT 或 JSON 拖进来。\n交接台会保存前后变化，原文件保持不动。")
                    .font(.system(size:15)).multilineTextAlignment(.center).lineSpacing(5).foregroundStyle(Color.quiet)
                HStack {
                    Button("看看示例") { store.startDemo() }.buttonStyle(SmallControl())
                    Button("添加项目") { store.add() }.buttonStyle(SmallControl(filled:true))
                }
            } else {
                Text("没有符合条件的项目").font(.title2.bold())
                Button("查看全部项目") { store.filter(.all) }.buttonStyle(SmallControl())
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.canvas)
    }
}
