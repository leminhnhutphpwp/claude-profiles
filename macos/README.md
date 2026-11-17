# Claude Profiles cho macOS

App macOS nhỏ để mở nhiều tài khoản Claude Desktop song song, và nhập lại phiên Claude Code
còn thiếu từ profile khác. App không lưu mật khẩu hay token, không tự đăng nhập hộ; nó chỉ đọc
những profile đang có trên đĩa.

## Cài

```bash
cd macos && ./install.sh
```

Script build bằng Swift (chỉ cần Command Line Tools), đóng gói `ClaudeProfiles.app` rồi chép vào
`~/Applications`. Không cần quyền admin. Muốn ghim lên Dock thì kéo app từ `~/Applications` vào Dock.

## Giao diện

SwiftUI thuần (macOS 13+), không thư viện ngoài. Cửa sổ dùng `NavigationSplitView` với nền
`NSVisualEffectView` (vật liệu sidebar, hoà trộn với nền phía sau cửa sổ, luôn để `active`)
nên trong suốt cả khi không được chọn. Bảng và thanh dưới bỏ nền đặc để kính chạy liền.
Menu **View → Giao diện** chọn Theo hệ thống / Sáng / Tối cho riêng app.
Chuột phải vào icon trên Dock có mục "Mở <profile>" cho từng profile.

## Profile là gì

| Profile | Dữ liệu Claude Desktop | Cấu hình Claude Code |
|---|---|---|
| App chính | `~/Library/Application Support/Claude` | `~/.claude` |
| accN | `~/Library/Application Support/Claude-accN` | `~/.claude-accN` |

Bản accN chạy bằng `open -n -a Claude --env CLAUDE_CONFIG_DIR=… --args --user-data-dir=…`, qua
LaunchServices nên tách hẳn khỏi app quản lý. Mọi biến `CLAUDE_*`/`CLAUDECODE*` của môi trường hiện
tại bị bỏ trước khi mở, nên mở từ trong một phiên Claude Code cũng không lẫn tài khoản.
"Thêm profile" chỉ chọn tên accN kế tiếp và mở app ở đó để bạn tự đăng nhập.

Những điểm khác bản Linux:

- Claude trên Mac không tạo `SingletonLock`, nên app biết profile nào đang chạy bằng cách đọc
  tiến trình `Claude.app/Contents/MacOS/Claude` và đối số `--user-data-dir` của nó.
- Mọi bản ghi chung một log `~/Library/Logs/Claude/main.log`, nên tài khoản lấy từ `config.json`
  của từng profile (`lastKnownAccountUuid`, `sshTransportFlagLastAnswer.orgUuid`). Thiếu tổ chức thì
  lấy thư mục tổ chức có bản ghi mới nhất.
- Deep link `claude://` được gửi thẳng tới PID của đúng bản bằng Apple Event, vì `open claude://…`
  chỉ chọn theo bundle id, mà mọi profile dùng chung một bundle. Lần đầu macOS sẽ hỏi cho phép
  Claude Profiles điều khiển Claude.

## Nhập phiên

Tab "Còn thiếu" liệt kê bản ghi `local_*.json` có ở thư mục tài khoản/tổ chức khác (mọi profile)
mà profile đang xem chưa có. Một phiên chỉ được liệt kê khi đủ ba điều kiện:

- không trùng `sessionId`, `cliSessionId` hay `previousCliSessionIds` với phiên đã có;
- không có dấu `deleted_` ở bất kỳ profile nào;
- có transcript ở đâu đó. App không bao giờ dựng bản ghi từ transcript.

Cùng một phiên có nhiều bản thì lấy bản mới nhất theo `lastActivityAt`, `completedTurns`, rồi mtime.

Khi bấm "Nhập phiên đã chọn", app làm theo thứ tự:

1. sao lưu nguyên thư mục tài khoản đích vào
   `~/Library/Application Support/ClaudeProfiles/backups/<profile>-<thời điểm>/`, kèm `manifest.json`;
2. chép transcript còn thiếu sang `<cấu hình đích>/projects/…` (chép, không symlink);
3. ghi bản ghi bằng tạo file độc quyền, không ghi đè file nào.

Claude chỉ đọc bản ghi lúc khởi động, nên profile đang chạy cần khởi động lại mới thấy phiên mới.
App chỉ khởi động lại khi bạn bấm nút và xác nhận.

## Dòng lệnh

```bash
~/Applications/ClaudeProfiles.app/Contents/MacOS/ClaudeProfiles --check
~/Applications/ClaudeProfiles.app/Contents/MacOS/ClaudeProfiles --missing acc1
~/Applications/ClaudeProfiles.app/Contents/MacOS/ClaudeProfiles --import acc1 1c9b65cf 421da5ed
```

`--check` in cho từng profile: chạy/tắt + PID, tài khoản, store đích, số phiên đang có, số còn thiếu
và dung lượng, số bỏ qua vì đã xoá. `--import` chỉ nhập đúng các ID đã nêu; phiên có dấu đã xoá chỉ
vào được khi thêm `--allow-deleted`. Đặt `CLAUDE_PROFILES_ROOT=<thư mục>` để chạy trên một bản sao
dữ liệu thay cho thư mục nhà.

Tên gợi nhớ lưu ở `~/Library/Application Support/ClaudeProfiles/profiles.json`.
