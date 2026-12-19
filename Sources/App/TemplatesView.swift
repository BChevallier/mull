import JournalCore
import SwiftUI

/// The default fields per media type and for sessions, edited like the pane (×, +,
/// double-click a prompt). Changes apply to future items only and are saved right away.
struct TemplatesView: View {
  let journal: Journal
  let close: () -> Void
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var inset: CGFloat { sizeClass == .compact ? 18 : 28 }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Templates").font(Theme.serif(30))
        Spacer()
        Button("Done", action: close).buttonStyle(GoldButtonStyle())
          .keyboardShortcut(.cancelAction)
      }
      .padding(inset)
      Text("What new items ask you, per kind. Changes apply to items you add from now on.")
        .font(Theme.sans(13)).foregroundStyle(Theme.muted)
        .padding(.horizontal, inset).padding(.bottom, 16)
      ScrollView {
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
          spacing: 16
        ) {
          // A series asks what its episodes ask: the Series card below.
          ForEach(MediaType.ordered.filter { $0 != .series }, id: \.self) { type in
            TemplateCard(
              title: Theme.pluralName(for: type),
              colour: Theme.colour(for: type), medium: type, journal: journal,
              fields: (try? journal.template(for: type).fields) ?? [],
              isCustom: (try? journal.hasOwnTemplate(for: type)) ?? false,
              save: { try? journal.makeDefault(Reflection(fields: $0), for: type) },
              reset: { try? journal.resetTemplate(for: type) })
          }
          TemplateCard(
            title: Theme.pluralName(for: .series), colour: Theme.colour(for: .series),
            medium: .series, journal: journal,
            fields: (try? journal.episodeTemplate().fields) ?? [],
            isCustom: (try? journal.hasOwnEpisodeTemplate()) ?? false,
            save: { try? journal.makeEpisodeDefault(Reflection(fields: $0)) },
            reset: { try? journal.resetEpisodeTemplate() })
        }
        .padding(.horizontal, inset).padding(.bottom, inset)
      }
    }
    #if os(macOS)
      .frame(minWidth: 560, minHeight: 420)
    #endif
    .background(Theme.background)
    .foregroundStyle(Theme.ink)
    .preferredColorScheme(.dark)
  }
}

/// One media type's default fields. Every change is saved straight away.
struct TemplateCard: View {
  let title: String
  let colour: Color
  /// The medium whose colour the dot changes.
  var medium: MediaType? = nil
  var journal: Journal? = nil
  let fields: [ReflectionField]
  let isCustom: Bool
  let save: ([ReflectionField]) -> Void
  let reset: () -> Void

  @State private var choosingColour = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if let medium, let journal {
          Button {
            choosingColour = true
          } label: {
            Circle().fill(colour).frame(width: 12, height: 12)
              .frame(width: 22, height: 22).contentShape(Circle())
          }
          .buttonStyle(.plain)
          .help(Text("Change the colour"))
          .popover(isPresented: $choosingColour) {
            ColourPalette(journal: journal, medium: medium)
              .presentationCompactAdaptation(.popover)
          }
        } else {
          Circle().fill(colour).frame(width: 8, height: 8)
        }
        Text(title).font(Theme.sans(16, .bold))
        Spacer()
        if isCustom {
          Button("Reset to built-in", action: reset).buttonStyle(.plain)
            .font(Theme.sans(12)).foregroundStyle(Theme.faint)
        }
      }
      ForEach(fields) { field in
        TemplateFieldRow(
          title: field.prompt ?? defaultPrompt(field.kind),
          removal: RemovalRule.removal(forTemplateField: field),
          rename: { rename(field.id, to: $0) },
          remove: { save(fields.filter { $0.id != field.id }) })
      }
      HStack(spacing: 14) {
        Button("+ Takeaway") { add(.takeaway) }
        if !fields.contains(where: { $0.kind == .connection }) {
          Button("+ Connection") { add(.connection) }
        }
        if !fields.contains(where: { $0.kind == .review }) {
          Button("+ Review") { add(.review) }
        }
        Button("+ Own question") { add(.custom, prompt: String(localized: "Your question")) }
      }
      .buttonStyle(.plain).font(Theme.sans(12)).foregroundStyle(Theme.muted)
    }
    .padding(18)
    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
  }

  /// Takeaways, connection, review, own questions: each lands in its place.
  private func add(_ kind: FieldKind, prompt: String? = nil) {
    var reflection = Reflection(fields: fields)
    reflection.addField(kind, prompt: prompt)
    save(reflection.fields)
  }

  private func rename(_ id: UUID, to name: String) {
    save(
      fields.map { field in
        guard field.id == id else { return field }
        var renamed = field
        renamed.prompt = TypedInput.prompt(name, default: defaultPrompt(field.kind))
        return renamed
      })
  }

  private func defaultPrompt(_ kind: FieldKind) -> String {
    switch kind {
    case .takeaway: String(localized: "Takeaway")
    case .connection: String(localized: "How does this connect to something you already know?")
    case .review: String(localized: "Review")
    case .custom: String(localized: "Your question")
    }
  }
}

/// One template field: double-click to rename, × on hover (hold when it has its own prompt).
struct TemplateFieldRow: View {
  let title: String
  let removal: Removal
  let rename: (String) -> Void
  let remove: () -> Void
  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 8) {
      EditableText(value: title, placeholder: "", font: Theme.sans(14), commit: rename)
      Spacer(minLength: 4)
      RemoveButton(removal: removal, isHovered: isHovered, action: remove)
    }
    .padding(.vertical, 8)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
  }
}

/// A small grid of swatches for one medium. Taking another medium's colour swaps the two, so
/// no two media ever share one.
struct ColourPalette: View {
  let journal: Journal
  let medium: MediaType

  var body: some View {
    let colours = (try? journal.mediaColours()) ?? MediaColours.defaults
    let current = colours[medium]
    VStack(alignment: .leading, spacing: 12) {
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 10), count: 5), spacing: 10)
      {
        ForEach(MediaColours.palette, id: \.self) { hex in
          Button {
            try? journal.setColour(of: medium, to: hex)
            MediaColourState.shared.load(from: journal)
          } label: {
            Circle().fill(Theme.colour(hex: hex)).frame(width: 22, height: 22)
              .overlay {
                Circle().strokeBorder(Theme.ink, lineWidth: hex == current ? 2 : 0)
                  .padding(-3)
              }
              .frame(width: 26, height: 26).contentShape(Circle())
          }
          .buttonStyle(.plain)
        }
      }
      HStack {
        Text("Taken colours swap").font(Theme.sans(11)).foregroundStyle(Theme.faint)
        Spacer()
        if current != MediaColours.defaults[medium] {
          Button("Reset") {
            try? journal.resetColour(of: medium)
            MediaColourState.shared.load(from: journal)
          }
          .buttonStyle(.plain).font(Theme.sans(12)).foregroundStyle(Theme.muted)
        }
      }
    }
    .padding(14)
    .frame(width: 200)
    .background(Theme.surface)
  }
}
