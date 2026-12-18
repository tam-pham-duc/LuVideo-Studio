# LuVideo Studio 2.1.0 — Universal Video Downloader
Created by Lucas Pham · Windows x64 · Portable

## Chạy
Tải **LuVideo-Studio-v2.1.0.exe** và nhấp đúp. Không cần giải nén EXE. Ứng dụng chứa PowerShell/WPF, icon, XAML và metadata; cần PowerShell >= 7.2, yt-dlp, FFmpeg và FFprobe có sẵn trên máy. App tìm mặc định `D:\Tools\yt-dlp\yt-dlp.exe` và FFmpeg trong PATH, hoặc chọn thủ công ở **Công cụ**.

Đóng v1 trước khi chạy v2 để tránh hai app chạy cùng một tác vụ. V2 lưu hàng đợi riêng; v1 không lưu lịch sử, nên không có bản ghi tự động để nhập. V2 giữ quy tắc tên file v1: nếu dán lại URL và chọn cùng định dạng/thư mục, yt-dlp có thể tiếp tục file .part cũ khi nguồn và tên file chưa đổi.

## Nguồn video
- App nhận URL HTTP/HTTPS tuyệt đối, không nhận file://, URL có username/password, lệnh shell hoặc nhiều dòng. Không giới hạn domain Bilibili.
- YouTube / youtu.be / Shorts, Bilibili, TikTok, Vimeo, Facebook, Instagram, X, URL MP4/HLS và các extractor/generic extractor do **phiên bản yt-dlp cài trên máy** hỗ trợ.
- Không bảo đảm mọi website, link riêng tư, link đăng nhập, cookie, nguồn DRM, nguồn trả về nhiều video, livestream hoặc mọi mức chất lượng đều hoạt động. Mỗi lần phân tích một video cụ thể; playlist chỉ có thể được mở từng video.
- YouTube có thể cần Deno (2.3+) hoặc Node.js (22+). Nút **JS Runtime** chọn deno.exe/node.exe; app tự phát hiện trong thư mục yt-dlp hoặc PATH, ưu tiên Deno. Không tự cài công cụ, không tự tải mã JS bên ngoài. yt-dlp binary chính thức thường cung cấp EJS; xem https://github.com/yt-dlp/yt-dlp/wiki/EJS để thiết lập thêm nếu cần. Sau khi cài runtime, mở lại app hoặc chọn đường dẫn rồi phân tích lại. Chỉ tải nội dung được phép.
- Bạn có thể dùng PowerShell: `winget install --id DenoLand.Deno -e` (chỉ khi muốn cài và đã xem thông tin). Xác nhận phiên bản `deno --version`.

## Hai khu vực
**Tải video:** dán link; chất lượng được phân tích từ nguồn, video và audio riêng, tải thumbnail gốc, audio riêng, ước tính dung lượng, MP4/MKV, bảng chọn thư mục. Nút thêm tải được cố định ở thanh dưới. Những stream nguồn trực tiếp không khai báo codec/audio được ghi "Audio chưa xác minh"; không hứa có sẵn âm thanh.
**Hàng đợi & lịch sử:** lọc theo trạng thái hoặc tìm theo tên/URL/thư mục, chọn nhiều dòng bằng Ctrl/Shift, 1–3 tác vụ song song, xem log/mở thư mục. Tiến độ là phần trăm track đang tải, không phải toàn bộ video ghép. Video-only và audio-only tải từng stream và ghép không mã hóa lại.

## Tạm dừng, tiếp tục, hủy, xóa
- **Tạm dừng**: dừng tiến trình tải (không suspend CPU); giữ file .part và fragment. Có thể tạm dừng mục đang chờ. Không chủ động dừng khi đang ghép; để tránh file lỗi, chờ ghép hoàn tất. Dừng tất cả cũng bỏ qua tác vụ đang ghép.
- **Tiếp tục / thử lại**: khởi động lại yt-dlp với cùng URL, format, container và thư mục, dùng --continue --part --no-overwrites. Nguồn hỗ trợ resume và tên file không đổi thì tiếp tục từ dữ liệu hiện có; một số server có thể phải tải lại. Nếu ID định dạng biến mất, app báo lỗi, hãy phân tích lại.
- **Hủy**: xác nhận dừng tác vụ. Không xóa tệp tạm. Có thể chọn thử lại mục đã hủy nếu muốn.
- **Xóa mục chọn**: loại bản ghi đã dừng/hoàn tất/lỗi/hủy (không loại tác vụ đang chạy). **Xóa lịch sử**: loại bản ghi hoàn tất/lỗi/hủy; giữ chờ/tạm dừng/đang chạy. Cả hai yêu cầu xác nhận, không xóa file video hay .part. Bản ghi bị xóa không còn nút resume trong app.
- Hàng đợi lưu cục bộ tại `%LOCALAPPDATA%\LuVideoStudio\history-v2.json` bằng ghi tạm và thay thế nguyên tử. Không chứa cookies, nhưng lưu URL đầy đủ, thư mục và nhật ký tóm tắt, có thể gồm link tạm có token. Khi mở lại, tác vụ chưa hoàn tất được khôi phục thành Tạm dừng, không tự tải. Chỉ cho phép một phiên v2 để tránh ghi đè dữ liệu. File cấu hình v1 giữ nguyên.
- Nếu đóng app khi có tác vụ, app hỏi trước rồi tạm dừng. Nếu bị tắt đột ngột, lần mở sau khôi phục bản ghi đã lưu gần nhất. Tác vụ cùng URL/thư mục xử lý tuần tự để giảm nguy cơ xung đột file.

