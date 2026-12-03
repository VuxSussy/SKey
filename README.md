# SKey

SKey dùng bộ gõ của [EVKey 3.3.8](https://github.com/lamquangminh/EVKey), với bảng tùy chỉnh SussyDev và thông báo V/E khi đổi chế độ.

## Build trên máy

Cần macOS 12 trở lên, Xcode Command Line Tools, Python 3 và bản EVKey 3.3.8 Universal do bạn cung cấp. Công cụ kiểm tra SHA-256 của tệp thực thi trước khi tích hợp.

```sh
python3 build.py /Applications/EVKey.app
open build/SKey.app
```

Đường dẫn trong ví dụ trỏ tới gói EVKey gốc đã cài trên máy. Gói tạo ra chạy trên Apple Silicon và Intel, được ký ad hoc để dùng cục bộ. Có thể truyền `--brand-icon` với đường dẫn ảnh PNG vuông.

## Sử dụng

- Thoát các bộ gõ khác và chọn nguồn nhập ABC trên macOS trước khi mở SKey.
- Chọn **Tiếng Việt** hoặc **Tiếng Anh** từ menu SKey. Mở **Cài đặt SKey…** để tùy chỉnh giao diện, thông báo và biểu tượng. Mục **Cài đặt bộ gõ…** mở tùy chọn kiểu gõ và các tính năng của EVKey.
- Để dùng phím tắt mặc định `⌘⇧`, vào **Cài đặt SKey → Phím tắt → Yêu cầu quyền Trợ năng**, bật quyền cho đúng gói SKey rồi thoát và mở lại.

## Tùy chỉnh

- **Giao diện** có chế độ sáng, tối hoặc theo hệ thống, bốn bảng màu có sẵn và màu riêng cho giao diện cũng như từng ngôn ngữ. Bạn có thể đặt tên và lưu phối màu để dùng lại.
- **Thông báo** cho phép chọn ba kiểu hiển thị, chỉnh vị trí, kích thước, thời gian hiện và hiệu ứng mờ dần hoặc tắt thông báo.
- **Biểu tượng** cho phép dùng ảnh riêng hoặc chữ trên thanh menu, chọn ảnh riêng trong thông báo và đặt nhãn cho từng ngôn ngữ.
- **Xem trước** cập nhật khi bạn chỉnh. Nút **Thử trên màn hình** hiện thông báo mẫu mà không đổi nguồn nhập.

## Giấy phép

Mã giao diện, tích hợp và công cụ build SKey dùng [AGPL-3.0-only](LICENSE). Bộ gõ EVKey thuộc về Lâm Quang Minh và được lấy từ gói đã cài trên máy người dùng. Repo và bản phát hành mã nguồn chỉ chứa phần mã SKey. Biểu tượng thương hiệu là tài sản của SussyDev.
