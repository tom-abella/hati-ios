import SwiftUI

struct HatiMark: View {
    var size: CGFloat = 28
    var color: Color = .white

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let stroke = w * 0.17
            Path { path in
                path.move(to: CGPoint(x: w * 0.28, y: h * 0.18))
                path.addLine(to: CGPoint(x: w * 0.28, y: h * 0.82))
                path.move(to: CGPoint(x: w * 0.72, y: h * 0.18))
                path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.82))
                path.move(to: CGPoint(x: w * 0.28, y: h * 0.5))
                path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

struct HatiLogoBadge: View {
    var size: CGFloat = 40

    var body: some View {
        Image("HatiLogo")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.235, style: .continuous))
            .accessibilityHidden(true)
    }
}
