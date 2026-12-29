import SwiftUI
import RelayCore

private extension GitHubKind {
    var icon:String {
        switch self {
        case .issue:"circle.circle"
        case .pull:"arrow.triangle.pull"
        case .discussion:"bubble.left.and.bubble.right"
        case .branch:"point.3.connected.trianglepath.dotted"
        }
    }
    var tint:Color {
        switch self {
        case .issue:.accentInk
        case .pull:.plumInk
        case .discussion:.blueInk
        case .branch:.quiet
        }
    }
}

private struct UnreadBadge:View {
    let total:Int
    var body:some View {
        if total > 0 {
            Text(String(total)).font(.system(size:11,weight:.bold)).monospacedDigit()
                .foregroundStyle(.white).padding(.horizontal,6).frame(minWidth:20,minHeight:19)
                .background(Color.accentFill,in:Capsule()).accessibilityLabel("\(total) 条未读")
        }
    }
}

struct GitHubRail:View {
    @ObservedObject var hub:GitHubCenter
    var body:some View {
        Button {hub.show()} label:{
            HStack(spacing:10) {
                Image(systemName:"tray.2").font(.system(size:14,weight:.medium)).frame(width:18)
                Text("GitHub").font(.system(size:14,weight:hub.showing ? .semibold : .regular))
                Spacer(minLength:0)
                if hub.failure != nil {
                    Image(systemName:"exclamationmark.triangle").foregroundStyle(Color.amberInk).accessibilityLabel("核对异常")
                } else if !hub.config.enabled && !hub.config.repository.isEmpty {
                    Image(systemName:"pause.circle").foregroundStyle(Color.quiet).accessibilityLabel("已暂停")
                }
                UnreadBadge(total:hub.inbox.unread.count)
            }.padding(.horizontal,11).frame(height:37).contentShape(Rectangle())
                .background(hub.showing ? Color.accentTint : .clear,in:RoundedRectangle(cornerRadius:9))
                .foregroundStyle(hub.showing ? Color.accentInk : .ink)
        }.buttonStyle(.plain).help("GitHub 收件箱  ⇧⌘G")
            .accessibilityLabel("GitHub 收件箱，\(hub.inbox.unread.count) 条未读")
    }
}

struct GitHubList:View {
    @ObservedObject var hub:GitHubCenter
    @Binding var hideRail:Bool
    let settings:()->Void
    @FocusState private var focus:Bool

