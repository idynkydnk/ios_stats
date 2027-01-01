import SwiftUI
import Combine

enum SiteAddFormScrollAnchor: Hashable {
    case gameTabs
}

/// Keep the game tabs visible for the first field, then let later fields move
/// the header offscreen to leave room for their suggestions.
struct SiteAddFormScrollView<Field: Hashable, Content: View>: View {
    @Environment(\.siteAppearance) private var appearance

    var focused: Field?
    var firstField: Field
    var header: AnyView?
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        content
                        // Let fields near the end of a short form reach the top too.
                        if focused != nil {
                            Color.clear.frame(height: max(0, geometry.size.height - 70))
                        }
                    }
                }
                .background(appearance.background)
                .scrollDismissesKeyboard(.interactively)
                .task(id: focused) {
                    guard let focused else { return }
                    // Allow the newly selected field's suggestions to lay out first.
                    do { try await Task.sleep(for: .milliseconds(60)) }
                    catch { return }
                    scrollToFocused(focused, using: proxy)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    // Re-align after keyboard avoidance finishes resizing the form.
                    if let focused {
                        scrollToFocused(focused, using: proxy)
                    }
                }
            }
        }
    }

    private func scrollToFocused(_ field: Field, using proxy: ScrollViewProxy) {
        if header != nil && field == firstField {
            // Switching game tabs opens suggestions without sliding the tabs away.
            proxy.scrollTo(SiteAddFormScrollAnchor.gameTabs, anchor: .top)
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(field, anchor: .top)
            }
        }
    }
}

enum SiteAddAccent {
    // Existing call sites inherit the selected app accent.
    static var orange: Color { Color.accentColor }
}

struct SiteGameTimeRow: View {
    @Binding var time: SiteGameTime
    let original: String?
    let dismissKeyboard: () -> Void
    @State private var openedAt = Date()

    var body: some View {
        let displayed = time.selected ?? DoublesGame.parseDate(original)
        DisclosureGroup(isExpanded: $time.expanded) {
            VStack(spacing: 8) {
                DatePicker("Game date and time", selection: Binding(
                    get: { displayed ?? openedAt },
                    set: { time.selected = $0 }
                ), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .datePickerStyle(.compact)
                HStack {
                    Button("Yesterday") { time.yesterday(from: displayed ?? openedAt) }
                    Spacer()
                    Button(original == nil ? "Use current time" : "Restore original") {
                        time = SiteGameTime()
                    }
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 6)
        } label: {
            Label {
                Text(displayed?.formatted(date: .abbreviated, time: .shortened) ?? "Game time · Now")
            } icon: {
                Image(systemName: "clock")
            }
            .foregroundStyle(time.selected == nil ? Color.secondary : Color.accentColor)
        }
        .font(.subheadline)
        .onChange(of: time.expanded) { _, expanded in
            if expanded {
                openedAt = Date()
                dismissKeyboard()
            }
        }
    }
}

func sitePromote(_ names: [String], in list: inout [String]) {
    var front: [String] = []
    var seen = Set<String>()
    for raw in names {
        let n = raw.trimmingCharacters(in: .whitespaces)
        let key = n.lowercased()
        guard !n.isEmpty, seen.insert(key).inserted else { continue }
        front.append(n)
    }
    let rest = list.filter { name in
        !front.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }
    list = front + rest
}

func siteFilterPlayers(_ all: [String], query: String, excluding: [String], limit: Int = 8) -> [String] {
    let taken = Set(excluding.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
    let available = all.filter { !taken.contains($0.lowercased()) }
    return Array(siteMatchingSuggestions(available, query: query).prefix(limit))
}

func siteIsToday(_ date: Date) -> Bool {
    Calendar.current.isDateInToday(date)
}

private func siteLastGameLocationKey() -> String {
    let username = SiteAuthManager.shared.username?.lowercased() ?? "default"
    return "com.kt.stats.lastGameLocation.\(username)"
}

func siteLastGameLocation() -> String {
    if let last = UserDefaults.standard.string(forKey: siteLastGameLocationKey()), !last.isEmpty { return last }
    if SiteAuthManager.shared.username?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tyler" {
        return "The Oasis"
    }
    return ""
}

func siteRememberGameLocation(_ location: String) {
    let clean = location.trimmingCharacters(in: .whitespacesAndNewlines)
    UserDefaults.standard.set(clean, forKey: siteLastGameLocationKey())
}

struct SiteAddTextRow<Field: Hashable>: View {
    @Environment(\.siteAppearance) private var appearance

    var label: String
    @Binding var text: String
    var field: Field
    var focus: FocusState<Field?>.Binding
    var keyboard: UIKeyboardType = .default
    var submit: SubmitLabel = .next
    var onSubmit: () -> Void
    var onFocus: () -> Void = {}
    var wraps = false

    var body: some View {
        let isFocused = focus.wrappedValue == field
        ZStack(alignment: .trailing) {
            TextField(label, text: $text, axis: wraps ? .vertical : .horizontal)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .submitLabel(submit)
                .focused(focus, equals: field)
                .onSubmit(onSubmit)
                .onChange(of: focus.wrappedValue) { _, new in
                    if new == field { onFocus() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .padding(.trailing, 28)
                .background(RoundedRectangle(cornerRadius: appearance.style.radius(10)).fill(Color(.secondarySystemFill)))
                .overlay(
                    RoundedRectangle(cornerRadius: appearance.style.radius(10))
                        .stroke(isFocused ? SiteAddAccent.orange : Color.clear, lineWidth: 2)
                )
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 10)
            }
        }
        .id(field)
    }
}

/// Paragraph input shared by game comments and AI prompts.
struct SiteParagraphField: View {
    @Environment(\.siteAppearance) private var appearance

    var placeholder: String
    @Binding var text: String

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(5...10)
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled(false)
            .keyboardType(.default)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: appearance.style.radius(10)).fill(Color(.secondarySystemFill)))
    }
}

