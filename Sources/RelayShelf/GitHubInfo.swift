import SwiftUI
import RelayCore

struct GitHubInfo:View {
    @ObservedObject var hub:GitHubCenter
    let settings:()->Void
    let compose:(GitHubComposeTarget)->Void

    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            if let entry=hub.current {
                HStack(spacing:9) {
                    Text(verbatim:entry.repository).font(.system(size:13,weight:.medium)).lineLimit(1)
                        .foregroundStyle(Color.quiet).truncationMode(.middle)
                    Spacer(minLength:2)
                    if hub.inbox.unreadCount(entry)>0 {
                        Button("标为已读") {hub.markRead(entry)}.buttonStyle(SmallControl(compact:true))
                            .help("仅将这条记录在交接台中标为已读").disabled(hub.readOnly)
                    }
                    Button { hub.open(entry.url) } label:{
                        Label("打开原帖",systemImage:"arrow.up.right").fixedSize()
                    }.buttonStyle(SmallControl(filled:true,compact:true))
                }.padding(.horizontal,24).frame(height:55)
                Rule()
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        HStack(spacing:9) {
                            Tag(text:entry.tag,color:.accentInk)
                            Tag(text:entry.status,color:entry.status=="已关闭" ? .quiet : .plumInk)
                            Spacer(minLength:0)
                            if entry.repository.lowercased() != hub.config.repository.lowercased() {
                                Tag(text:"额外跟进",color:.blueInk)
                            }
                        }
                        Text(verbatim:entry.title).font(.system(size:23,weight:.bold)).lineSpacing(4)
                            .fixedSize(horizontal:false,vertical:true).padding(.top,13)
                            .textSelection(.enabled)
                        if entry.kind == .issue || entry.kind == .pull {
                            HStack(alignment:.top,spacing:6) {
                                Image(systemName:"person.crop.circle").accessibilityHidden(true)
                                Text(entry.assignees.isEmpty ? "尚未指派负责人" : "负责人　" + entry.assignees.map{"@"+$0}.joined(separator:"、"))
                            }.font(.system(size:13)).foregroundStyle(Color.quiet).padding(.top,13)
                        }
                        if entry.kind != .branch {
                            HStack(spacing:9) {
                                Button {compose(.init(thread:entry,mode:.reply))} label:{
                                    Label("写回复",systemImage:"arrowshape.turn.up.left")
                                }.buttonStyle(SmallControl(filled:true,compact:true)).help("回复当前条目  ⇧⌘R")
                                if entry.openIssue {
                                    Button {compose(.init(thread:entry,mode:.assign))} label:{
                                        Label("指派任务",systemImage:"person.badge.plus")
                                    }.buttonStyle(SmallControl(compact:true)).help("添加负责人  ⇧⌘A")
                                }
                                if !hub.active {Text("恢复核对后可操作").font(.caption).foregroundStyle(Color.quiet)}
                            }.padding(.top,14).disabled(!hub.canPost)
                        }
                        Rule().padding(.vertical,18)
                        LabelHeader(name:"动态",value:"\(entry.events.count) 条 · 最近在前")
                        ForEach(entry.events) {event in
                            ActivityRow(event:event,unread:hub.inbox.unread.contains(event.id),
                                        mine:!event.actor.isEmpty && event.actor.lowercased()==hub.inbox.viewer.lowercased(),
                                        open:{hub.open(event.url)},
                                        reply:event.acceptsReply ? {compose(.init(thread:entry,mode:.reply,event:event))} : nil,
                                        assign:canAssign(event,in:entry) ? {compose(.init(thread:entry,mode:.assign,event:event))} : nil,
                                        enabled:hub.canPost)
                        }
                        Text(entry.kind == .branch ? "点击提交右侧的箭头在 GitHub 查看代码。" : "在留言下点「回复」可直接回应。右侧箭头打开 GitHub 原文。")
                            .font(.system(size:12)).foregroundStyle(Color.quiet).padding(.vertical,20)
                    }.padding(.horizontal,26).padding(.top,25).frame(maxWidth:.infinity,alignment:.leading)
                }.id(entry.id)
            } else {
                Spacer()
                VStack(spacing:14) {
                    Image(systemName:hub.busy ? "arrow.triangle.2.circlepath" : "tray.2")
                        .font(.system(size:35,weight:.regular)).foregroundStyle(Color.accentInk)
                    Text(emptyTitle).font(.system(size:22,weight:.bold))
                    Text(emptySubtitle).font(.system(size:14)).multilineTextAlignment(.center)
                        .foregroundStyle(Color.quiet).lineSpacing(4).frame(maxWidth:344)
                    if hub.failure != nil || hub.config.repository.isEmpty || !hub.config.enabled {
                        Button(hub.config.repository.isEmpty ? "连接 GitHub" : "查看设置",action:settings)
                            .buttonStyle(SmallControl(filled:true)).padding(.top,6)
                    } else if hub.scope != .all || !hub.query.isEmpty {
                        Button("显示全部动态") {hub.show()}.buttonStyle(SmallControl())
                    }
                }.frame(maxWidth:.infinity).padding(25)
                Spacer()
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.canvas)
    }

    private func canAssign(_ event:GitHubEvent,in entry:GitHubThread)->Bool {
        guard event.canNominate,entry.repository.lowercased()==hub.config.repository.lowercased(),
              event.actor.lowercased() != hub.inbox.viewer.lowercased() else {return false}
        if entry.kind == .discussion {return hub.inbox.threads.contains(where:{$0.openIssue})}
        return entry.openIssue && !entry.containsLogin(event.actor)
    }

    private var emptyTitle:String {
        if hub.failure != nil {return "暂时无法核对"}
        if hub.config.repository.isEmpty {return "把 GitHub 动态带到交接台"}
        if !hub.config.enabled {return "已暂停核对"}
        if hub.busy {return "正在读取 GitHub"}
        return hub.scope == .unread ? "未读已清空" : "这里暂时没有动态"
    }
    private var emptySubtitle:String {
        if let failure=hub.failure {return failure.localizedDescription}
        if hub.config.repository.isEmpty {return "跟进公开任务、认领、留言和代码修改。使用本机已登录的 GitHub CLI，只在窗口打开时核对。"}
        if !hub.config.enabled {return "恢复核对后将检查离线期间的最新变化。"}
        if !hub.query.isEmpty {return "可以尝试搜索任务编号、作者名或其他关键词。"}
        return hub.inbox.baseline == nil ? "首次连接仅载入记录，历史动态不会逐条提醒。" : "收到新的认领、留言或修改时，动态会显示在这里。"
    }
}

