# SKey

![SKey, bộ gõ tiếng Việt cho macOS](resources/banner.png)

SKey là bộ gõ tiếng Việt độc lập cho macOS của VuxSussy. SKey hỗ trợ Telex và VNI, xử lý phím bằng bộ gõ viết bằng Swift, chuyển Anh/Việt bằng `⌘⇧` (hoặc phím tắt bạn chọn) và hiển thị thông báo khi đổi ngôn ngữ.

## Cài đặt

Mở DMG và kéo **SKey.app** vào **Applications**. Mở SKey từ Applications rồi thực hiện các bước sau.

1. Chọn bố cục bàn phím ABC trong menu nguồn nhập của macOS. SKey xử lý Telex trên các phím chữ của bố cục bàn phím.
2. Vào **Cài đặt SKey → Phím tắt → Yêu cầu quyền** và bật quyền Trợ năng cho SKey. SKey tự nhận quyền trong vài giây, không cần mở lại. Nếu SKey đã bật trong danh sách mà vẫn báo thiếu quyền (thường gặp sau khi cài bản mới), bấm **Sửa quyền** rồi bật lại SKey.
3. Chọn **Tiếng Việt** từ menu SKey hoặc nhấn rồi thả `⌘⇧`. Chế độ Anh cho phím đi qua nguyên trạng.

SKey hỗ trợ Telex, chẳng hạn `dd` → **đ**, `Hayx` → **Hãy**, `hoiw` → **hơi**, `nhw` → **như** và `Tieengs Vieetj` → **Tiếng Việt**, cùng VNI như `Tie61ng Vie65t`. Cách gõ giống EVKey: dấu mũ, móc và chữ đ gõ sau cũng được (`khongo` → **không**, `dadx` → **đã**, `nguwoif` → **người**), `z` chỉ xóa dấu thanh, và khi bật kiểm tra chính tả thì từ không thể là tiếng Việt như `focus`, `zoom` được giữ nguyên. Bộ gõ giữ từ đang nhập trong bộ nhớ, xóa bộ đệm khi đổi chế độ hoặc vị trí nhập và chỉ sửa đoạn cuối thay đổi. Lỡ bấm dấu cách hay dấu câu trước khi bỏ dấu thì xóa lùi rồi gõ phím dấu, từ trước sẽ được sửa. Trong máy ảo (Parallels, VMware Fusion, UTM, VirtualBox), máy khách chỉ nhận mã phím nên SKey dán phần chữ có dấu bằng ⌘V qua clipboard dùng chung như EVKey, rồi trả lại nội dung clipboard cũ sau khi bạn ngừng gõ; cần bật chia sẻ clipboard của máy ảo.

SKey tự hồi phục, không cần mở lại: khi macOS tắt bộ bắt phím, hoặc bộ bắt phím còn bật mà không nhận phím nữa (sau khi ngủ máy, đổi quyền), SKey dựng lại nó trong vài giây. Khi một ứng dụng khóa bàn phím (ô mật khẩu, Secure Keyboard Entry của Terminal hay iTerm) hoặc EVKey, OpenKey đang chạy cùng lúc, menu SKey ghi rõ lý do.

## Tùy chỉnh

- **Kiểu gõ**: Telex hoặc VNI, đặt dấu kiểu cũ (hòa, thủy) hoặc mới (hoà, thuỷ), kiểm tra chính tả, tự khôi phục từ sai chính tả, gõ `w` thành **ư**, sửa từ sau dấu cách, và ô gõ thử.
- **Phím tắt**: ghi bất kỳ tổ hợp nào như `⌃⇧`, `⌥⇧` hay `⌃Space`, kèm trạng thái quyền và nút sửa quyền.
- **Ứng dụng**: nhớ ngôn ngữ theo từng ứng dụng, luôn tiếng Việt, luôn tiếng Anh hoặc tắt SKey trong một ứng dụng, và chọn cách gửi phím (gửi từng phím cho terminal và app chat, chống gợi ý cho trình duyệt).
- **Giao diện** có chế độ sáng, tối hoặc theo hệ thống, bảng màu dựng sẵn, bảng màu cá nhân và ba mức mật độ bố cục.
- **Tự thiết kế thông báo**: chọn kiểu **Tự thiết kế** rồi bấm **Vẽ…** để mở trình vẽ. Vẽ tự do bằng bút, thêm đường thẳng, hình chữ nhật, hình tròn, chữ (tên ngôn ngữ hoặc chữ riêng cho từng ngôn ngữ), biểu tượng ngôn ngữ và ảnh riêng; kéo để di chuyển, đổi cỡ, xoay; chọn màu theo ngôn ngữ, màu nhấn hoặc màu riêng; cho từng lớp chỉ hiện ở tiếng Việt hay tiếng Anh. Lưu được nhiều mẫu, chọn mẫu riêng cho tiếng Việt và tiếng Anh, xuất ra tệp `.skeyhud` để chia sẻ và nhập mẫu của người khác. ⌘Z để hoàn tác.
- **Ảnh động và âm thanh**: phát một ảnh GIF (tối đa 3 MB) phía sau thông báo đổi ngôn ngữ, kèm âm thanh hệ thống hoặc âm thanh riêng (tối đa 6 giây) và chỉnh âm lượng. `resources/notification-ripple.gif` là ảnh mẫu: hai vòng sóng mảnh lan ra từ thông báo kiểu Ô phím. Khi bật Giảm chuyển động trong macOS, SKey không phát ảnh động.
- **Thông báo** có chín vị trí, khoảng cách mép, lựa chọn màn hình, chế độ ảnh/chữ, kích thước khung, kích thước biểu tượng, bo góc, kiểu chữ, độ đậm, màu chữ, độ đậm nền, đổ bóng và thời gian hiện.
- **Biểu tượng**: mỗi ngôn ngữ một ảnh, dùng chung cho thanh menu, thông báo, menu SKey và cửa sổ cài đặt; có thể tách ảnh riêng cho thông báo. Thanh menu hiện ảnh, ảnh + chữ, V/E hoặc chữ tự đặt. Icon ứng dụng có thể theo ảnh tiếng Việt, tiếng Anh hoặc một ảnh riêng.
- **Xem trước** cập nhật khi bạn chỉnh. Nút **Thử trên màn hình** hiện thông báo mẫu mà không đổi chế độ gõ.

## Build

Cần macOS 12 trở lên và Xcode Command Line Tools. Bản build Universal chạy trên Apple Silicon và Intel.

```sh
./build.sh
build/SKey.app/Contents/MacOS/SKey --self-test
```

Bản build ký ad-hoc khiến macOS coi mỗi lần build là một ứng dụng mới, nên phải cấp lại quyền Trợ năng. Chạy `scripts/setup-signing.sh` một lần để tạo chứng chỉ ký "SKey Local Signing" trong Keychain; từ đó `build.sh` ký bằng chứng chỉ này và quyền được giữ qua các lần build.

Quá trình thiết kế tham khảo luồng nhận sự kiện và gửi Unicode của [EVKey](https://github.com/lamquangminh/EVKey) qua phân tích tĩnh bằng REA. Quy tắc gõ Telex và VNI đi theo bộ máy UniKey (ukengine của Phạm Kim Long, LGPL-2.0-or-later) mà EVKey dùng, kể cả các chỉnh sửa riêng của EVKey; SKey viết lại các quy tắc và bảng vần đó bằng Swift. Gói ứng dụng SKey tự build được.

Mã nguồn SKey dùng [AGPL-3.0-only](LICENSE). Biểu tượng thương hiệu là tài sản của SussyDev.
