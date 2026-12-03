# SKey

SKey là ứng dụng thanh menu macOS của SussyDev để chuyển giữa ABC và Telex đơn giản. Khi nguồn nhập đổi, màn hình hiện **V** hoặc **E**. Trong bảng cài đặt, bạn có thể đổi màu nền thông báo, chọn chế độ sáng/tối và đặt ảnh riêng cho từng ngôn ngữ.

SKey dùng nguồn nhập tích hợp của macOS. Ứng dụng chuyển nguồn nhập qua API hệ thống và hiển thị trạng thái macOS đang báo.

## Sử dụng

- Mở **SKey.app** rồi chọn **Tiếng Việt** hoặc **Tiếng Anh** từ biểu tượng thanh menu.
- Để dùng `⌘⇧`, mở **Cài đặt SKey → Bật phím tắt** và cấp quyền **Giám sát đầu vào**. Sau đó nhấn rồi thả cả hai phím.
- Khi dùng một bộ gõ khác, hãy thoát bộ gõ đó trước để nguồn nhập được điều khiển nhất quán.

## Build

Cần macOS 12 trở lên và Xcode Command Line Tools. Build tạo gói Universal cho Apple Silicon và Intel.

```sh
./build.sh
build/SKey.app/Contents/MacOS/SKey --self-test
```

Mã nguồn sử dụng [AGPL-3.0-only](LICENSE). Biểu tượng thương hiệu là tài sản của SussyDev.
