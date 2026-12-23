import SwiftUI

struct ConnectView: View {
    @EnvironmentObject private var store: ConnectionStore
    @StateObject private var bonjour = BonjourBrowser()
    @State private var hostInput: String = ""
    @State private var portInput: String = "8080"
    @State private var pinInput: String = ""
    @State private var showPin: Bool = false
    @State private var showScanner: Bool = false

    private let brandGradient = LinearGradient(
        colors: [
            Color(red: 34/255, green: 211/255, blue: 238/255),
            Color(red: 10/255, green: 132/255, blue: 255/255),
            Color(red: 124/255, green: 58/255, blue: 237/255)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        Image("BeamVaultLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: Color(red: 76/255, green: 29/255, blue: 149/255).opacity(0.4), radius: 18, y: 8)
                        Text("BeamVault")
                            .font(.largeTitle.bold())
                        Text("Scan QR code, pick a nearby server, or enter IP address & PIN.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .padding(.top, 20)

                    // Connection Form Card
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Connect to Server")
                                .font(.headline)
                            Spacer()
                            Button {
                                showScanner = true
                            } label: {
                                Label("Scan QR", systemImage: "qrcode.viewfinder")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.blue.opacity(0.12))
                                    .foregroundColor(.blue)
                                    .clipShape(Capsule())
                            }
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("IP Address / Tailscale IP")
                                    .font(.caption.bold())
                                    .foregroundColor(.secondary)
                                TextField("192.168.1.50", text: $hostInput)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .frame(maxWidth: .infinity)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Port")
                                    .font(.caption.bold())
                                    .foregroundColor(.secondary)
                                TextField("8080", text: $portInput)
                                    .keyboardType(.numberPad)
                                    .padding(12)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .frame(width: 88)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: "lock.fill")
                                    .font(.caption2)
                                    .foregroundColor(store.pinHighlight ? .blue : .secondary)
                                Text(store.pinHighlight ? "Server PIN (Required)" : "Server PIN (Optional / Family PIN)")
                                    .font(.caption.bold())
                                    .foregroundColor(store.pinHighlight ? .blue : .secondary)
                            }
                            HStack(spacing: 8) {
                                Group {
                                    if showPin { TextField("Enter server PIN if enabled", text: $pinInput).keyboardType(.numberPad) }
                                    else { SecureField("Enter server PIN if enabled", text: $pinInput).keyboardType(.numberPad) }
                                }
                                Button { showPin.toggle() } label: {
                                    Image(systemName: showPin ? "eye.slash.fill" : "eye.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(store.pinHighlight ? Color.blue : Color.clear, lineWidth: 1.5)
                            )
                        }

                        if let err = store.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                                Text(err).font(.footnote).foregroundColor(.red)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        Button {
                            Task { await store.connect(host: hostInput, portText: portInput, pin: pinInput) }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isConnecting { ProgressView().tint(.white) }
                                else { Image(systemName: "bolt.fill") }
                                Text(store.isConnecting ? "Connecting..." : "Connect Now").font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(LinearGradient(colors: [Color(red: 10/255, green: 132/255, blue: 255/255), Color(red: 94/255, green: 92/255, blue: 230/255)], startPoint: .leading, endPoint: .trailing))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: Color.blue.opacity(0.28), radius: 10, y: 5)
                        }
                        .disabled(store.isConnecting || hostInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(18)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.06), radius: 12, y: 5)
                    .padding(.horizontal)

                    // Auto-Discovered Bonjour Servers
                    if !bonjour.servers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Discovered on Wi-Fi (Auto)", systemImage: "dot.radiowaves.left.and.right")
                                .font(.caption.bold())
                                .foregroundColor(.blue)
                                .padding(.horizontal, 4)

                            ForEach(bonjour.servers) { s in
                                Button {
                                    hostInput = s.host
                                    portInput = String(s.port)
                                    Task { await store.connect(host: s.host, portText: String(s.port), pin: pinInput) }
                                } label: {
                                    HStack(spacing: 12) {
                                        IOSCategoryBadge(category: "video", size: 38)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(s.name).font(.subheadline.bold()).foregroundColor(.primary)
                                            Text("http://\(s.host):\(s.port)").font(.caption).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Text("Tap").font(.caption.bold()).foregroundColor(.blue)
                                    }
                                    .padding(12)
                                    .background(Color(.systemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    // Saved Servers
                    if !store.savedServers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recent Servers").font(.subheadline.bold()).foregroundColor(.secondary).padding(.horizontal, 4)
                            ForEach(store.savedServers) { server in
                                Button {
                                    hostInput = server.host
                                    portInput = String(server.port)
                                    pinInput = server.pin
                                    Task { await store.connect(host: server.host, portText: String(server.port), pin: server.pin) }
                                } label: {
                                    HStack(spacing: 12) {
                                        IOSCategoryBadge(category: "folder", size: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(server.name).font(.subheadline.bold()).foregroundColor(.primary)
                                            Text(server.displayURL).font(.caption).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundColor(.secondary)
                                    }
                                    .padding(12)
                                    .background(Color(.systemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                                .contextMenu {
                                    Button(role: .destructive) { store.deleteSaved(server) } label: { Label("Remove", systemImage: "trash") }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.bottom, 32)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarHidden(true)
            .onAppear { bonjour.start() }
            .onDisappear { bonjour.stop() }
            .sheet(isPresented: $showScanner) {
                QRScannerView { host, port, pin in
                    hostInput = host
                    portInput = port
                    pinInput = pin
                    Task { await store.connect(host: host, portText: port, pin: pin) }
                }
            }
        }
    }
}