    var body:some View {
        let list=hub.items
        let current=hub.current?.id
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:3) {
                GlyphButton(icon:"sidebar.left",help:"切换侧边栏") {hideRail.toggle()}
                Group {
                    if hub.busy {
                        ProgressView().controlSize(.small).accessibilityLabel("正在核对 GitHub")
                    } else if hub.failure != nil {
                        Tag(text:"核对异常",color:.roseInk)
                    } else if !hub.active {
                        Tag(text:hub.config.repository.isEmpty ? "未连接" : "已暂停",color:.amberInk)
                    } else if let time=hub.timing.lastSuccess {
                        Text(ClockText.stamp(time,"HH:mm:ss") + " 核对").font(.system(size:12))
                            .foregroundStyle(Color.quiet).monospacedDigit()
                    } else {Text("等待核对").font(.caption).foregroundStyle(Color.quiet)}
                }.lineLimit(1)
                Spacer(minLength:1)
                if hub.config.validationError == nil {
                    GlyphButton(icon:hub.config.enabled ? "pause" : "play",help:hub.config.enabled ? "暂停核对" : "继续核对") {hub.togglePause()}
                        .disabled(hub.readOnly)
                    GlyphButton(icon:"arrow.clockwise",help:"核对 GitHub  ⌘R") {hub.refresh()}.disabled(hub.busy || !hub.active)
                }
                GlyphButton(icon:"gearshape",help:"GitHub 设置",action:settings)
            }.padding(.leading,hideRail ? 78 : 11).padding(.trailing,13).frame(height:55)
            HStack(alignment:.firstTextBaseline,spacing:9) {
                Text("GitHub 收件箱").font(.system(size:22,weight:.bold)).lineLimit(1)
                Text(String(list.count)).font(.system(size:15,weight:.medium)).foregroundStyle(Color.quiet)
                Spacer(minLength:0)
                if !hub.inbox.unread.isEmpty {
                    Button("全部已读") {hub.markRead()}.buttonStyle(.plain).foregroundStyle(Color.accentInk)
                        .font(.system(size:12,weight:.medium)).disabled(hub.readOnly).help("仅在交接台中标记全部已读")
                }
            }.padding(.horizontal,17)
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.quiet)
                TextField("搜索标题、作者、留言或编号",text:$hub.query)
                    .textFieldStyle(.plain).focused($focus)
                    .onChange(of:hub.focus) {_,_ in focus=true}
                    .onSubmit {hub.selected=list.first?.id;focus=false}
                    .onExitCommand {hub.query="";focus=false}
                if !hub.query.isEmpty {
                    Button {hub.query=""} label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).accessibilityLabel("清空搜索")
                } else {Text("⌘F").font(.system(size:12)).foregroundStyle(Color.quiet)}
            }.font(.system(size:13)).padding(.horizontal,11).frame(height:35)
                .background(Color.canvas,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(focus ? Color.accentInk : .edge))
                .padding(.horizontal,17).padding(.top,13)
            Picker("筛选",selection:$hub.scope) {
                ForEach(GitHubScope.allCases,id:\.self) { scope in Text(scope.rawValue).tag(scope) }
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal,15).padding(.vertical,12)
            Rule()
            if let problem=hub.failure {
                Text(problem.localizedDescription).font(.system(size:12)).lineSpacing(3).foregroundStyle(Color.roseInk)
                    .fixedSize(horizontal:false,vertical:true).padding(13)
            }
            ScrollViewReader {proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        if list.isEmpty {
                            Text(hub.busy ? "正在载入动态…" : (hub.scope == .unread ? "没有未读动态" : "暂无匹配的条目"))
                                .foregroundStyle(Color.quiet).frame(maxWidth:.infinity).padding(.top,50)
                        }
                        ForEach(list) { entry in
                            GitHubRow(item:entry,selected:current == entry.id,unread:hub.inbox.unreadCount(entry)) {
                                hub.selected=entry.id;focus=false
                            }.id(entry.id)
                        }
                        if hub.inbox.partial {
                            Text("活动较多，仅列出最近记录。可在 GitHub 查看完整历史。")
                                .font(.caption).foregroundStyle(Color.quiet).padding(16)
                        }
                    }
                }.onChange(of:current) {_,id in if let id {proxy.scrollTo(id)}}
            }
            Rule()
            Button(action:settings) {
                HStack(spacing:7) {
                    Image(systemName:hub.active ? (hub.config.alerts ? "bell" : "bell.slash") : "gearshape")
                    Text(footer).lineLimit(1)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.caption)
                }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.quiet).frame(height:43)
                    .padding(.horizontal,17).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.background(Color.paper)
    }

    private var footer:String {
        if !hub.active {return hub.config.repository.isEmpty ? "连接公开仓库" : "设置与连接状态"}
        if !hub.warning.isEmpty {return "系统提醒未送出，查看设置"}
        if hub.config.alerts && hub.access == .unknown {return "请在系统提示中允许通知"}
        if hub.config.alerts && hub.access == .blocked {return "请在 macOS 中允许通知"}
        let mode=hub.config.alerts ? hub.access.rawValue : "仅记录未读"
        if let time=hub.timing.nextCheck {return mode+" · 下次 "+ClockText.stamp(time,"HH:mm:ss")}
        return mode+" · 间隔至少 \(hub.timing.serverInterval) 秒"
    }
}

private struct GitHubRow:View {
    let item:GitHubThread
    let selected:Bool
    let unread:Int
    let select:()->Void
    var body:some View {
        Button(action:select) {
            VStack(alignment:.leading,spacing:7) {
                HStack(spacing:6) {
                    Image(systemName:item.kind.icon)
                    Text(item.tag).fontWeight(.semibold)
                    if !item.assignees.isEmpty {
                        Text("@"+item.assignees[0]).lineLimit(1).foregroundStyle(Color.quiet)
                    }
                    Spacer(minLength:1)
                    UnreadBadge(total:unread)
                    Text(ClockText.stamp(item.modified,"MM/dd HH:mm")).monospacedDigit()
                        .foregroundStyle(Color.quiet).fixedSize()
                }.font(.system(size:12)).foregroundStyle(item.kind.tint)
                Text(verbatim:item.title).font(.system(size:14,weight:.semibold))
                    .lineLimit(2).multilineTextAlignment(.leading).lineSpacing(2)
                if let event=item.events.first {
                    Text(verbatim:event.summary).font(.system(size:12)).foregroundStyle(Color.quiet).lineLimit(1)
                }
            }.padding(.horizontal,17).padding(.vertical,14).frame(maxWidth:.infinity,alignment:.leading)
                .background(selected ? Color.selectedRow : Color.paper)
                .overlay(alignment:.leading) {
                    if selected {Rectangle().fill(Color.accentFill).frame(width:3)}
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        Rule().padding(.horizontal,17)
    }
}
