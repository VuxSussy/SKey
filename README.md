# SKey

SKey là bộ gõ Telex độc lập cho macOS của SussyDev. SKey xử lý phím bằng bộ gõ viết bằng Swift, chuyển Anh/Việt bằng `⌘⇧` và hiển thị thông báo V/E.

## Cài đặt

Mở DMG và kéo **SKey.app** vào **Applications**. Mở SKey từ Applications rồi thực hiện các bước sau.

1. Chọn bố cục bàn phím ABC trong menu nguồn nhập của macOS. SKey xử lý Telex trên các phím chữ của bố cục bàn phím.
2. Vào **Cài đặt SKey → Phím tắt → Yêu cầu quyền Trợ năng** và bật quyền cho SKey. Nếu macOS yêu cầu thêm Giám sát đầu vào, bật quyền đó rồi mở lại SKey.
3. Chọn **Tiếng Việt** từ menu SKey hoặc nhấn rồi thả `⌘⇧`. Chế độ Anh cho phím đi qua nguyên trạng.

SKey hỗ trợ Telex, chẳng hạn `dd` → **đ**, `Hayx` → **Hãy** và `Tieengs Vieetj` → **Tiếng Việt**. Bộ gõ giữ từ đang nhập trong bộ nhớ, xóa bộ đệm khi đổi chế độ hoặc vị trí nhập và chỉ sửa đoạn cuối thay đổi.

## Tùy chỉnh

- **Giao diện** có chế độ sáng, tối hoặc theo hệ thống, bảng màu dựng sẵn và bảng màu cá nhân.
- **Thông báo** cho phép chọn kiểu hiển thị, vị trí, kích thước, thời gian hiện và hiệu ứng.
- **Biểu tượng** cho phép dùng ảnh riêng hoặc chữ trên thanh menu, cùng ảnh và nhãn riêng cho từng ngôn ngữ.
- **Xem trước** cập nhật khi bạn chỉnh. Nút **Thử trên màn hình** hiện thông báo mẫu mà không đổi chế độ gõ.

## Build

Cần macOS 12 trở lên và Xcode Command Line Tools. Bản build Universal chạy trên Apple Silicon và Intel.

```sh
./build.sh
build/SKey.app/Contents/MacOS/SKey --self-test
```

Quá trình thiết kế tham khảo luồng nhận sự kiện và gửi Unicode của [EVKey](https://github.com/lamquangminh/EVKey) qua phân tích tĩnh bằng REA. Mã Swift, dữ liệu Telex và gói ứng dụng SKey tự triển khai và tự build được.

Mã nguồn SKey dùng [AGPL-3.0-only](LICENSE). Biểu tượng thương hiệu là tài sản của SussyDev.
