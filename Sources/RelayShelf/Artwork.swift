import SwiftUI
import AppKit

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
    }

    private static func capture(_ store: Store,width: CGFloat,height: CGFloat,dark: Bool,url: URL) throws {
        let view = Desk(store:store)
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
