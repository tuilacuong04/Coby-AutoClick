# Coby AutoClick (iOS — ESign / KSign)

Bộ công cụ Auto Click có **overlay nổi kéo thả** hoạt động trên **iOS chưa Jailbreak** thông qua **ESign / KSign**:

- **`CobyAutoClick.dylib`**: Thư viện động (không cần Jailbreak, không phụ thuộc CydiaSubstrate) để inject trực tiếp vào file `.ipa` của app/game bạn muốn auto-click.
- **`CobyAutoClickDemo.ipa`**: Ứng dụng mẫu đã tích hợp sẵn `CobyAutoClick.dylib` để bạn ký và test thử ngay trên máy.

## Tính năng chính
- Thanh điều khiển nổi (`UIWindow` xuyên chạm — không cản thao tác app bên dưới).
- Kéo thả tự do nhiều điểm click (`+` / `−`, tối đa 20 điểm), hỗ trợ cả màn hình dọc & ngang.
- Tùy chỉnh tốc độ click (`30ms – 2000ms`), thời gian giữ chạm (`15ms – 300ms`).
- Chế độ **Ngẫu nhiên (Anti-Detect)**: dao động `±ms` và `±4px`.
- Chế độ **Tuần tự** (1 → 2 → 3) hoặc **Đồng thời**, tùy chọn số vòng lặp (`∞`, `50`, `200`, `1000`).
- Thu gọn thành nút nổi tròn nhỏ gọn, tự động lưu tọa độ theo từng ứng dụng.

## Cách cài đặt & sử dụng với ESign / KSign

### 1. Test nhanh với `CobyAutoClickDemo.ipa`
1. Tải `CobyAutoClickDemo.ipa` từ mục **Releases**.
2. Nhập vào **ESign** hoặc **KSign** → **Ký (Signature)** → **Cài đặt**.
3. Mở app **Coby AutoClick**, kéo tâm mục tiêu đặt lên các nút `Mục tiêu A/B/C` rồi bấm **▶**.

### 2. Inject `CobyAutoClick.dylib` vào App / Game khác
1. Tải `CobyAutoClick.dylib` từ mục **Releases** và nhập vào **ESign / KSign**.
2. Chọn file `.ipa` của app/game bạn muốn auto-click → bấm **Ký (Signature)**.
3. Chọn **Thêm thư viện (Add Library / Inject Dylib)** → chọn `CobyAutoClick.dylib`.
4. Ký và cài đặt lại app/game. Khi mở lên, thanh nổi **Coby AutoClick** sẽ tự động hiện ra!

## Build tự động trên Codemagic (macOS)
Repo đã cấu hình sẵn `codemagic.yaml` (dùng runner `mac_mini_m2` + Xcode mới nhất):
1. Đăng nhập [codemagic.io](https://codemagic.io) bằng tài khoản GitHub.
2. Chọn **Add application** → chọn repo `tuilacuong04/Coby-AutoClick` → chọn **iOS App (via `codemagic.yaml`)**.
3. Bấm **Start new build** (chọn workflow `ios-autoclick-build`).
4. Sau ~1–2 phút, tải `CobyAutoClickDemo.ipa` và `CobyAutoClick.dylib` trực tiếp ở mục **Artifacts**.