private struct ActivityRow:View {
    let event:GitHubEvent
    let unread:Bool
    let mine:Bool
    let open:()->Void
    let reply:(()->Void)?
    let assign:(()->Void)?
    let enabled:Bool

    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:7) {
                if unread {
                    Circle().fill(Color.accentFill).frame(width:8,height:8).accessibilityLabel("未读")
                }
                Text(verbatim:event.actor.isEmpty ? "GitHub" : "@"+event.actor)
                    .font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                if mine {Text("我").foregroundStyle(Color.quiet).font(.caption)}
                Tag(text:event.action.label,color:tint).fixedSize()
                Spacer(minLength:0)
                Text(ClockText.stamp(event.date,"MM/dd HH:mm")).monospacedDigit()
                    .font(.system(size:12)).foregroundStyle(Color.quiet).fixedSize()
                    .help(ClockText.stamp(event.date,"yyyy-MM-dd HH:mm:ss"))
                GlyphButton(icon:"arrow.up.right",help:"在 GitHub 查看此条动态",action:open)
            }
            if !event.text.isEmpty {
                Text(verbatim:event.text).font(.system(size:14)).lineSpacing(4).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true)
            }
            if event.action == .volunteer {
                Label("根据留言识别的意向，正式指派以上方负责人为准。",systemImage:"info.circle")
                    .font(.system(size:12)).foregroundStyle(Color.amberInk).padding(.top,3)
            }
            if reply != nil || assign != nil {
                HStack(spacing:17) {
                    if let reply {
                        Button(action:reply) {
                            Label("回复",systemImage:"arrowshape.turn.up.left")
                        }.accessibilityLabel("回复 \(event.actor)")
                    }
                    if let assign {
                        Button(action:assign) {
                            Label("指派给 @"+event.actor,systemImage:"person.badge.plus").lineLimit(1)
                        }.accessibilityLabel("指派任务给 \(event.actor)")
                    }
                }.font(.system(size:12,weight:.medium)).buttonStyle(.plain)
                    .foregroundStyle(Color.accentInk).padding(.top,5).disabled(!enabled)
            }
        }.padding(.vertical,13)
        Rule()
    }

    private var tint:Color {
        switch event.action {
        case .volunteer,.unassigned:.amberInk
        case .assigned,.merged,.opened,.reopened:.accentInk
        case .proposed,.review,.committed:.plumInk
        case .closed:.quiet
        default:.blueInk
        }
    }
}

