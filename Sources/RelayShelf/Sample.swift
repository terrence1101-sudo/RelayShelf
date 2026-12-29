import Foundation
import RelayCore

/// No real project names, people, machine paths or conversation identifiers.
enum Sample {
    static func make() -> Workspace {
        var space = Workspace()
        let now = Date()
        func add(_ name: String, _ group: String, _ icon: String, _ stage: Stage, _ minutes: Int,
                 _ summary: String, _ next: String, _ version: String, _ label: String,
                 old: String = "", note: String = "", star: Bool = false, read: Bool = false) {
            let when = now.addingTimeInterval(-60 * Double(minutes))
            let doc = Source(label:"项目进展",path:"/Example/status.json")
            let log = Source(label:"核对记录",path:"/Example/notes.md")
            let p = Project(name:name,group:group,symbol:icon,stage:stage,note:note,starred:star,sources:[doc,log],edited:when,owner:star ? "小岚 · 设计组" : nil)
            space.update(p)
            func snapshot(_ prior: Bool) -> Snapshot {
                let time = prior ? when.addingTimeInterval(-86400) : when
                let body = prior ? old : summary
                return Snapshot(readings:[
                    Reading(source:doc,path:doc.path,fingerprint:"meta:example",modified:time,
                            summary:body,next:prior ? "等待新一轮核对。" : next,
                            facts:[Fact("版本",prior ? "上一版" : version),Fact("阶段",prior ? "整理中" : label)]),
                    Reading(source:log,path:log.path,fingerprint:"meta:example",modified:time,
                            summary:prior ? "收到第一批样稿，尚未核对。" : "已核对本轮文件。保留前一版，方便对照。")
                ],at:time)
            }
            if !old.isEmpty {
                space[p.id].observe(snapshot(true))
                space[p.id].markSeen(true)
            }
            space[p.id].observe(snapshot(false))
            if read { space[p.id].markSeen(true) }
        }
        add("沿河书店 · 春季特刊","编辑出版","book.closed",.decision,12,
            "新校样已齐。封面改用傍晚的沿河街景，内页保留了读者手写的书单。印厂还在等最终的纸张选择。",
            "对照两份样纸，确认封面用米白还是浅灰。","R3.2","待定样",
            old:"封面还是清晨的街景，已请印厂寄两份样纸。",note:"想保留铅笔字的质感，先看自然光下的样张。",star:true)
        add("街角声音地图","声音档案","waveform",.tracking,46,"修复了两处风噪，已整理好 6 段采访。","在耳机上听一遍末尾的环境声。","V2","复听",old:"标出了两处风噪。")
        add("周末放映计划","影像制作","film",.waiting,93,"场地已确认，等设计师回复海报尺寸。","核对放映清单。","01","筹备")
        add("纸上植物园","编辑出版","leaf",.tracking,190,"补齐第 8 张插画的图注。","和校样上的序号比对。","R2","校样",read:true)
        add("山间邮局 · 纪录短片","影像制作","camera",.done,1410,"完整母版和字幕已收齐。","保留原始素材。","V4","归档前",read:true)
        add("小站广播","声音档案","mic",.waiting,2910,"剪辑确认，等待片头的授权回复。","收到回复后复查范围。","E06","等回复",read:true)
        return space
    }
}
