import SwiftUI
import AppKit
import RelayCore

/// This path only renders synthetic data. It never opens the user's workspace.
@MainActor enum Artwork {
    static func generate(at directory: URL) throws {
        try FileManager.default.createDirectory(at: directory,withIntermediateDirectories:true)
        let icon = Emblem(size:824).frame(width:1024,height:1024)
        let renderer = ImageRenderer(content:icon)
        renderer.scale = 1
        guard let pixels = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        try write(NSBitmapImageRep(cgImage:pixels), to:directory.appendingPathComponent("Icon.png"))
        let store = Store(sample:true)
        try capture(store, width:1260,height:800,dark:false,url:directory.appendingPathComponent("preview.png"))
        store.tab = .changes
        try capture(store, width:1000,height:656,dark:true,url:directory.appendingPathComponent("changes.png"))
        let hub=GitHubCenter(preview:sampleInbox())
        try capture(store,hub:hub,width:1260,height:800,dark:false,url:directory.appendingPathComponent("github.png"))
        try capture(store,hub:hub,width:990,height:646,dark:true,url:directory.appendingPathComponent("github-dark.png"))
        if let item=hub.current,let event=item.events.first(where:{$0.action == .volunteer}) {
            let reply=GitHubCompose(hub:hub,target:.init(thread:item,mode:.reply,event:event))
            let assign=GitHubCompose(hub:hub,target:.init(thread:item,mode:.assign,event:event))
            try render(reply,width:550,height:520,dark:false,url:directory.appendingPathComponent("reply.png"))
            try render(assign,width:550,height:440,dark:true,url:directory.appendingPathComponent("assign.png"))
        }
    }

    private static func sampleInbox() -> GitHubInbox {
        let name="example/Notebook"
        let time=Date(timeIntervalSince1970:1782871200)
        let base="https://github.com/"+name
        var box=GitHubInbox(config:GitHubConfig(repository:name,enabled:true))
        func event(_ id:String, _ type:GitHubAction, _ user:String, _ text:String, _ minutes:Double)->GitHubEvent {
            GitHubEvent(id:id,action:type,actor:user,text:text,url:base+"/issues/12#issuecomment-"+String(Int(minutes.magnitude)+1),date:time.addingTimeInterval(minutes*60),authorUserID:"sample-"+user)
        }
        func thread(_ number:Int,_ kind:GitHubKind,_ title:String,_ events:[GitHubEvent],_ assignees:[String]=[])->GitHubThread {
            let path=kind == .issue ? "/issues/" : kind == .discussion ? "/discussions/" : "/pull/"
            let address=number==0 ? base+"/commits" : base+path+String(number)
            return GitHubThread(id:String(number),kind:kind,repository:name,number:number,title:title,url:address,
                         status:kind == .pull ? "待合并" : "开放",assignees:assignees,events:events,
                         modified:events.map(\.date).max() ?? time)
        }
        let start=event("a",.opened,"editor","在列表里增加按作者筛选的入口，保留原有搜索和排序。",-128)
        let idea=thread(8,.discussion,"分享你的整理习惯",[event("b",.posted,"editor","有什么想法欢迎留言。",-67)])
        let guide=thread(9,.issue,"为导出页补充键盘快捷键",[event("c",.opened,"editor","方便键盘用户使用。",-35)])
        let branch=thread(0,.branch,"main · 最近提交",[event("d",.committed,"river","更新快速上手文档",-28)])
        let topic="书单支持按作者筛选"
        box.merge(GitHubSnapshot(viewer:"editor",threads:[thread(12,.issue,topic,[start]),idea,guide,branch]),at:time)
        let pull=thread(13,.pull,"为搜索框增加清空按钮",[event("e",.proposed,"maple","补上键盘操作和自动化测试。",2)])
        let issue=thread(12,.issue,topic,[start,
            event("f",.volunteer,"river","我来做这个筛选，想先确认一下多位作者如何显示。",3),
            event("g",.assigned,"editor","负责人 @maple",5),
            event("h",.comment,"maple","我可以补上多作者筛选的测试，筛选界面交给 @river 可以吗？",9)
        ],["maple"])
        box.merge(GitHubSnapshot(viewer:"editor",threads:[issue,idea,guide,pull,branch]),at:time.addingTimeInterval(550))
        return box
    }

    private static func capture(_ store: Store,hub:GitHubCenter = GitHubCenter(file:nil),width: CGFloat,height: CGFloat,dark: Bool,url: URL) throws {
        try render(Desk(store:store,hub:hub),width:width,height:height,dark:dark,url:url)
    }
    private static func render<Content:View>(_ view: Content,width:CGFloat,height:CGFloat,dark:Bool,url:URL) throws {
        let view = view
            .environment(\.locale,Locale(identifier:"zh_CN"))
            .environment(\.colorScheme,dark ? .dark : .light)
            .frame(width:width,height:height)
        let host = NSHostingView(rootView:view)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:height),
                              styleMask:[.borderless],backing:.buffered,defer:false)
        window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
        window.contentView = host
        window.isReleasedWhenClosed = false
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow:0.32))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in:host.bounds,to:bitmap)
        try write(bitmap,to:url)
        window.close()
    }
    private static func write(_ image: NSBitmapImageRep,to url: URL) throws {
        guard let png = image.representation(using:.png, properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to:url,options:.atomic)
    }
}