struct GitHubSettings:View {
    @ObservedObject var hub:GitHubCenter
    @Environment(\.dismiss) private var dismiss
    @LocalState private var draft=GitHubConfig()

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("GitHub 设置").font(.system(size:21,weight:.bold))
                Spacer()
                if !hub.inbox.viewer.isEmpty {Tag(text:"@"+hub.inbox.viewer,color:.accentInk)}
            }
            Text("使用本机 GitHub CLI 登录。自动核对仅读取公开动态，回复和指派需逐次确认。项目文件不会自动上传。")
                .foregroundStyle(Color.quiet).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            VStack(alignment:.leading,spacing:7) {
                Text("公开仓库").fontWeight(.semibold)
                TextField("所有者/仓库名，或粘贴仓库网址",text:$draft.repository)
                Text("额外跟进一个其他仓库的修改请求（选填）").fontWeight(.semibold).padding(.top,6)
                TextField("https://github.com/owner/repo/pull/123",text:$draft.linkedPull)
            }.textFieldStyle(.roundedBorder).controlSize(.large)
            if let issue=draft.normalized.validationError,!draft.repository.isEmpty {
                Text(issue).font(.caption).foregroundStyle(Color.roseInk)
            } else if !hub.config.repository.isEmpty && draft.normalized.key != hub.config.key {
                Text("更换跟进范围会重新载入记录，清除原范围在交接台的未读标记。")
                    .font(.caption).foregroundStyle(Color.amberInk)
            }
            Toggle("窗口打开时自动核对，关闭即停",isOn:$draft.enabled)
            Toggle("提醒我其他人的新动态",isOn:$draft.alerts)
                .help("包括任务认领、评论、讨论、修改请求和代码提交。自己的操作只进入列表。")
            VStack(alignment:.leading,spacing:8) {
                Text("首次载入不弹窗。每次核对至少间隔 \(hub.timing.serverInterval) 秒，遇到限流或连接失败会延后。")
                    .fixedSize(horizontal:false,vertical:true)
                if let when=hub.timing.lastSuccess {
                    Text("上次成功　"+ClockText.stamp(when,"yyyy/MM/dd HH:mm:ss")+"　·　北京时间")
                }
                if let message=hub.failure?.localizedDescription {Text(message).foregroundStyle(Color.roseInk)}
                if !hub.warning.isEmpty {Text(hub.warning).foregroundStyle(Color.amberInk)}
                if hub.active && hub.config.alerts {
                    HStack {
                        Text(hub.access.rawValue)
                        Spacer()
                        Button("试发本地提醒") {hub.testAlert()}.buttonStyle(SmallControl(compact:true))
                        Button("系统通知设置") {
                            if let url=URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=io.github.relayshelf.mac") {
                                NSWorkspace.shared.open(url)
                            }
                        }.buttonStyle(SmallControl(compact:true))
                    }
                }
            }.font(.system(size:12)).foregroundStyle(Color.quiet).padding(14)
                .frame(maxWidth:.infinity,alignment:.leading).background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
            HStack {
                Button("取消") {dismiss()}.buttonStyle(SmallControl()).keyboardShortcut(.cancelAction)
                Spacer()
                Button("保存") { if hub.configure(draft) {dismiss()} }
                    .buttonStyle(SmallControl(filled:true)).keyboardShortcut(.defaultAction)
                    .disabled(hub.readOnly || draft.normalized.validationError != nil)
            }
        }.padding(26).frame(width:540).foregroundStyle(Color.ink).background(Color.paper)
        .onAppear { draft=hub.config; if draft.repository.isEmpty {draft.enabled=true} }
    }
}
