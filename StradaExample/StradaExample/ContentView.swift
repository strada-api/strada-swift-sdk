import StradaChat
import SwiftUI

struct ContentView: View {
    @StateObject private var chat = SupportChat()

    var body: some View {
        NavigationView {
            List {
                Button("Chat with us") { chat.strada.open() }
            }
            .navigationTitle("Help")
        }
        .navigationViewStyle(.stack)
        // The floating button is the other way in; it hides while the chat is open
        .onAppear { chat.strada.showButton() }
    }
}
