# Claude Profiles cho Linux

Bản chạy trên Linux (đã dùng trên Linux Mint). Cùng một sản phẩm với bản macOS: mở nhiều tài
khoản Claude Desktop song song, xem phiên Claude Code của từng profile và nhập lại phiên còn
thiếu. Quy chuẩn chung của hai bản nằm ở [../SPEC.md](../SPEC.md).

<!-- TODO (agent Linux): thay mọi khối TODO bằng nội dung thật, theo linux/INTEGRATION.md. -->

## Cài và chạy

<!-- TODO: phụ thuộc cần cài, lệnh cài, lệnh chạy, cách thêm vào menu ứng dụng. -->

## Profile là gì

| Profile | Dữ liệu Claude Desktop | Cấu hình Claude Code |
|---|---|---|
| App chính | `~/.config/Claude` | `~/.claude` |
| accN | `~/.config-accN/Claude` (chạy với `XDG_CONFIG_HOME=~/.config-accN`) | `~/.claude-accN` |

<!-- TODO: kiểm lại bảng trên với code thật; ghi cách biết app đang chạy (SingletonLock),
     cách mở deep link vào đúng bản, và cách dọn biến môi trường CLAUDE_* trước khi mở. -->

## Nhập phiên

Theo đúng luật chung ở [../CLAUDE.md](../CLAUDE.md) (mục "Import rules").

<!-- TODO: đường dẫn sao lưu và tên gợi nhớ mà bản Linux đang dùng. -->

## Dòng lệnh

<!-- TODO: lệnh --check / --missing / --import và ví dụ đầu ra. -->

## Khác bản macOS

<!-- TODO: những chỗ bản Linux làm khác SPEC.md, kèm lý do. Không có thì ghi "Không có". -->
