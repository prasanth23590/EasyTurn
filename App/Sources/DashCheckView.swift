import SwiftUI
import BccuKit
import DashLink

/// One icon at a time with big targets, for gloved hands beside the bike.
struct DashCheckView: View {
    @Environment(DashModel.self) private var model
    @Environment(DashCheck.self) private var check
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    @State var showingResults = false
    @State private var answers = 0

    var body: some View {
        NavigationStack {
            Group {
                if showingResults { DashCheckResults { showingResults = false } } else { question }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if !showingResults, check.done > 0 { Button("Results") { showingResults = true } }
                }
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            #if DEBUG
            if Demo.current != nil { return }
            #endif
            check.resume()
            if check.isComplete { showingResults = true } else { check.show(on: model) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.clearGuidance()
        }
        .onChange(of: model.isAuthenticated) { _, connected in
            if connected, !showingResults { check.show(on: model) }
        }
        .onChange(of: showingResults) { _, results in
            if results { model.clearGuidance() } else { check.show(on: model) }
        }
        .sensoryFeedback(.selection, trigger: answers)
    }

    private var question: some View {
        let look = IconAppearance(check.current)
        return ViewThatFits(in: .vertical) {
            questionBody(look, glyph: 190)
            ScrollView { questionBody(look, glyph: 130) }
        }
        .safeAreaInset(edge: .bottom) { answerButtons }
        .background(Color.canvas)
        .navigationTitle("\(check.index + 1) of \(DashCheck.total)")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("What does the dash show?", isPresented: $asking, titleVisibility: .visible) {
            ForEach(DashCheck.Verdict.allCases.filter { $0 != .matches }, id: \.self) { verdict in
                Button(verdict.rawValue) { answer(verdict) }
            }
        }
    }

    private func questionBody(_ look: IconAppearance, glyph: CGFloat) -> some View {
        VStack(spacing: 28) {
            ProgressView(value: Double(check.done), total: Double(DashCheck.total))
                .accessibilityLabel("\(check.done) of \(DashCheck.total) checked")
            Spacer(minLength: 0)
            TurnGlyph(icon: check.current)
                .foregroundStyle(Color.dashInk)
                .frame(width: glyph, height: glyph)
                .padding(36)
                .background(.black, in: .rect(cornerRadius: 44, style: .continuous))
                .id(check.current)
                .transition(.opacity)
            VStack(spacing: 8) {
                Text(look.title).font(.app(.title, .bold))
                Text(check.group).foregroundStyle(.secondary)
                if !model.isAuthenticated {
                    Label("Dash not connected", systemImage: "moon.fill")
                        .font(.app(.subheadline, .semibold)).foregroundStyle(Color.accentColor).padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: check.current)
    }

    private var answerButtons: some View {
        VStack(spacing: 12) {
            Text("Is this what the dash shows?").font(.app(.headline)).multilineTextAlignment(.center)
            Button { answer(.matches) } label: {
                Label("Yes, It Matches", systemImage: "checkmark").bold().frame(maxWidth: .infinity)
            }
            .primaryAction()
            Button { asking = true } label: { Text("No").bold().frame(maxWidth: .infinity) }
                .secondaryAction()
        }
        .disabled(!model.isAuthenticated)
        .padding(.horizontal, 24).padding(.bottom, 8)
    }

    private func answer(_ verdict: DashCheck.Verdict) {
        answers += 1
        if check.record(verdict, model: model) { check.show(on: model) } else { showingResults = true }
    }
}

/// Verdicts by group. Tapping an icon shows it on the dash again.
struct DashCheckResults: View {
    @Environment(DashModel.self) private var model
    @Environment(DashCheck.self) private var check
    @AppStorage(DashLog.savingKey) private var saves = false
    @State private var confirmReset = false
    let recheck: () -> Void

    var body: some View {
        List {
            Section {
                LabeledContent("Checked", value: "\(check.done) of \(DashCheck.total)")
                LabeledContent("Different", value: "\(check.problems)")
                if saves { ShareLink("Share Results and Log", item: DashLog.shared.fileURL) }
            } footer: {
                Text(saves ? LogView.privacyNote : "To share results, turn on Save Diagnostic Logs under Settings, Privacy.")
            }
            ForEach(DashCheck.groups) { group in
                Section(group.id) {
                    ForEach(group.icons, id: \.self) { icon in
                        Button {
                            check.index = DashCheck.icons.firstIndex(of: icon) ?? 0
                            recheck()
                        } label: { row(icon) }
                        .foregroundStyle(Color.primary)
                    }
                }
            }
            Section { Button("Start Over", role: .destructive) { confirmReset = true } }
        }
        .themedList()
        .navigationTitle("Results")
        .onAppear {
            // Verdicts may come from an earlier launch; repeat them so this log is complete.
            for icon in DashCheck.icons {
                if let v = check.verdicts[icon.rawValue] {
                    model.note("RESULT \(icon.wireName) (code \(icon.rawValue)): \(v.rawValue)")
                }
            }
        }
        .confirmationDialog("Clear all answers?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start Over", role: .destructive) { check.reset(); recheck() }
        }
    }

    private func row(_ icon: TurnIcon) -> some View {
        let verdict = check.verdicts[icon.rawValue]
        return HStack(spacing: 14) {
            TurnGlyph(icon: icon).foregroundStyle(Color.accentColor).frame(width: 34).accessibilityHidden(true)
            Text(IconAppearance(icon).title)
            Spacer()
            switch verdict {
            case .matches?: Image(systemName: "checkmark").foregroundStyle(.green).accessibilityLabel("Matches")
            case let v?: Text(v.rawValue).foregroundStyle(.red)
            case nil: Text("Not Checked").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
