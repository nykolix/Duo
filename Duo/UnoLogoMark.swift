import SwiftUI

struct UnoLogoMark: View {
    var size: CGFloat = 48

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 100
            context.scaleBy(x: scale, y: scale)

            let bubbleShading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [Color.white, Color(hex: 0xEAE6FF)]),
                startPoint: CGPoint(x: 20, y: 8),
                endPoint: CGPoint(x: 82, y: 84)
            )

            // Chat bubble body.
            context.fill(
                Path(ellipseIn: CGRect(x: 14, y: 8, width: 76, height: 74)),
                with: bubbleShading
            )

            // Bubble tail.
            var tail = Path()
            tail.move(to: CGPoint(x: 27, y: 68))
            tail.addQuadCurve(
                to: CGPoint(x: 21, y: 95),
                control: CGPoint(x: 19, y: 85)
            )
            tail.addQuadCurve(
                to: CGPoint(x: 47, y: 81),
                control: CGPoint(x: 31, y: 91)
            )
            tail.closeSubpath()
            context.fill(tail, with: bubbleShading)

            // Controller face: D-pad, buttons, smile, punched through the bubble.
            context.drawLayer { layer in
                layer.blendMode = .destinationOut
                let cut = GraphicsContext.Shading.color(.black)

                layer.fill(
                    Path(roundedRect: CGRect(x: 22, y: 42, width: 22, height: 7.6), cornerRadius: 3.8),
                    with: cut
                )
                layer.fill(
                    Path(roundedRect: CGRect(x: 29.2, y: 34.8, width: 7.6, height: 22), cornerRadius: 3.8),
                    with: cut
                )

                for (buttonX, buttonY) in [(65.0, 37.0), (74.0, 37.0), (65.0, 46.0), (74.0, 46.0)] {
                    layer.fill(
                        Path(ellipseIn: CGRect(x: buttonX - 4.3, y: buttonY - 4.3, width: 8.6, height: 8.6)),
                        with: cut
                    )
                }

                var smile = Path()
                smile.move(to: CGPoint(x: 42, y: 58))
                smile.addQuadCurve(
                    to: CGPoint(x: 64, y: 58),
                    control: CGPoint(x: 53, y: 72)
                )
                layer.stroke(
                    smile,
                    with: cut,
                    style: StrokeStyle(lineWidth: 6.4, lineCap: .round)
                )
            }

            // Orbital swoosh.
            let swooshShading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [
                    Color(hex: 0x8B5CFF),
                    Color(hex: 0x5E7CFF),
                    Color(hex: 0x44E5FF)
                ]),
                startPoint: CGPoint(x: 14, y: 88),
                endPoint: CGPoint(x: 92, y: 26)
            )

            var swoosh = Path()
            swoosh.move(to: CGPoint(x: 10, y: 82))
            swoosh.addCurve(
                to: CGPoint(x: 52, y: 88),
                control1: CGPoint(x: 22, y: 94),
                control2: CGPoint(x: 38, y: 95)
            )
            swoosh.addCurve(
                to: CGPoint(x: 92, y: 27),
                control1: CGPoint(x: 74, y: 78),
                control2: CGPoint(x: 88, y: 58)
            )
            context.stroke(
                swoosh,
                with: swooshShading,
                style: StrokeStyle(lineWidth: 8.5, lineCap: .round)
            )

            var innerSwoosh = Path()
            innerSwoosh.move(to: CGPoint(x: 70, y: 22))
            innerSwoosh.addQuadCurve(
                to: CGPoint(x: 90, y: 35),
                control: CGPoint(x: 84, y: 23)
            )
            context.stroke(
                innerSwoosh,
                with: GraphicsContext.Shading.color(Color(hex: 0x44E5FF)),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
            )

            // Lightning flash.
            var bolt = Path()
            bolt.move(to: CGPoint(x: 84, y: 5))
            bolt.addLine(to: CGPoint(x: 74, y: 20))
            bolt.addLine(to: CGPoint(x: 80, y: 20))
            bolt.addLine(to: CGPoint(x: 75, y: 33))
            bolt.addLine(to: CGPoint(x: 88, y: 15))
            bolt.addLine(to: CGPoint(x: 82, y: 15))
            bolt.closeSubpath()
            context.fill(
                bolt,
                with: GraphicsContext.Shading.color(Color(hex: 0x49E6FF))
            )

            // Sparks.
            for (sparkX, sparkY, sparkRadius) in [
                (12.0, 88.0, 2.0),
                (7.0, 94.0, 1.5),
                (19.0, 97.0, 1.2)
            ] {
                context.fill(
                    Path(ellipseIn: CGRect(
                        x: sparkX - sparkRadius,
                        y: sparkY - sparkRadius,
                        width: sparkRadius * 2,
                        height: sparkRadius * 2
                    )),
                    with: GraphicsContext.Shading.color(Color(hex: 0x49E6FF))
                )
            }
        }
        .frame(width: size, height: size)
        .shadow(color: DiscordTheme.accent.opacity(0.5), radius: size * 0.12)
        .accessibilityHidden(true)
    }
}
