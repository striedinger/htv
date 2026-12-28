import SwiftUI

struct HTVAmbientBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.07, blue: 0.13),
                    Color(red: 0.03, green: 0.04, blue: 0.07),
                    Color.black,
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    Color.blue.opacity(0.22),
                    Color.indigo.opacity(0.08),
                    Color.clear,
                ],
                center: .topLeading,
                startRadius: 20,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    @ViewBuilder
    func htvAmbientListBackground() -> some View {
        #if os(tvOS)
            background(HTVAmbientBackground())
        #else
            scrollContentBackground(.hidden)
                .background(HTVAmbientBackground())
        #endif
    }
}

struct HTVGlassCardButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 24
    var isHighlighted = false

    func makeBody(configuration: Configuration) -> some View {
        #if os(tvOS)
            configuration.label
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
                .overlay {
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 2)
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.snappy(duration: 0.16), value: configuration.isPressed)
        #else
            configuration.label
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
                .overlay {
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5)
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
                .animation(.snappy(duration: 0.16), value: configuration.isPressed)
        #endif
    }
}
