# Claude Profiles

Quản lý nhiều profile Claude Desktop trên cùng một máy: mở từng tài khoản song song, xem phiên
Claude Code của từng profile và nhập lại phiên còn thiếu từ profile khác.

App chỉ đọc những profile đã có trên đĩa. Không có pool tài khoản, không lưu mật khẩu hay token,
không tự đăng nhập hộ.

| Thư mục | Máy | Viết bằng |
|---|---|---|
| [`macos/`](macos/) | macOS 13 trở lên | SwiftUI, có dòng lệnh `--check` |
| [`linux/`](linux/) | Linux (đã chạy trên Linux Mint) | bản Linux gốc, đang chờ đưa vào theo [linux/INTEGRATION.md](linux/INTEGRATION.md) |

Hai bản dùng chung định dạng dữ liệu phiên của Claude Desktop và cùng một luật nhập phiên, nhưng
cách tách profile, biết app đang chạy và mở deep link thì mỗi hệ điều hành một kiểu, nên code
để riêng. Chức năng, giao diện, câu chữ và đầu ra dòng lệnh của hai bản theo chung
[SPEC.md](SPEC.md). Cách cài và dùng xem README trong từng thư mục.
