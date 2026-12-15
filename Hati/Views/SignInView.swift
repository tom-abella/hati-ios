import SwiftUI

struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @State private var email = ""
    @State private var password = ""
    @State private var isSignUp = false
    @FocusState private var focused: Field?

    private enum Field { case email, password }

    var body: some View {
        ZStack {
            HatiFormat.cream.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HatiLogoBadge(size: 54)
                        .padding(.top, 28)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("HATI BUDGET")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(HatiFormat.muted)
                        Text("Hati")
                            .font(.system(size: 44, weight: .regular, design: .serif))
                            .foregroundStyle(HatiFormat.deepInk)
                        Text(isSignUp ? "Create your Hati account to sync and power the widget." : "Your budget, at a glance.")
                            .font(.system(size: 15))
                            .foregroundStyle(HatiFormat.muted)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        fieldLabel("EMAIL")
                        TextField("you@example.com", text: $email)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .submitLabel(.next)
                            .focused($focused, equals: .email)
                            .onSubmit { focused = .password }
                            .padding(14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(HatiFormat.line, lineWidth: 1))

                        fieldLabel("PASSWORD")
                        SecureField("At least 6 characters", text: $password)
                            .textContentType(isSignUp ? .newPassword : .password)
                            .submitLabel(.go)
                            .focused($focused, equals: .password)
                            .onSubmit { submit() }
                            .padding(14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(HatiFormat.line, lineWidth: 1))

                        if let error = model.error {
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundStyle(Color(red: 0xa1 / 255.0, green: 0x40 / 255.0, blue: 0x36 / 255.0))
                        }
                        if let info = model.info {
                            Text(info)
                                .font(.system(size: 13))
                                .foregroundStyle(HatiFormat.green)
                        }

                        Button {
                            submit()
                        } label: {
                            HStack {
                                Text(isSignUp ? "Create account" : "Sign in")
                                    .font(.system(size: 15, weight: .bold))
                                Spacer()
                                if model.authBusy {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 14, weight: .bold))
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 15)
                            .background(HatiFormat.green)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.authBusy)
                        .padding(.top, 4)

                        Button {
                            withAnimation {
                                isSignUp.toggle()
                                model.error = nil
                                model.info = nil
                            }
                        } label: {
                            Text(isSignUp ? "I already have an account" : "New to Hati? Create an account")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(HatiFormat.green)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("Use the same Hati account as the web app. Your records stay in your Supabase project; the widget reads a copy saved on this iPhone.")
                        .font(.system(size: 12))
                        .foregroundStyle(HatiFormat.muted)
                        .lineSpacing(3)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(1.2)
            .foregroundStyle(HatiFormat.muted)
    }

    private func submit() {
        focused = nil
        Task {
            if isSignUp {
                await model.signUp(email: email, password: password)
            } else {
                await model.signIn(email: email, password: password)
            }
        }
    }
}
