import SwiftUI

// Звание преподавателя: всё до фамилии («ст. пр.», «доц.», «пр.-ст.», «асс.», «проф.»)
func rankOf(_ tch: String) -> String {
  let parts = tch.split(separator: " ")
  var r: [Substring] = []
  for p in parts {
    guard let c = p.first, c.isLowercase else { break }
    r.append(p)
  }
  return r.isEmpty ? "без звания" : r.joined(separator: " ")
}

struct NItem: Identifiable {
  let id: String, date: Date, p: String, time: String, s: String, t: String, tch: String
}

// Шторка пропусков: сколько всего, лекции и практики, по званию, и все даты
struct NkiSheet: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) private var dismiss
  @State private var ask: NItem? = nil

  var items: [NItem] {
    store.nki.compactMap { k, v in
      guard let d = pd(String(k.prefix(10))) else { return nil }
      return NItem(id: k, date: d, p: v["p"] ?? "", time: v["time"] ?? "", s: v["s"] ?? "", t: v["t"] ?? "", tch: v["tch"] ?? "")
    }.sorted { a, b in a.date != b.date ? a.date > b.date : a.time > b.time }
  }

  var body: some View {
    let list = items
    let lec = list.filter { $0.t == "lec" }.count, prac = list.filter { $0.t == "prac" }.count
    let other = list.count - lec - prac
    let ranks = rankCounts(list)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          // Итог
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(list.count)").font(.m(52, 700)).foregroundColor(list.isEmpty ? C.muted : C.warn)
            Text(plural(list.count, "пропуск", "пропуска", "пропусков") + " · \(list.count * 2) ч").font(.b(15)).foregroundColor(C.muted)
          }
          if list.isEmpty {
            Text("Пропусков нет. Чтобы отметить «н», зажми пару в расписании и выбери «Отметить «н»».")
              .font(.b(15)).foregroundColor(C.muted)
          } else {
            HStack(spacing: 10) {
              stat("Лекции", lec)
              stat("Практики", prac)
              if other > 0 { stat("Другое", other) }
            }
            VStack(alignment: .leading, spacing: 8) {
              Eyebrow(text: "По званию преподавателя")
              VStack(spacing: 0) {
                ForEach(Array(ranks.enumerated()), id: \.offset) { i, r in
                  HStack {
                    Text(r.0).font(.b(15, 500)).foregroundColor(C.fg)
                    Spacer()
                    Text("\(r.1) н · \(r.1 * 2) ч").font(.m(14, 600)).foregroundColor(C.warn)
                  }
                  .padding(.vertical, 11)
                  if i < ranks.count - 1 { Divider().overlay(C.line) }
                }
              }
              .padding(.horizontal, 14).card(16)
            }
            VStack(alignment: .leading, spacing: 8) {
              Eyebrow(text: "Даты")
              VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, n in
                  HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                      Text("\(dnum(n.date)) " + MON[mnum(n.date)]).font(.m(15, 700)).foregroundColor(C.fg)
                      Text(DSHORT[min(5, wd(n.date))] + (n.time.isEmpty ? "" : ", " + n.time)).font(.m(12)).foregroundColor(C.muted)
                    }
                    .frame(width: 70, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                      Text(n.s).font(.b(15, 500)).foregroundColor(C.fg).lineLimit(2)
                      Text(subline(n))
                        .font(.b(13)).foregroundColor(C.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button { Haptic.warn(); ask = n } label: {
                      Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundColor(C.muted).frame(width: 32, height: 32)
                    }.buttonStyle(Press(scale: 0.85))
                  }
                  .padding(.vertical, 10)
                  if i < list.count - 1 { Divider().overlay(C.line) }
                }
              }
              .padding(.horizontal, 14).card(16)
            }
          }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
      }
      .navigationTitle("Пропуски")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
    }
    .alert("Убрать «н»?", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { n in
      Button("Убрать", role: .destructive) { withAnimation { store.removeN(n.id) } }
      Button("Отмена", role: .cancel) {}
    } message: { n in Text(n.s + ", \(dnum(n.date)) " + MONF[mnum(n.date)]) }
    .sheetLook([.large])
  }

  func subline(_ n: NItem) -> String {
    let kind: String
    switch n.t {
    case "lec": kind = "лекция"
    case "prac": kind = "практика"
    case "mix": kind = "лек/прак"
    default: kind = (KINDS[n.t] ?? "").lowercased()
    }
    return [kind, n.tch].filter { !$0.isEmpty }.joined(separator: " · ")
  }

  func rankCounts(_ list: [NItem]) -> [(String, Int)] {
    var m: [String: Int] = [:]
    for n in list { m[rankOf(n.tch), default: 0] += 1 }
    return m.map { ($0.key, $0.value) }.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0 < b.0 }
  }

  func stat(_ t: String, _ n: Int) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(t).font(.b(13)).foregroundColor(C.muted)
      Text("\(n)").font(.m(26, 700)).foregroundColor(C.fg)
      Text("\(n * 2) ч").font(.m(12)).foregroundColor(C.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14).card(16)
  }
}
