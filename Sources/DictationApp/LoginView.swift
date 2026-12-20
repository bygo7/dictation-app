import SwiftUI

/// Optional sign-in page. Dictation never needs an account, so "Continue without an account"
/// is always there and is as easy to reach as the Google button.
struct LoginPage: View {
    @ObservedObject var account: AccountStore
    let onDone: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            VStack(spacing: 22) {
                WrenBrandMark(size: 52)

                if let signedIn = account.account {
                    signedInContent(signedIn, theme)
                } else {
                    signedOutContent(theme)
                }
            }
            .frame(width: 360)
            Spacer(minLength: 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Signed out

    private func signedOutContent(_ theme: WizardTheme) -> some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("Sign in to Wren")
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                Text("Optional. Dictation works the same without an account. Signing in adds your profile now and will carry your settings to your other Macs later.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button {
                    account.signIn()
                } label: {
                    HStack(spacing: 10) {
                        if account.isSigningIn {
                            ProgressView().controlSize(.small)
                            Text("Waiting for Google in your browser…")
                        } else {
                            GoogleGlyph()
                            Text("Continue with Google")
                        }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(account.isSigningIn || !account.isConfigured)
                .opacity(account.isConfigured ? 1 : 0.55)

                if account.isSigningIn {
                    Button("Cancel") { account.cancelSignIn() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.ink2)
                }

                if let message = account.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.danger)
                        .multilineTextAlignment(.center)
                }

                if !account.isConfigured {
                    Text("Google sign-in is not turned on in this build.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.ink3)
                }

                Button {
                    account.continueWithoutAccount()
                    onDone()
                } label: {
                    Text("Continue without an account")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }

            Text("Wren keeps only your name, email and photo link. Your voice and text never go to a Wren server.")
                .font(.system(size: 11.5))
                .foregroundStyle(theme.ink3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Signed in

    private func signedInContent(_ profile: WrenAccount, _ theme: WizardTheme) -> some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("You're signed in")
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                Text("Your profile shows in the sidebar.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.ink2)
            }
            WrenCard(padding: 14) {
                HStack(spacing: 12) {
                    AvatarView(account: profile, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.system(size: 14, weight: .semibold))
                        Text(profile.email).font(.system(size: 12)).foregroundStyle(theme.ink2)
                    }
                    Spacer()
                }
            }
            HStack(spacing: 10) {
                Button("Back to Wren", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button("Sign out") { account.signOut() }
                    .controlSize(.large)
            }
        }
    }
}

struct AvatarView: View {
    let account: WrenAccount
    var size: CGFloat = 32
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        ZStack {
            Circle().fill(theme.accentWash)
            Text(account.initials)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(theme.accentText)
            if let urlString = account.pictureURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
                .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
    }
}

private struct GoogleGlyph: View {
    var body: some View {
        Text("G")
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255),
                        Color(red: 234 / 255, green: 67 / 255, blue: 53 / 255),
                        Color(red: 251 / 255, green: 188 / 255, blue: 5 / 255),
                        Color(red: 52 / 255, green: 168 / 255, blue: 83 / 255)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 18, height: 18)
    }
}