## Cập nhật và thông tin
**Update Center (Cập nhật)** tự kiểm tra mỗi lần mở app. Nó so sánh LuVideo Studio, yt-dlp, FFmpeg và FFprobe, PowerShell, Deno, Node.js LTS; hiển thị bản cục bộ, bản mới, lỗi mạng và công cụ thiếu. Phiên bản FFmpeg được so với bản stable upstream, không bảo đảm Windows build tương ứng đã phát hành. Dùng nút mở nguồn phát hành để tải các công cụ ngoài yt-dlp; app không tự cài FFmpeg, PowerShell, Deno hay Node.
- yt-dlp: cập nhật bằng chức năng chính thức `-U`, tự động hoặc nhấn nút, có sao lưu trước. Tự động mặc định tắt, không cập nhật trong khi tải/phân tích.
- LuVideo: kênh dự kiến `tam-pham-duc/LuVideo-Studio`. Người sở hữu tài khoản phải tạo kho công khai và phát hành stable release; bản này không tạo kho hay release tự động. Khi release sẵn sàng, mở **Cập nhật**, nhập owner/repo, chọn tùy chọn tự cập nhật (nếu muốn), bấm **Lưu kênh tin cậy** và xác nhận. Không cần token cho kho công khai. Không hỗ trợ kho riêng tư trong bản này.
- Tên tag `v2.1.0`, tên asset `LuVideo-Studio-v2.1.0.exe`; tag và asset phải khớp phiên bản ProductVersion. Bản mới lấy qua GitHub Releases API /latest, bỏ prerelease/draft. Bắt buộc GitHub cung cấp digest SHA-256 của asset; kiểm tra size, hash, PE x64, tên sản phẩm và phiên bản trước khi cài. Không tự cài bản cũ hơn. Áp dụng khi app rảnh, không có tải/chờ/phân tích. Nếu tự động, app chờ đóng các cửa sổ phụ và không tự đóng khi kết quả phân tích video đang hiển thị.
- Cần chạy EXE portable có quyền ghi trong thư mục đang chứa EXE. Helper chờ PowerShell và launcher thoát, xác minh lại hash, thay thế cùng volume và giữ bản backup bên cạnh EXE. Tự khởi động lại nếu có thể. Nhật ký lần thay thế ở `%LOCALAPPDATA%\LuVideoStudio\last-update.json`; nếu lỗi, app cũ hoặc bản backup được giữ để phục hồi. Nếu EXE hiện có tên chứa version, updater thay nội dung tại cùng đường dẫn (không đổi tên file).
- Bản này **chưa có chữ ký số Authenticode**. SHA-256 từ GitHub kiểm tra tính toàn vẹn, không tương đương xác thực bằng chữ ký số riêng của nhà phát hành. Chỉ tin cậy kho do bạn kiểm soát, bật 2FA, bảo vệ quyền phát hành. Tự cập nhật app và yt-dlp mặc định tắt, bật chủ động trong Update Center. Không tắt bảo vệ Windows.
- **Giới thiệu** hiện tác giả, phiên bản, thời gian build UTC/ICT, Windows/.NET/PowerShell và phiên bản công cụ thực tế.

## Kiểm thử
Dùng `& ".\LuVideo-Studio-v2.1.0.exe" --demo` trong PowerShell để hiển thị format mẫu và tác vụ mô phỏng. Demo không truy vấn video hoặc lưu hàng đợi. Bạn có thể thử pause/resume/cancel/remove/clear history, lựa chọn format và hộp chọn thư mục (nút tạo thư mục là thao tác thật nếu bạn chọn).

Bản build được kiểm tra PE/x64, tài nguyên, 12 payload, mock launcher normal/demo, XAML/JSON và tham chiếu UI. Môi trường Linux không có Windows/WPF hoặc PowerShell 7; không thể xác nhận thực nghiệm UI, PowerShell queue engine, link thật hoặc quá trình download/resume hoặc tự cập nhật trên Windows. Hãy thử một video YouTube quyền truy cập hợp lệ và một video Bilibili; tạm dừng giữa tải rồi tiếp tục; kiểm tra âm thanh file cuối và clear history không xóa file.
