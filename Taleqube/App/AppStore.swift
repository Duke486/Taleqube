import AuthenticationServices
import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    let auth = Authentication()
    var error: String?

    func restore(ifTokenChanged: Bool = false) async {
        let previousToken = auth.token
        let stored: (String?, String)
        do {
            stored = try await Task.detached(priority: .utility) {
                (try TokenVault.readChecked(), try Credentials.readChecked("anilist.token"))
            }.value
        } catch {
            self.error = error.localizedDescription
            return
        }
        guard auth.token == previousToken else { return }
        let tokenOnDisk = stored.0 ?? (stored.1.isEmpty ? nil : stored.1)
        do {
            if stored.1.isEmpty, let token = stored.0 {
                try Credentials.write("anilist.token", token)
            }
            if stored.0 == nil, !stored.1.isEmpty {
                try TokenVault.write(stored.1)
            }
        } catch {
            self.error = error.localizedDescription
            return
        }
        guard !ifTokenChanged || previousToken != tokenOnDisk else { return }
        auth.reloadToken(tokenOnDisk)
    }

    func login(clientID: String) async {
        do {
            try await auth.login(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines))
            await restore()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        do {
            try auth.logout()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
