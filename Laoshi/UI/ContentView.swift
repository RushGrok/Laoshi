import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            TutorView()
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ContentView()
}
