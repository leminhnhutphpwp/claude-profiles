# Claude Profiles cho Linux

Bản chạy trên Linux (đã dùng trên Linux Mint). Cùng một sản phẩm với bản macOS: mở nhiều tài
khoản Claude Desktop song song, xem phiên Claude Code của từng profile và nhập lại phiên còn
thiếu. Quy chuẩn chung của hai bản nằm ở [../SPEC.md](../SPEC.md).

Viết bằng Python 3 + GTK 3 (PyGObject), không cần cài thêm thư viện nào ngoài những gói Linux
Mint có sẵn.

## Cài và chạy

Cần `python3-gi` và `gir1.2-gtk-3.0`. Linux Mint có sẵn hai gói này, máy khác thì cài bằng:

```bash
sudo apt install python3-gi gir1.2-gtk-3.0
```

Cài lệnh, mục menu và icon trên Desktop:

```bash
./install.sh
```

Lệnh này tạo `~/.local/bin/claude-profiles` (link về thư mục này), icon và
`~/.local/share/applications/claude-profiles.desktop`, rồi chép mục đó ra Desktop. Bấm chuột phải
vào icon sẽ có mục `Mở <profile>` cho từng profile. Thêm profile hay đổi tên gợi nhớ thì chạy lại
`./install.sh` để menu chuột phải cập nhật theo.

Chạy thẳng không cần cài: `./claude-profiles`.

## Profile là gì

| Profile | Dữ liệu Claude Desktop | Cấu hình Claude Code |
|---|---|---|
| App chính | `~/.config/Claude` | `~/.claude` |
| accN | `~/.config-accN/Claude` (chạy với `XDG_CONFIG_HOME=~/.config-accN`) | `~/.claude-accN` |

App tìm profile accN qua thư mục `~/.config-accN` hoặc `~/.claude-accN`. `~/.claude-profiles` không
phải profile của app này nên app không đụng tới.

**Chế độ bên thứ ba (`Claude-3p`).** Khi bật suy luận bên thứ ba (Gateway, Bedrock, Vertex…), Claude
Desktop chạy cùng profile nhưng bằng thư mục dữ liệu `<xdg>/Claude-3p`, có tài khoản và bản ghi phiên
riêng (transcript vẫn ở `~/.claude-accN`). App coi đây là thư mục thứ hai của cùng profile:

- biết app đang chạy khi một trong hai thư mục có `SingletonLock` còn sống;
- thư mục đang dùng (danh sách "Đang có", tài khoản hiển thị, nơi nhập phiên) là thư mục đang chạy,
  nếu app tắt thì là thư mục có `config.json` được ghi gần nhất; tiêu đề cửa sổ ghi "chế độ bên thứ ba";
- bản ghi và dấu đã xoá được đọc ở cả hai thư mục, nên phiên chuyển qua lại giữa chế độ thường và chế
  độ bên thứ ba như giữa hai profile, theo đúng các quy tắc nhập.

- **Tài khoản của profile:** đọc đúng hai giá trị `lastKnownAccountUuid` và
  `sshTransportFlagLastAnswer.orgUuid` trong `config.json` của profile. Thiếu tổ chức thì lấy
  thư mục tổ chức có bản ghi mới nhất.
- **Biết app đang chạy:** `SingletonLock` trong thư mục dữ liệu trỏ tới `<máy>-<PID>`. App còn
  kiểm tra PID đó là Claude và đang mở file trong đúng thư mục dữ liệu này, nên lock cũ hay lock
  bị chép sang chỗ khác không bị tính là đang chạy. Không dùng `/proc/<pid>/environ` được, vì
  Chromium ghi đè vùng đó khi đặt tên tiến trình.
- **Mở app, đưa cửa sổ lên, mở ở thư mục:** chạy `claude-desktop` với `XDG_CONFIG_HOME` và
  `CLAUDE_CONFIG_DIR` của profile, tách khỏi app quản lý. Nếu profile đó đang chạy thì Claude
  chuyển lệnh (hoặc deep link `claude://code/new?folder=…`) sang đúng bản đang chạy và đưa cửa sổ
  lên.
