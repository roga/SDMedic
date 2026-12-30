import Foundation

enum Job: String, CaseIterable, Identifiable, Codable {
  case copyRepair, quick, full, speed, backup, carve, verify, repair, capacity, restore, fat, exfat
  var id: String { rawValue }
  var writes: Bool { [.capacity, .repair, .restore, .fat, .exfat].contains(self) }
  var managed: Bool { [.copyRepair, .verify, .repair, .fat, .exfat].contains(self) }
  var title: String {
    switch self {
    case .copyRepair: return t("修復映像副本", "Repair image copy")
    case .quick: return t("快速檢測", "Quick scan")
    case .full: return t("完整讀取掃描", "Full read scan")
    case .speed: return t("讀取測速", "Read benchmark")
    case .backup: return t("建立救援映像", "Rescue image")
    case .carve: return t("檔案救援", "Recover files")
    case .verify: return t("檢查檔案系統", "Verify volume")
    case .repair: return t("修復並複查", "Repair and verify")
    case .capacity: return t("全卡容量與寫入驗證", "Capacity & write test")
    case .restore: return t("還原映像", "Restore image")
    case .fat: return t("重建為 FAT32", "Rebuild as FAT32")
    case .exfat: return t("重建為 exFAT", "Rebuild as exFAT")
    }
  }
  var hint: String {
    switch self {
    case .copyRepair:
      return t(
        "另存 IMG 副本，修復其中所有 FAT 與 exFAT 卷並複查。",
        "Repair and verify FAT and exFAT volumes on a new IMG copy.")
    case .quick: return t("均勻抽樣最多 128 個區塊。", "Sample up to 128 blocks across the media.")
    case .full:
      return t("逐區讀取，記錄速度、延遲與失敗位置。", "Read every block and locate slow or unreadable regions.")
    case .speed: return t("測量循序及隨機讀取速度。", "Measure sequential and random reads.")
    case .backup:
      return t(
        "先複製可讀區域，再重試失敗磁區。選擇同一資料夾續傳。",
        "Copy readable blocks first, then retry bad sectors. Reselect the folder to resume.")
    case .carve:
      return t(
        "從映像搜尋 JPEG、PNG 與 PDF。可能包含不完整檔案。",
        "Carve JPEG, PNG and PDF from an image. Results may be incomplete.")
    case .verify: return t("使用 macOS 檢查 FAT 或 exFAT。", "Check FAT or exFAT with macOS.")
    case .repair: return t("修改所選分割區的檔案系統，請先備份。", "Modifies the selected filesystem. Back up first.")
    case .capacity:
      return t(
        "清除全卡。隨機寫入測速，再循序寫滿並逐區比對。完成後須格式化。",
        "Erases all data. Random writes, full write and readback. Reformat afterwards.")
    case .restore:
      return t(
        "用同容量 IMG 覆寫整張卡，再逐區驗證。", "Overwrite the entire card with an equal-sized IMG and verify.")
    case .fat, .exfat:
      return t("刪除所有分割區，建立單一 MBR 分割區。", "Delete all partitions and create a single MBR volume.")
    }
  }
}
