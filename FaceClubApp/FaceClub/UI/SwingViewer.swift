import SwiftUI

/// 스윙 하나를 3D 잔상으로: 위에 몇 번째·시각·임팩트·예측, ◀ ▶로 앞뒤 스윙 (일지에서 점을 눌렀을 때)
struct SwingViewer: View {
    @Environment(AppModel.self) private var m
    let list: [PSwing]
    @Binding var index: Int
    var height: CGFloat = 330

    var body: some View {
        if list.isEmpty {
            Text("스윙이 없어요").foregroundStyle(C.gray).frame(maxWidth: .infinity, minHeight: height)
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        let store = m.store
        let i = max(0, min(list.count - 1, index))
        let s = list[i]
        let k = FaceClass(s.imp)
        let masked = store.masked(s)
        // 이 스윙이 어디 소속인지 (계층 규칙: 들어간 화면은 위 단계를 머리에, D9)
        let cue = store.exp(s.exp)
        let owner = cue.map { e in ([store.problem(e.problem)?.title, e.text].compactMap { $0 }).joined(separator: " · ") } ?? "자유 연습"
        VStack(spacing: Space.card) {
            Text(owner).font(T.label).foregroundStyle(C.gray).lineLimit(1).frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                Button { index = i - 1 } label: { Image(systemName: "chevron.left").roundIcon() }.accessibilityLabel("이전 스윙").disabled(i == 0).opacity(i == 0 ? 0.3 : 1)
                Spacer()
                VStack(spacing: 2) {
                    Text("\(i + 1) / \(list.count) · " + Fmt.md(PracticeStore.day(s.t)) + " " + Fmt.hm(s.t)).font(T.label).foregroundStyle(C.gray).monospacedDigit()
                    if masked {
                        Label("숨긴 결과", systemImage: "eye.slash").font(T.cardTitle).foregroundStyle(C.gray)
                    } else {
                        HStack(spacing: 6) {
                            Text(Fmt.deg(s.imp)).font(T.date).foregroundStyle(k.color).fixedSize()
                            Text(k.name).font(T.cardTitle).foregroundStyle(k.color).fixedSize()
                            if let p = s.pred.flatMap(FaceClass.init(rawValue:)) {
                                Image(systemName: p == k ? "checkmark.circle.fill" : "xmark.circle").font(T.label).foregroundStyle(p == k ? C.green : C.gray)
                                    .accessibilityLabel(p == k ? "예측 맞음" : "예측 틀림")
                            }
                            if !masked {   // 별표 (연습 중 목록에서 옮김, 11/30)
                                Button { store.toggleStar(s.id) } label: {
                                    Image(systemName: (store.swing(s.id)?.star ?? s.star) ? "flag.fill" : "flag").font(T.body)   // 스윙 표시 (11/30)
                                        .foregroundStyle((store.swing(s.id)?.star ?? s.star) ? C.sky : C.gray)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("표시")
                            }
                            if !masked {   // 기준 스윙 핀 (레오 11/30 한 화면)
                                let isBase = store.data.set.base == s.id
                                Button { store.setBase(s.id) } label: {
                                    Image(systemName: isBase ? "pin.fill" : "pin").font(T.body).foregroundStyle(isBase ? C.gold : C.gray)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(isBase ? "기준 스윙 해제" : "기준 스윙으로")
                            }
                        }
                    }
                }
                Spacer()
                Button { index = i + 1 } label: { Image(systemName: "chevron.right").roundIcon() }.accessibilityLabel("다음 스윙").disabled(i >= list.count - 1).opacity(i >= list.count - 1 ? 0.3 : 1)
            }
            // 스윙 메모: 여기서 언제든 적고 고침 (레오 11/30 A). 넘길 때마다 그 스윙 것으로
            if masked {
                Text("연습을 마치면 볼 수 있어요").font(T.body).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            } else if let f = store.film(of: s) {
                GhostPanel(film: f, id: s.id, height: min(height, 300))   // 한 화면에 다 들어가게 (레오 11/30)
            } else {
                Text("3D 기록이 없는 스윙이에요").font(T.body).foregroundStyle(C.gray)
                    .frame(maxWidth: .infinity, minHeight: height).background(C.deep, in: RoundedRectangle(cornerRadius: 12))
            }
            // 스윙 메모: 맨 아래, 언제든 적고 고침 (레오 11/30). 넘길 때마다 그 스윙 것으로
            ExpMemoField(swingId: s.id, initial: store.swing(s.id)?.memo ?? s.memo).id(s.id)
        }
    }
}
