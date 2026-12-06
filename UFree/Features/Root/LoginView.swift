//
//  LoginView.swift
//  UFree
//
//  Created by Khang Vu on 31/12/25.
//

import SwiftUI

struct LoginView: View {
    @StateObject var viewModel: LoginViewModel
    @FocusState private var isNameFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        ZStack {
            // Background Color
            Color(UIColor.systemGroupedBackground)
                .ignoresSafeArea()
            
            VStack(spacing: 30) {
                Spacer()
                
                // 1. Logo / Branding
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.ufree(size: 60))
                        .foregroundStyle(.blue, .green)
                        .symbolRenderingMode(.palette)
                    
                    Text("UFree")
                        .font(.ufree(size: 40, weight: .bold, design: .rounded))
                    
                    Text("See when friends are free — then actually hang out.")
                        .font(UFreeType.heroBody)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 20)
                
                // 2. Input Section
                VStack(spacing: 16) {
                    TextField("Your Name (e.g. Alex)", text: $viewModel.name)
                        .textContentType(.givenName)
                        .textFieldStyle(.plain)
                        .padding()
                        .background(Color(UIColor.secondarySystemGroupedBackground))
                        .cornerRadius(12)
                        .focused($isNameFocused)
                        .submitLabel(.next)
                        .accessibilityIdentifier("login.name")
                    
                    TextField("Phone Number (optional)", text: $viewModel.phoneNumber)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .textFieldStyle(.plain)
                        .padding()
                        .background(Color(UIColor.secondarySystemGroupedBackground))
                        .cornerRadius(12)
                        .accessibilityIdentifier("login.phone")
                    
                    Text("Sign in with Apple is your account. Phone is optional so friends can find you — we store a one-way hash, not your number. Someone else could claim the same hash first until phone verification ships.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 4)
                }
                .padding(.horizontal)
                
                // 3. Sign in with Apple
                Button(action: {
                    Task { await viewModel.loginTapped() }
                }) {
                    HStack(spacing: 10) {
                        if viewModel.isLoading {
                            ProgressView()
                                .tint(colorScheme == .dark ? .black : .white)
                        } else {
                            Image(systemName: "apple.logo")
                                .font(.ufree(size: 16, weight: .semibold))
                            Text("Sign in with Apple")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                    .background(colorScheme == .dark ? Color.white : Color.black)
                    .cornerRadius(12)
                }
                .disabled(viewModel.isLoading || viewModel.name.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(viewModel.name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                .padding(.horizontal)
                .accessibilityIdentifier("login.siwa")

                HStack(spacing: 16) {
                    Link("Privacy", destination: LegalLinks.privacy)
                    Link("Terms", destination: LegalLinks.terms)
                    Link("Support", destination: LegalLinks.support)
                }
                .font(.footnote)
                
                Spacer()
                Spacer()
                
                #if DEBUG
                // Development Tools — Simulator cannot use SiwA reliably.
                VStack(spacing: 12) {
                    Divider()
                        .padding(.vertical, 8)
                    
                    Text("DEVELOPER TOOLS")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Text("Simulator personas (anonymous auth)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    
                    HStack(spacing: 10) {
                        Button("User 1") {
                            Task {
                                await viewModel.loginAsTestUser(index: 0)
                            }
                        }
                        .ufreeCompactButton(prominent: false)
                        .accessibilityIdentifier("login.persona.1")
                        
                        Button("User 2") {
                            Task {
                                await viewModel.loginAsTestUser(index: 1)
                            }
                        }
                        .ufreeCompactButton(prominent: false)
                        .accessibilityIdentifier("login.persona.2")
                        
                        Button("User 3") {
                            Task {
                                await viewModel.loginAsTestUser(index: 2)
                            }
                        }
                        .ufreeCompactButton(prominent: false)
                        .accessibilityIdentifier("login.persona.3")
                    }
                }
                .padding()
                .background(Color.yellow.opacity(0.1))
                .cornerRadius(12)
                .padding()
                #endif
            }
            .padding()
            .adaptiveContentWidth(AdaptiveLayout.formContentMaxWidth)
        }
        .alert("Login Failed", isPresented: $viewModel.showError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.errorMessage ?? "Unknown error")
        }
        .onAppear {
            // Don't fight the keyboard against an already-presented error alert — UIKit
            // rejects the second presentation ("while a presentation is in progress") and
            // on the iOS 26.2 simulator that path corrupts allocator state.
            guard !viewModel.showError else { return }
            #if DEBUG
            // Layer B/C auto-login: a focused name field raises the keyboard over the
            // persona buttons and XCTest then fails hittability on `login.persona.*`.
            if TestConfiguration.uiTestPersonaIndex != nil { return }
            #endif
            isNameFocused = true
        }
        .task {
            #if DEBUG
            if let index = TestConfiguration.uiTestPersonaIndex {
                if await viewModel.hasCurrentUser() { return }
                await viewModel.loginAsTestUser(index: index)
            }
            #endif
        }
    }
}

// MARK: - Preview
#Preview {
    LoginView(viewModel: LoginViewModel(authRepository: MockAuthRepository()))
}