struct SiteAddCommentRow<Field: Hashable>: View {
    @Environment(\.siteAppearance) private var appearance

    @Binding var text: String
    var field: Field
    var focus: FocusState<Field?>.Binding

    var body: some View {
        SiteParagraphField(placeholder: "Comment (optional)", text: $text)
            .focused(focus, equals: field)
            .overlay(
                RoundedRectangle(cornerRadius: appearance.style.radius(10))
                    .stroke(focus.wrappedValue == field ? SiteAddAccent.orange : Color.clear, lineWidth: 2)
            )
            .id(field)
    }
}

struct SiteAddScoreRow<Field: Hashable>: View {
    @Environment(\.siteAppearance) private var appearance

    var label: String
    @Binding var value: Int?
    var field: Field
    var focus: FocusState<Field?>.Binding
    var submit: SubmitLabel = .next
    var onSubmit: () -> Void
    var onFocus: () -> Void = {}

    var body: some View {
        let isFocused = focus.wrappedValue == field
        let scoreString = Binding(
            get: { value.map { "\($0)" } ?? "" },
            set: { new in
                let digits = new.filter(\.isNumber)
                if digits.isEmpty { value = nil }
                else if let n = Int(digits), n >= 0, n <= 99 { value = n }
            }
        )
        ZStack(alignment: .trailing) {
            TextField(label, text: scoreString)
                .keyboardType(.numberPad)
                .submitLabel(submit)
                .focused(focus, equals: field)
                .onSubmit(onSubmit)
                .onChange(of: focus.wrappedValue) { _, new in
                    if new == field { onFocus() }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .padding(.trailing, 28)
                .background(RoundedRectangle(cornerRadius: appearance.style.radius(10)).fill(Color(.secondarySystemFill)))
                .overlay(
                    RoundedRectangle(cornerRadius: appearance.style.radius(10))
                        .stroke(isFocused ? SiteAddAccent.orange : Color.clear, lineWidth: 2)
                )
            if value != nil {
                Button { value = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 10)
            }
        }
        .id(field)
    }
}

struct SiteAddSuggestionList: View {
    @Environment(\.siteAppearance) private var appearance

    var names: [String]
    var onPick: (String) -> Void

    var body: some View {
        if !names.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    Button {
                        onPick(name)
                    } label: {
                        Text(name)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if index < names.count - 1 {
                        Divider()
                    }
                }
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(10)))
        }
    }
}

struct SiteAddScoreChips: View {
    @Environment(\.siteAppearance) private var appearance

    var scores: [Int]
    var selected: Int?
    var onPick: (Int) -> Void

    var body: some View {
        if !scores.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(scores, id: \.self) { s in
                        Button {
                            onPick(s)
                        } label: {
                            Text("\(s)")
                                .font(.headline)
                                .foregroundStyle(selected == s ? appearance.onAccent : Color.primary)
                                .frame(minWidth: 44)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(selected == s ? SiteAddAccent.orange : Color(.secondarySystemFill))
                                .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(10)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct SiteBackgroundStatusBanner: View {
    @Environment(\.siteAppearance) private var appearance
    var text: String
    var detail: String? = nil
    var isBusy = false
    var isError = false
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isBusy { ProgressView().tint(.green) }
            VStack(alignment: .leading, spacing: 4) {
                Text(text).font(.subheadline.weight(.semibold))
                if let detail { Text(detail).font(.caption).lineLimit(3) }
                if let actionTitle, let onAction {
                    Button(actionTitle, action: onAction).font(.subheadline.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button(action: onDismiss) { Image(systemName: "xmark") }
                    .accessibilityLabel("Dismiss status")
            }
        }
        .foregroundStyle(isError ? Color.red : Color.green)
        .padding(10)
        .background((isError ? Color.red : Color.green).opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(10)))
    }
}

struct SiteAddBanner: View {
    var text: String
    var isError = false

    var body: some View {
        SiteBackgroundStatusBanner(text: text, isError: isError)
    }
}

struct SiteAddActionButton: View {
    @Environment(\.siteAppearance) private var appearance

    var title: String
    var filled: Bool = false
    var disabled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(filled ? SiteAddAccent.orange : Color(.secondarySystemFill))
                .foregroundStyle(filled ? appearance.onAccent : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: appearance.style.radius(10)))
        }
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}

struct SitePlayerAvatar: View {
    @Environment(\.sharedStats) private var shared
    @ObservedObject private var auth = SiteAuthManager.shared
    var name: String
    var size: CGFloat = 72
    var photoUrl: String?
    @State private var photoRevision = UUID()

    private var imageURL: URL? {
        // Personal photos must use the URL returned for that account, never a
        // public lookup that might resolve a different player with the same name.
        let url = shared != nil || (auth.isPrivate && !auth.isPreviewing)
            ? SitePublicLink.absolute(photoUrl)
            : SitePublicLink.faceThumb(name: name, size: Int(size * 3))
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "v", value: photoRevision.uuidString)]
        return components.url
    }

    var body: some View {
        AsyncImage(url: imageURL) { phase in
            switch phase {
            case .success(let img):
                img.resizable().scaledToFill()
            default:
                Circle().fill(Color.gray.opacity(0.3))
                    .overlay(Text(String(name.prefix(1))).font(.headline))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .onAppear { photoRevision = UUID() }
    }
}