- **Môi trường sạch:** trước khi mở, app bỏ `XDG_CONFIG_HOME`, `CLAUDE_CONFIG_DIR` và mọi biến bắt
  đầu bằng `CLAUDE` (kể cả `CLAUDECODE`, `CLAUDE_CODE_*`), nên mở từ trong một phiên Claude Code
  cũng không lẫn tài khoản.
- **Đóng app:** gửi SIGTERM rồi chờ tối đa 15 giây.

## Nhập phiên

Theo đúng luật chung ở [../CLAUDE.md](../CLAUDE.md) (mục "Import rules"): không nhập phiên đã có
(so mọi id), không nhập phiên có dấu `deleted_` ở profile đích hoặc profile nguồn của nó (dấu ở profile thứ ba không tính, dấu cũ hơn lần hoạt động cuối cũng không tính) trừ khi nêu đích danh, không dựng bản ghi từ
transcript, sao lưu trước khi ghi, chép (không link) transcript, không ghi đè file nào, không tự
khởi động lại app.

| | Đường dẫn |
|---|---|
| Tên gợi nhớ (và cỡ cửa sổ, giao diện sáng/tối, profile chọn lần trước) | `~/.config/ClaudeProfiles/profiles.json` |
| Sao lưu mỗi lần nhập | `~/.local/share/ClaudeProfiles/backups/<profile>-<yyyyMMdd-HHmmss>/` (kèm `manifest.json`) |

## Dòng lệnh

```bash
claude-profiles --check                     # trạng thái từng profile
claude-profiles --missing acc1              # phiên còn thiếu ở acc1
claude-profiles --import acc1 8a8f947a …    # nhập các phiên đã chọn
claude-profiles --import acc1 1234abcd --allow-deleted   # phiên đã xoá, chỉ khi nêu đích danh
```

`--import` trả mã 0 khi nhập được, 1 khi không id nào khớp, 2 khi sai tham số. Đặt
`CLAUDE_PROFILES_ROOT=<thư mục>` để chạy trên một bản sao dữ liệu thay cho `~`.

Ví dụ `--check`:

```
Claude.app: /usr/lib/claude-desktop/claude-desktop
Tổng: 191 bản ghi ở 4 profile, 245 dấu đã xoá, 118 transcript

acc1 — chạy (PID 1437304)
  userData:   /home/<user>/.config-acc1/Claude
  cấu hình:   /home/<user>/.claude-acc1
  tài khoản:  <account uuid>  tổ chức: <org uuid> (theo config.json)
  store đích: /home/<user>/.config-acc1/Claude/claude-code-sessions/<account uuid>/<org uuid>
  đang có 11 · còn thiếu 18 (446 MB) · bỏ qua vì đã xoá 58 · không có transcript 0
```

Kiểm tra luật nhập trên dữ liệu giả:

```bash
python3 -m unittest discover -s tests
```

## Khác bản macOS

- **Chế độ bên thứ ba:** bản Linux xử lý `Claude-3p` như trên; bản macOS chưa có.
- **Cách tách profile:** dùng `XDG_CONFIG_HOME` thay cho `--user-data-dir`. Biết app đang chạy
  nhờ `SingletonLock` và các file đang mở, thay cho đọc argv. Deep link và lệnh đưa cửa sổ lên đi
  qua dòng lệnh `claude-desktop` thay cho Apple Event, nên không cần cấp quyền Automation.
- **Menu chuột phải:** nằm trên icon `.desktop` (Desktop action), thay cho menu Dock. Menu này chỉ
  cập nhật khi chạy lại `install.sh`.
- **Nền:** dùng nền bình thường của theme GTK, không làm nền mờ. Chế độ sáng/tối dùng
  `gtk-application-prefer-dark-theme`, nên chỉ đổi được với theme có bản tối.
- **Ô "Thư mục":** đường dẫn đầy đủ hiện khi rê chuột lên cả dòng, không chỉ ô đó (giới hạn tooltip
  của GtkTreeView).
- **Lệnh mở app:** thêm profile không tạo thư mục dữ liệu trước. Claude tự tạo
  `~/.config-accN/Claude` khi mở lần đầu, app chỉ tạo sẵn `~/.claude-accN`.
