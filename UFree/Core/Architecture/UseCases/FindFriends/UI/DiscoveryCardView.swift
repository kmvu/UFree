//
//  DiscoveryCardView.swift
//  UFree
//
//  Created by Khang Vu on 04/28/26.
//

import AVFoundation
import SwiftUI

struct DiscoveryCardView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject var viewModel: FriendsViewModel
    let userId: String

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var cardHeight: CGFloat {
        isRegularWidth ? 420 : 330
    }

    private var qrSize: CGFloat {
        isRegularWidth ? 220 : 160
    }

    var body: some View {
        ZStack {
            if viewModel.showQRScanner {
                scannerView
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            } else {
                myQRView
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)
                    ))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight)
        .clipShape(UFreeRadius.shape(UFreeRadius.panel))
        .overlay {
            UFreeRadius.shape(UFreeRadius.panel)
                .strokeBorder(Color.primary.opacity(0.06))
        }
        .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 6)
        .ufreeAnimation(UFreeMotion.fluid, value: viewModel.showQRScanner)
        .onAppear {
            // Share-first: show My QR by default; scanner is opt-in
            viewModel.showMyQRCard = true
            viewModel.showQRScanner = false
            viewModel.generateMyQRCode(from: userId)
        }
    }

    private var scannerView: some View {
        ZStack {
            if QRScannerCapability.isAvailable {
                QRScannerView(scannedCode: $viewModel.scannedCode)
                    .background(Color.black)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.ufree(size: 40))
                        .foregroundStyle(.secondary)
                    Text("Camera scanning isn’t available on this device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .secondarySystemBackground))
            }

            VStack {
                Spacer()
                Button {
                    HapticManager.light()
                    viewModel.showQRScanner = false
                    viewModel.showMyQRCard = true
                } label: {
                    Text("Show My Code")
                        .font(.subheadline).bold()
                        .padding(.vertical, 10)
                        .padding(.horizontal, 18)
                        .foregroundColor(.primary)
                        .ufreeGlass(cornerRadius: 22, interactive: true)
                }
                .ufreePressable()
                .padding(.bottom, 20)
            }
        }
    }

    private var myQRView: some View {
        ZStack {
            UFreeSurface.cardBackground

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                if let qrImage = viewModel.qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: qrSize, height: qrSize)
                        .padding(12)
                        .background(Color.white, in: UFreeRadius.shape(UFreeRadius.row))
                        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
                        .accessibilityLabel("Your UFree handshake code")
                }

                Text("Your UFree Handshake")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .padding(.top, 12)
                    .accessibilityIdentifier("friends.qr.show")

                Spacer(minLength: 16)

                if QRScannerCapability.isAvailable {
                    Button {
                        HapticManager.light()
                        viewModel.showQRScanner = true
                        viewModel.showMyQRCard = false
                    } label: {
                    Text("Scan a Friend's Code")
                        .font(.subheadline).bold()
                        .accessibilityIdentifier("friends.qr.scan")
                            .padding(.vertical, 10)
                            .padding(.horizontal, 24)
                            .foregroundColor(.primary)
                            .ufreeGlass(cornerRadius: 22, interactive: true)
                    }
                    .ufreePressable()
                } else {
                    Text("Share your code — camera scanning isn’t available here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                Spacer(minLength: 24)
            }
            .padding()
        }
    }
}

enum QRScannerCapability {
    /// Soft-gate for Mac Designed for iPad / devices without a usable camera.
    static var isAvailable: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }
}
