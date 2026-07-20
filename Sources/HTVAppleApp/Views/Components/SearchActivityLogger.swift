#if DEBUG
import SwiftUI

struct SearchActivityLogger: View {
    let name: String

    @Environment(\.isSearching) private var isSearching

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                PerformanceLog.event("\(name) search active=\(isSearching)")
            }
            .onChange(of: isSearching) { _, newValue in
                PerformanceLog.event("\(name) search active=\(newValue)")
            }
    }
}
#endif
