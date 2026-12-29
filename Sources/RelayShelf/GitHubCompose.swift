import SwiftUI
import RelayCore

struct GitHubComposeTarget:Identifiable {
    enum Mode {case reply,assign}
    let id=UUID()
    let thread:GitHubThread
    let mode:Mode
    var event:GitHubEvent? = nil
}

struct GitHubCompose:View {
    @ObservedObject var hub:GitHubCenter
    let target:GitHubComposeTarget
    @Environment(\.dismiss) private var dismiss
    @LocalState private var text=""
    @LocalState private var login=""
    @LocalState private var viewer=""
    @LocalState private var selectedID=""
    @LocalState private var draft:GitHubSubmission?
    @LocalState private var result:GitHubReceipt?
    @LocalState private var error:GitHubWriteError?
    @LocalState private var sending=false
    @LocalState private var discard=false
    @FocusState private var focus:Bool

    private var assigning:Bool {target.mode == .assign}
    private var chooseIssue:Bool {assigning && target.thread.kind == .discussion}
    private var issueList:[GitHubThread] {
        hub.inbox.threads.filter { $0.openIssue && $0.repository.lowercased()==hub.config.repository.lowercased() }
    }
    private var destination:GitHubThread? {
        chooseIssue ? issueList.first(where:{$0.id==selectedID}) : target.thread
    }
    private var sourceEvent:GitHubEvent? {
        if !assigning || target.event != nil {return target.event}
        return target.thread.candidates.first { $0.actor.lowercased()==GitHubSubmission.handle(login).lowercased() }
    }
    private var request:GitHubSubmission? {
        guard let thread=destination else {return nil}
        return GitHubSubmission(config:hub.config,viewer:viewer,thread:thread,source:target.thread,
                                event:sourceEvent,operation:assigning ? .assign(login) : .reply(text))
    }
    private var ready:Bool {
        guard !sending,hub.canPost,let request else {return false}
        if let user=request.assignee,request.thread.containsLogin(user) {return false}
        do {try request.validate();return true} catch {return false}
    }
    private var title:String {
        if result != nil {return assigning ? "指派结果" : "回复结果"}
        if error == .uncertain {return "请先核对 GitHub"}
        if draft != nil {return assigning ? "确认指派" : "预览公开回复"}
        return assigning ? "指派任务" : "写回复"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(title).font(.system(size:21,weight:.bold))
                Spacer()
                if !viewer.isEmpty {Tag(text:"@"+viewer,color:.accentInk)}
            }
            context
            if let result {
                receipt(result)
            } else if let draft {
                confirmation(draft)
            } else if assigning {
                assignment
            } else {
                editor
            }
            if let error {
                Label(error.localizedDescription,systemImage:"exclamationmark.triangle")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(Color.roseInk)
                    .fixedSize(horizontal:false,vertical:true).lineSpacing(3)
            }
            Rule()
            actions
        }.padding(24).frame(width:550).background(Color.paper).foregroundStyle(Color.ink)
            .tint(Color.accentFill)
            .interactiveDismissDisabled(sending || !text.isEmpty)
            .onAppear {
                if viewer.isEmpty {
                    viewer=hub.inbox.viewer
                    if assigning {login=target.event?.actor ?? ""}
                    focus = !assigning || target.event==nil
                }
            }
            .alert("放弃这段回复？",isPresented:$discard) {
                Button("继续编辑",role:.cancel) {}
                Button("放弃回复",role:.destructive) {dismiss()}
            } message:{Text("回复还没有发送，关闭后会丢失草稿。")}
    }

    private var context:some View {
        let item=draft?.thread ?? destination ?? target.thread
        return VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                Tag(text:item.tag,color:.accentInk)
                Text(verbatim:item.repository).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:1)
                GlyphButton(icon:"arrow.up.right",help:"打开 GitHub 原帖") {hub.open(item.url)}
            }
            Text(verbatim:item.title).font(.system(size:15,weight:.semibold)).lineLimit(2)
            if let event=target.event {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(verbatim:"@"+event.actor).fontWeight(.medium).lineLimit(1)
                    Text(verbatim:event.text).lineLimit(2)
                }.foregroundStyle(Color.quiet).font(.system(size:12))
            }
        }.padding(.horizontal,13).padding(.vertical,11)
            .frame(maxWidth:.infinity,alignment:.leading).background(Color.canvas,in:RoundedRectangle(cornerRadius:10))
    }

    private var editor:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("回复内容").fontWeight(.semibold)
                Spacer()
                Text("支持 Markdown").font(.caption).foregroundStyle(Color.quiet)
            }
            TextEditor(text:$text).font(.system(size:14)).lineSpacing(3).focused($focus)
                .scrollContentBackground(.hidden).disableAutocorrection(true)
                .accessibilityLabel("回复内容").padding(8).frame(height:151)
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(focus ? Color.accentInk : Color.edge))
            HStack(alignment:.top,spacing:10) {
                Text((request?.body.utf16.count ?? 0)>65536 ? "回复和引用合计过长，请缩短内容。" : replyHint).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Text("\(text.count) 字").monospacedDigit()
                    .foregroundStyle((request?.body.utf16.count ?? 0)>65536 ? Color.roseInk : .quiet)
            }.font(.system(size:12)).foregroundStyle(Color.quiet)
        }
    }
    private var replyHint:String {
        if target.event?.action == .reviewComment {return "回复发到这条代码审查对话中。"}
        if target.event != nil && target.thread.kind == .discussion {return "回复发到原讨论串中，预览时可核对提及的账号。"}
        if target.event != nil {return "回复公开显示在原帖下，发送前可核对提及和链接。"}
        return "将以当前账号公开留言。请检查内容中是否有私人资料。"
    }

    private var assignment:some View {
        VStack(alignment:.leading,spacing:12) {
            if chooseIssue {
                Picker("分配任务",selection:$selectedID) {
                    Text("选择一项开放任务").tag("")
                    ForEach(issueList) {item in
                        Text(verbatim:"#\(item.number)　"+String(item.title.prefix(34))).tag(item.id)
                    }
                }.pickerStyle(.menu)
            }
            Text("新增负责人").fontWeight(.semibold)
            if let event=target.event {
                HStack {
                    Image(systemName:"person.crop.circle").font(.title2)
                    Text(verbatim:"@"+event.actor).fontWeight(.semibold).textSelection(.enabled)
                    Tag(text:event.action == .volunteer ? "留言认领" : "留言作者",color:.accentInk)
                }.foregroundStyle(Color.accentInk)
            } else {
                HStack {
                    TextField("GitHub 用户名",text:$login).textFieldStyle(.roundedBorder).controlSize(.large)
                        .focused($focus).disableAutocorrection(true)
                    if !target.thread.candidates.isEmpty {
                        Menu("从留言中选择") {
                            ForEach(target.thread.candidates) {event in
                                Button("@"+event.actor+(event.action == .volunteer ? "　认领意向" : "")) {login=event.actor}
                            }
                        }.fixedSize()
                    }
                }
            }
            if let issue=destination {
                Text(issue.assignees.isEmpty ? "暂无负责人" : "已有负责人　"+issue.assignees.map{"@"+$0}.joined(separator:"、"))
                    .font(.system(size:13)).foregroundStyle(Color.quiet).lineLimit(3)
                if issue.containsLogin(GitHubSubmission.handle(login)) {
                    Text("该用户已经是负责人。").foregroundStyle(Color.amberInk)
                } else if !login.isEmpty && !GitHubSubmission.validLogin(GitHubSubmission.handle(login)) {
                    Text("请填写个人用户名，可带一个 @。").foregroundStyle(Color.amberInk)
                }
            }
            Text("只添加所选用户，保留已有负责人。指派后 GitHub 可能通知对方。")
                .font(.system(size:12)).foregroundStyle(Color.quiet).fixedSize(horizontal:false,vertical:true)
        }
    }
    @ViewBuilder private func confirmation(_ plan:GitHubSubmission)->some View {
        if let username=plan.assignee {
            Label("将 #\(plan.thread.number) 指派给 @"+username,systemImage:"person.badge.plus")
                .font(.system(size:17,weight:.semibold)).textSelection(.enabled)
            Text("会在 GitHub 新增这位负责人，保留原有人员。此操作不会另外发布留言。")
                .font(.system(size:13)).foregroundStyle(Color.quiet).fixedSize(horizontal:false,vertical:true)
        } else {
            ScrollView {
                Text(verbatim:plan.body).font(.system(size:14)).lineSpacing(4)
                    .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(12).frame(height:159)
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.edge))
            Label("以上内容会以 @"+plan.viewer+" 的身份公开发送至 GitHub。",systemImage:"globe")
                .font(.system(size:12)).foregroundStyle(Color.amberInk)
        }
    }
    private func receipt(_ response:GitHubReceipt)->some View {
        VStack(alignment:.leading,spacing:10) {
            Label(response.alreadyAssigned ? "对方已是负责人，无需重复指派" : (assigning ? "已在 GitHub 指派" : "已在 GitHub 公开回复"),
                  systemImage:"checkmark.circle.fill")
                .font(.system(size:17,weight:.semibold)).foregroundStyle(Color.accentInk)
            if let people=response.assignees {
                Text(verbatim:people.map{"@"+$0}.joined(separator:"、")).lineLimit(4)
            } else if let event=response.event {
                Text(verbatim:event.text).lineLimit(4).textSelection(.enabled)
            }
            if hub.readOnly {Text("GitHub 已确认。本机缓存更新失败，请重新打开应用核对。").foregroundStyle(Color.amberInk)}
        }.padding(.vertical,6)
    }
    @ViewBuilder private var actions:some View {
        HStack(spacing:10) {
            if let result {
                Button("查看 GitHub 原文") {hub.open(result.url)}.buttonStyle(SmallControl())
                Spacer()
                Button("完成") {dismiss()}.buttonStyle(SmallControl(filled:true)).keyboardShortcut(.defaultAction)
            } else if sending {
                ProgressView().controlSize(.small)
                Text("正在核对并提交…").foregroundStyle(Color.quiet)
                Spacer()
            } else if error == .uncertain {
                Button("关闭") {dismiss()}.buttonStyle(SmallControl())
                Spacer()
                Button("打开原帖核对") {hub.open(draft?.thread.url ?? target.thread.url)}.buttonStyle(SmallControl(filled:true))
            } else if let draft {
                // Keep the public action away from the previous step's button, even on a double-click.
                Button(assigning ? "确认指派" : "确认公开发送") {send(draft)}
                    .buttonStyle(SmallControl(filled:true)).disabled(!hub.canPost || hub.previewing)
                Spacer()
                Button("返回编辑") {self.draft=nil;error=nil;focus=true}
                    .buttonStyle(SmallControl()).keyboardShortcut(.cancelAction)
            } else {
                Button("取消") {if !text.isEmpty {discard=true} else {dismiss()}}
                    .buttonStyle(SmallControl()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(assigning ? "核对指派" : "预览回复") {
                    guard ready,let request else {return}
                    error=nil
                    draft=request
                    focus=false
                }.buttonStyle(SmallControl(filled:true)).disabled(!ready)
                    .keyboardShortcut(.return,modifiers:.command)
            }
        }.frame(maxWidth:.infinity,minHeight:36)
    }
    private func send(_ plan:GitHubSubmission) {
        guard !sending && result==nil && error != .uncertain else {return}
        sending=true
        Task {
            defer {sending=false}
            do {
                result=try await hub.submit(plan)
                error=nil
            } catch {
                let problem=error as? GitHubWriteError ?? .uncertain
                self.error=problem
                if problem != .uncertain {draft=nil}
            }
        }
    }
}
