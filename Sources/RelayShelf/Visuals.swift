import SwiftUI
import RelayCore

// Choose the property wrapper even on SDKs that also expose a State macro.
// This keeps command-line builds independent of Xcode-only macro plug-ins.
typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
    static func tone(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let hex = a.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255,
                           blue: CGFloat(hex & 255)/255, alpha: 1)
        })
    }
    static let paper = tone(0xFFFFFF,0x1D2125)
    static let canvas = tone(0xF8F9FB,0x181B1F)
    static let rail = tone(0xEDF1F2,0x141719)
    static let edge = tone(0xDFE4E7,0x353B40)
    static let ink = tone(0x192E33,0xF3F7F6)
    static let quiet = tone(0x57676D,0xB5C1C4)
    static let accentInk = tone(0x00665C,0x72D8C3)
    static let accentFill = tone(0x065F57,0x08685C)
    static let accentTint = tone(0xD8EEE8,0x193D37)
    static let selectedRow = tone(0xEBF7F3,0x143730)
    static let amberInk = tone(0x924B0B,0xFFBD70)
    static let amberTint = tone(0xFFF1D8,0x473521)
    static let plumInk = tone(0x6E5093,0xD0B4FF)
    static let blueInk = tone(0x315D9D,0x99BFFF)
    static let roseInk = tone(0xAC393F,0xFFA4A8)
    static let star = tone(0xB17107,0xF8BF6C)
}

extension Stage {
    var tone: Color {
        switch self {
        case .decision: .amberInk
        case .tracking: .blueInk
        case .waiting: .plumInk
        case .done: .accentInk
        }
    }
    var icon: String {
        switch self {
        case .decision: "hand.raised"
        case .tracking: "arrow.triangle.2.circlepath"
        case .waiting: "clock"
        case .done: "checkmark.circle"
        }
    }
}

struct ProjectGlyph: View {
    let icon: String
    var size: CGFloat = 36
    static let icons = ["folder","book.closed","pencil.and.outline","text.book.closed","film","camera","waveform","mic","photo.on.rectangle","square.grid.2x2","gamecontroller","newspaper","chart.bar","hammer","desktopcomputer","leaf","shippingbox","calendar"]
    var hue: Color {
        switch icon {
        case "book.closed","pencil.and.outline","text.book.closed": .accentInk
        case "film","camera","waveform","mic": .plumInk
        case "gamecontroller","newspaper","shippingbox": .amberInk
        case "leaf","chart.bar": .accentInk
        case "photo.on.rectangle","square.grid.2x2": .roseInk
        default: .blueInk
        }
    }
    var body: some View {
        Image(systemName: Self.icons.contains(icon) ? icon : "folder")
            .font(.system(size:size * 0.47,weight:.medium))
            .foregroundStyle(hue)
            .frame(width:size,height:size)
            .background(hue.opacity(0.10), in:RoundedRectangle(cornerRadius:size * 0.28,style:.continuous))
            .accessibilityHidden(true)
    }
}

struct Emblem: View {
    var size: CGFloat = 36
    var body: some View {
        Canvas { context, bounds in
            let unit = bounds.width / 100
            context.scaleBy(x:unit,y:unit)
            let base = Path(roundedRect:CGRect(x:0,y:0,width:100,height:100),cornerRadius:24)
            context.fill(base, with:.linearGradient(Gradient(colors:[
                Color(red:0.04,green:0.52,blue:0.45), Color(red:0.01,green:0.23,blue:0.24)
            ]),startPoint:.zero,endPoint:CGPoint(x:80,y:100)))
            for (i, color) in [Color.white.opacity(0.48),.white.opacity(0.72),.white].enumerated() {
                let y = CGFloat(i) * 15 + 15
                var shape = Path()
                shape.move(to:CGPoint(x:16,y:y+11))
                shape.addLine(to:CGPoint(x:50,y:y))
                shape.addLine(to:CGPoint(x:84,y:y+11))
                shape.addLine(to:CGPoint(x:84,y:y+20))
                shape.addLine(to:CGPoint(x:50,y:y+32))
                shape.addLine(to:CGPoint(x:16,y:y+20))
                shape.closeSubpath()
                context.fill(shape,with:.color(color))
            }
            var mark = Path()
            mark.move(to:CGPoint(x:57,y:63))
            mark.addLine(to:CGPoint(x:69,y:59))
            mark.addLine(to:CGPoint(x:69,y:83))
            mark.addLine(to:CGPoint(x:63,y:80))
            mark.addLine(to:CGPoint(x:57,y:87))
            mark.closeSubpath()
            context.fill(mark,with:.color(Color(red:0.99,green:0.68,blue:0.25)))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct SmallControl: ButtonStyle {
    var filled = false
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size:compact ? 12 : 13, weight:.medium))
            .foregroundStyle(filled ? Color.white : .ink)
            .padding(.horizontal,compact ? 10 : 14)
            .frame(height:compact ? 30 : 36)
            .background(filled ? Color.accentFill : .paper,in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(filled ? Color.clear : .edge))
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.45 : (configuration.isPressed ? 0.7 : 1))
    }
}

struct GlyphButton: View {
    let icon: String
    let help: String
    var color: Color = .quiet
    let action: () -> Void
    @LocalState private var hover = false
    var body: some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:15,weight:.medium)).foregroundStyle(color)
                .frame(width:30,height:30)
                .background(hover ? Color.quiet.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel(help).help(help)
    }
}

struct Tag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).lineLimit(1).font(.system(size:12,weight:.medium)).foregroundStyle(color)
            .padding(.vertical,4).padding(.horizontal,8)
            .background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:6))
    }
}

struct LabelHeader: View {
    let name: String
    var value = ""
    var body: some View {
        HStack {
            Text(name).font(.system(size:15,weight:.semibold)).foregroundStyle(Color.ink)
            if !value.isEmpty { Text(value).font(.system(size:12)).foregroundStyle(Color.quiet) }
            Spacer()
        }
    }
}
struct Rule: View {
    var body: some View { Rectangle().fill(Color.edge).frame(height:1).accessibilityHidden(true) }
}
