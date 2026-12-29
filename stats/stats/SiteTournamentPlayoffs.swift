import SwiftUI

private let trophyGold = Color(red: 1, green: 0.86, blue: 0.5)

private struct CourtLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 0.42
        let court = CGRect(x: rect.width * 0.62, y: rect.height * 0.38 - width, width: width, height: 2 * width)
        path.addRect(court)
        path.move(to: CGPoint(x: court.minX, y: court.midY))
        path.addLine(to: CGPoint(x: court.maxX, y: court.midY))
        return path
    }
}

struct TournamentStageBanner: View {
    let card: TournamentCard
    private var finals: Bool { card.phase == 3 }
    private var ink: Color { finals ? trophyGold : Color(red: 0.78, green: 1, blue: 0.54) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("\(card.stage) · \(card.played)/10 games")
                .font(.caption.bold()).tracking(1).textCase(.uppercase).foregroundStyle(ink)
            Text(card.name).font(.title.bold())
            Text([card.day, card.location].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline)
            if card.phase < 2 { Text("8 players · 2 nets · 5 games each · All to 21").font(.subheadline) }
            if card.pot > 0 {
                Text("$\(card.buyIn) buy-in · $\(card.pot) pot · $\(card.prize) per winner").font(.subheadline)
            }
            HStack(alignment: .top, spacing: 6) {
                ForEach(Array(["Pools", "Draft", "Semis", "Finals"].enumerated()), id: \.offset) { index, label in
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(index <= card.phase ? ink : Color.white.opacity(0.25)).frame(height: 4)
                        Text(label).font(.caption.bold()).foregroundStyle(index <= card.phase ? ink : Color.white.opacity(0.85))
                    }
                }
            }.padding(.top, 8)
            if !card.champions.isEmpty {
                Label(card.champions.joined(separator: " & "), systemImage: "trophy.fill")
                    .font(.title3.bold()).foregroundStyle(ink).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white).padding(18)
        .background {
            LinearGradient(colors: [Color(red: 0.04, green: 0.18, blue: 0.2),
                                    finals ? Color(red: 0.36, green: 0.27, blue: 0.14) : Color(red: 0.06, green: 0.42, blue: 0.37)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
            CourtLines().stroke(.white.opacity(0.13), lineWidth: 2).rotationEffect(.degrees(29))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct TournamentPlayoffFace: View {
    let card: TournamentCard
    let game: TournamentCard.Match
    private var championship: Bool { game.key == "title" }
    private var ink: Color {
        if championship { return trophyGold }
        return game.round == 5 ? Color(red: 1, green: 0.75, blue: 0.63) : Color(red: 0.54, green: 0.96, blue: 0.84)
    }
    private var dark: Color { Color(red: 0.06, green: 0.12, blue: 0.18) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if championship { Image(systemName: "trophy.fill") }
                Text(game.title).font(championship ? .title2.bold() : .headline)
                Spacer()
                Text("Net \(game.net)").textCase(.uppercase).font(.caption.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(.white.opacity(0.1), in: Capsule())
            }.foregroundStyle(ink)
            side(game.left, score: game.a, opposing: game.b)
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            side(game.right, score: game.b, opposing: game.a)
            if game.round == 4, let a = game.a, let b = game.b {
                Text((a > b ? game.left : game.right).joined(separator: " & ") + " → Finals")
                    .font(.caption.bold()).foregroundStyle(ink)
            }
        }
        .padding(16).foregroundStyle(.white)
        .background {
            dark
            LinearGradient(colors: [ink.opacity(championship ? 0.28 : 0.14), .clear], startPoint: .topTrailing, endPoint: .bottomLeading)
            if championship { CourtLines().stroke(.white.opacity(0.1), lineWidth: 2).rotationEffect(.degrees(29)) }
        }
        .overlay(alignment: .top) { Rectangle().fill(ink).frame(height: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func side(_ players: [String], score: Int?, opposing: Int?) -> some View {
        let won = (score ?? 0) > (opposing ?? 0)
        return HStack(spacing: 10) {
            if let number = card.teamNumber(players) {
                Text("\(number)").font(.caption.bold()).foregroundStyle(ink)
                    .frame(minWidth: 24, minHeight: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.25)))
                    .accessibilityLabel("Team \(number)")
            }
            Text(players.joined(separator: " & ")).font(championship ? .title3.bold() : .headline)
                .foregroundStyle(won ? ink : .white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(score.map { String($0) } ?? "–").font(.title2.bold()).monospacedDigit()
                .foregroundStyle(won ? dark : .white)
                .padding(6).frame(minWidth: 48, minHeight: 42)
                .background(won ? ink : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityElement(children: .combine)
    }
}
