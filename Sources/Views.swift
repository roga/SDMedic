import Charts
import SwiftUI

enum Maintainer {
  static let name = "roga"
  static let website = URL(string: "https://roga.tw")!
  static var label: String { t("維護者", "Maintainer") }

  static var credits: NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let text = NSMutableAttributedString(string: label + "  ")
    text.append(NSAttributedString(string: name, attributes: [.link: website]))
    text.addAttributes([.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 13)],
                       range: NSRange(location: 0, length: text.length))
    return text
  }
}

let teal = Color(red: 0.01, green: 0.44, blue: 0.39)
let ink = Color(red: 0.09, green: 0.17, blue: 0.22)
let mist = Color(red: 0.95, green: 0.966, blue: 0.973)
let colors: [Color] = [Color.gray.opacity(0.18), teal, .orange, .red]
extension View {
  func panel() -> some View {
    padding(18).background(Color.white, in: RoundedRectangle(cornerRadius: 14)).overlay(
      RoundedRectangle(cornerRadius: 14).stroke(.gray.opacity(0.14)))
  }
}
struct Dashboard: View {
  @ObservedObject var m: Model
  @AppStorage("english") var en = false
  var titles: [String] {
    [
      t("裝置健檢", "Diagnostics"), t("備份與救援", "Recovery"), t("修復與重建", "Repair"),
      t("容量驗證", "Capacity test"), t("歷史報告", "History"), t("權限管理", "Permissions"),
    ]
  }
  let icons = [
    "waveform.path.ecg", "externaldrive.badge.plus", "wrench.and.screwdriver", "checkmark.seal",
    "clock.arrow.circlepath", "lock.shield",
  ]
  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      VStack(spacing: 0) {
        HStack {
          Text(titles[m.page]).font(.system(size: 24, weight: .bold))
          Spacer()
          if m.scanning {
            ProgressView().controlSize(.small)
          } else if m.page == 0 && !m.busy && m.selected?.image != true {
            PermissionSummary(p: m.permissions) { m.page = 5 }
          }
          Button(action: { m.refresh() }) { Image(systemName: "arrow.clockwise") }.disabled(
            m.busy || m.scanning)
          Menu {
            ForEach(m.disks) { d in Button(d.label + "  /  " + d.id) { m.select(d) } }
            Divider()
            Button(t("開啟映像…", "Open image…"), action: m.openImage)
          } label: {
            Text(m.selected?.label ?? t("選擇媒體", "Select media")).lineLimit(1)
          }
          .frame(width: 275).disabled(m.busy)
        }.padding(24)
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            if m.page == 5 {
              Permissions(m: m, p: m.permissions)
            } else if m.page == 4 {
              history
            } else if let d = m.selected {
              device(d)
              if let r = m.result { report(r) }
              if !m.busy { actions(d) }
            } else {
              empty
            }
          }.padding(.horizontal, 24).padding(.bottom, 30)
        }
      }.background(mist)
    }.frame(minWidth: 910, minHeight: 660).foregroundStyle(ink).tint(teal).preferredColorScheme(
      .light
    )
    .sheet(item: $m.pending) { j in confirm(j) }
    .sheet(item: $m.detail) { r in
      VStack(alignment: .leading, spacing: 18) {
        ScrollView {
          Text(r.summary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack {
          export(r)
          Spacer()
          Button(t("關閉", "Close")) { m.detail = nil }.keyboardShortcut(.defaultAction)
        }
      }.padding(24).frame(width: 570, height: 475)
    }
    .alert("SDMedic", isPresented: Binding(get: { !m.error.isEmpty }, set: { _ in m.error = "" })) {
      Button("OK") { m.error = "" }
    } message: {
      Text(m.error)
    }
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        Image(systemName: "cross.fill").font(.system(size: 19)).foregroundStyle(.white).frame(
          width: 35, height: 35
        ).background(teal, in: RoundedRectangle(cornerRadius: 10))
        Text("SDMedic").font(.system(size: 21, weight: .bold, design: .rounded))
      }.padding(.leading, 8).padding(.vertical, 25)
      ForEach(titles.indices, id: \.self) { i in
        Button {
          m.page = i
        } label: {
          HStack(spacing: 12) {
            Image(systemName: icons[i]).frame(width: 20)
            Text(titles[i]).fontWeight(.medium)
            Spacer()
            if i == 5 { PermissionBadge(p: m.permissions) }
          }.padding(12).foregroundStyle(m.page == i ? teal : ink).background(
            m.page == i ? teal.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9)
          ).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(m.busy)
      }
      Spacer()
      Button(action: m.openImage) { Label(t("開啟映像檔", "Open image"), systemImage: "doc.badge.plus") }
        .buttonStyle(.plain).disabled(m.busy).padding(10)
      Divider()
      HStack {
        Button(en ? "繁體中文" : "English") { en.toggle() }.buttonStyle(.plain)
        Spacer()
        Text("v1.1.1").foregroundStyle(.secondary)
      }.padding(.horizontal, 10).padding(.top, 8)
      HStack {
        Text(Maintainer.label).foregroundStyle(.secondary)
        Spacer()
        Link(destination: Maintainer.website) {
          HStack(spacing: 4) {
            Text(Maintainer.name).fontWeight(.medium)
            Image(systemName: "arrow.up.right").font(.caption2)
          }.foregroundStyle(teal)
        }.help(Maintainer.website.absoluteString)
      }.padding(10)
    }.padding(14).frame(width: 198).background(Color.white)
  }
  var empty: some View {
    VStack(spacing: 16) {
      Image(systemName: "sdcard").font(.system(size: 52)).foregroundStyle(teal)
      Text(t("請插入記憶卡或選擇映像檔", "Insert a memory card or open an image")).font(.title2.bold())
      Text(
        t(
          "只列出可移除的實體媒體。多張卡時，請從右上角選擇。",
          "Only removable physical media appear. Select one in the top right.")
      ).foregroundStyle(.secondary)
      Button(t("開啟 IMG", "Open IMG"), action: m.openImage).buttonStyle(.borderedProminent)
    }.frame(maxWidth: .infinity, minHeight: 360).panel()
  }
  func device(_ d: Disk) -> some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack(spacing: 15) {
        Image(systemName: d.image ? "doc.zipper" : "sdcard.fill").font(.system(size: 33))
          .foregroundStyle(teal)
        VStack(alignment: .leading, spacing: 5) {
          Text(d.name).font(.title3.bold()).lineLimit(1)
          Text(d.bus + "   /   " + d.id).font(.system(.caption, design: .monospaced)).lineLimit(1)
            .truncationMode(.middle)
        }
        Spacer()
        Text(bytes(d.size)).font(.system(size: 23, weight: .semibold, design: .rounded))
      }
      if !d.volumes.isEmpty {
        GeometryReader { g in
          HStack(spacing: 0) {
            ForEach(Array(d.volumes.enumerated()), id: \.offset) { i, v in
              Rectangle().fill(i % 2 == 0 ? teal : Color.cyan).frame(
                width: g.size.width * Double(v.size) / Double(d.size))
            }
          }
        }.frame(height: 6).background(mist).clipShape(Capsule())
        ForEach(d.volumes) { v in
          HStack {
            Text(v.id).font(.caption.monospaced())
            Text(v.name)
            Spacer()
            Text(v.format)
            Text(bytes(v.size)).frame(width: 88, alignment: .trailing)
          }
        }
        let unused = d.size - d.volumes.map(\.size).reduce(0, +)
        if unused > 16 * block {
          Text(t("分割區以外空間", "Outside partitions") + "   " + bytes(unused)).foregroundStyle(
            .secondary)
        }
      }
    }.panel()
  }
  @ViewBuilder func actions(_ d: Disk) -> some View {
    switch m.page {
    case 0:
      Text(t("唯讀檢測", "Read-only tests")).font(.headline)
      job(.quick)
      job(.full)
      job(.speed)
    case 1:
      if d.image {
        job(.carve)
      } else {
        job(.backup)
        Text(t("救援檔案請先建立 IMG，再從左下角開啟映像。", "Create an IMG first, then open it to recover files."))
        job(.restore)
      }
    case 2:
      if d.image {
        job(.copyRepair)
      } else {
        if !m.part.isEmpty {
          Picker(t("目標分割區", "Target volume"), selection: $m.part) {
            ForEach(d.volumes.filter(\.supported)) { v in
              Text("\(v.id)  \(v.name)  \(v.format)").tag(v.id)
            }
          }
          job(.verify)
          job(.repair)
        } else {
          Text(t("未找到支援的 FAT 或 exFAT 分割區。", "No supported FAT or exFAT volume."))
        }
        Text(t("整張卡 • 以下操作將清除所有資料", "Whole card • These operations erase all data"))
          .foregroundStyle(.red)
        job(.fat)
        job(.exfat)
      }
    default:
      job(.capacity)
      Text(
        t(
          "寫滿後才讀回，比對一致的數量不代表可安全使用的容量。",
          "Verification starts after the entire write. Matched bytes do not guarantee usable capacity."
        ))
    }
  }
  func job(_ j: Job) -> some View {
    HStack(spacing: 15) {
      Image(systemName: j.writes ? "exclamationmark.triangle" : "shield.lefthalf.filled")
        .foregroundStyle(j.writes ? Color.red : teal).font(.title2)
      VStack(alignment: .leading, spacing: 5) {
        Text(j.title).font(.headline)
        Text(j.hint).foregroundStyle(ink.opacity(0.76)).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Button(j.writes ? t("確認…", "Review…") : t("開始", "Start")) { m.prepare(j) }
        .buttonStyle(.borderedProminent).tint(j.writes ? .red : teal).controlSize(.large)
        .disabled(m.scanning || (j.writes && m.selected?.writable != true))
    }.panel()
  }
  func confirm(_ j: Job) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      Label(j.title, systemImage: "exclamationmark.triangle.fill").font(.title2.bold())
        .foregroundStyle(.red)
      Text(j.hint)
      if let d = m.selected {
        Text(d.label + "   /   " + (j == .repair ? m.part : d.id)).bold()
        ForEach(d.volumes) { v in Text("\(v.id)  \(v.name)  \(v.format)  \(bytes(v.size))") }
        if let url = m.input { Text(url.path) }
        Text(
          t("請確認已有其他備份。輸入裝置代號以繼續", "Confirm you have a backup. Type the disk ID to continue") + "  "
            + d.id)
        TextField(d.id, text: $m.phrase)
        HStack {
          Button(t("取消", "Cancel")) { m.pending = nil }.keyboardShortcut(.cancelAction)
          Spacer()
          Button(j.title) { m.begin(j) }.buttonStyle(.borderedProminent).tint(.red).disabled(
            m.phrase != d.id)
        }
      }
    }.padding(26).frame(width: 455)
  }
  func export(_ r: ResultRow) -> some View {
    Menu(t("匯出報告", "Export")) {
      ForEach(["JSON", "HTML", "PDF"], id: \.self) { s in Button(s) { m.save(r, s.lowercased()) } }
    }.frame(width: 110)
  }
  func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title2.monospacedDigit().bold())
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  func report(_ r: ResultRow) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(r.job.title).font(.headline)
        Text(r.phase).foregroundStyle(r.failed ? .red : teal)
        Spacer()
        if m.busy {
          Text("\(Int(r.progress*100))%")
          if m.active {
            Button(t("停止", "Stop")) {
              m.stop.cancel()
              m.stopping = true
            }.disabled(m.stopping)
          }
        } else {
          Text(r.status).foregroundStyle(r.risk >= 3 && r.risk <= 4 ? Color.red : teal)
          Button(t("詳細", "Details")) { m.detail = r }
          export(r)
        }
      }
      if m.busy { ProgressView(value: r.progress) }
      HStack {
        metric(t("讀取", "Read") + " MB/s", rate(r.read))
        metric(t("寫入", "Write") + " MB/s", rate(r.write))
        metric(t("延遲", "Slow"), String(r.slow))
        metric(t("錯誤", "Errors"), String(r.faults.count))
        metric(t("耗時", "Time"), "\(Int(r.elapsed)) s")
      }
      if [.full, .quick, .backup, .capacity, .restore].contains(r.job) {
        Canvas { ctx, size in
          let w = size.width / 40
          let h = size.height / 9
          for (i, v) in r.map.enumerated() {
            let rect = CGRect(
              x: Double(i % 40) * w, y: Double(i / 40) * h, width: w - 2, height: h - 2)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(colors[v]))
          }
        }.frame(height: 115)
        HStack {
          ForEach(0..<4) { i in
            Circle().fill(colors[i]).frame(width: 8, height: 8)
            Text(
              [t("未測", "Untested"), t("通過", "OK"), t("延遲 / 重試", "Slow / retry"), t("錯誤", "Error")][
                i]
            ).font(.caption)
          }
        }
      }
      if !r.writeSamples.isEmpty {
        Text(t("持續寫入", "Sustained writes") + " • MB/s").font(.caption)
        Chart(Array(r.writeSamples.enumerated()), id: \.offset) { i, speed in
          LineMark(x: .value("Segment", i), y: .value("MB/s", speed)).foregroundStyle(teal)
        }.frame(height: 88)
      }
      if !r.notes.isEmpty { Text(r.notes).lineLimit(6).textSelection(.enabled) }
      if r.accessDenied == true || (r.failed && r.notes.contains(Background.missing)) {
        Button(t("開啟權限管理", "Open Permissions")) { m.page = 5 }
      }
      if r.done && r.job == .backup {
        Text(t("備份時已卸載記憶卡，請重新插入後使用。", "The card was unmounted for backup. Reinsert it to use it."))
      }
      if !m.busy && r.job.writes && r.job != .repair {
        Text(
          t(
            "若媒體未掛載，請重新插入。容量驗證後需重新格式化。", "Reinsert unmounted media. Reformat after a capacity test."
          )
        ).foregroundStyle(.secondary)
      }
    }.panel()
  }
  var history: some View {
    VStack(alignment: .leading, spacing: 14) {
      let trend = m.rows.filter { $0.key == m.selected?.key && $0.done && $0.job == .full }.prefix(
        20)
      if !trend.isEmpty {
        Text(t("完整掃描趨勢 • 讀取 MB/s", "Full scans • Read MB/s")).font(.headline)
        Chart(Array(trend.reversed())) { r in
          LineMark(x: .value("Date", r.date), y: .value("MB/s", r.read)).symbol(.circle)
            .foregroundStyle(teal)
        }.frame(height: 135).panel()
        Text(
          t(
            "依裝置名稱、容量、卷 UUID 配對，無法保證是同一張卡。",
            "Matched by device name, size and volume UUID. Identity is approximate.")
        ).font(.caption)
      }
      if m.rows.isEmpty { Text(t("尚無檢測紀錄", "No reports yet")) }
      ForEach(m.rows) { r in
        Button {
          m.detail = r
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(r.name).bold()
              Text(r.date.formatted()).font(.caption)
            }
            Spacer()
            Text(r.job.title)
            Text(r.failed ? r.phase : r.status).foregroundStyle(r.failed ? Color.red : teal)
            Image(systemName: "chevron.right")
          }.contentShape(Rectangle()).panel()
        }.buttonStyle(.plain)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
