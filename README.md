<div align="center">

<img src="assets/app-icon.jpg" alt="Edge Rewards" width="88">

# Edge Rewards

Ứng dụng Windows hỗ trợ thực hiện các hoạt động Microsoft Rewards trong Edge.

**[Tải app cho Windows](https://github.com/xbbz67/edge-rewards/releases/latest/download/EdgeRewards-update.zip)** · [Xem bản phát hành](https://github.com/xbbz67/edge-rewards/releases)

Windows 10/11 · x64 · Microsoft Edge

</div>

## Bắt đầu trong vài bước

1. Tải **EdgeRewards-update.zip** ở liên kết phía trên và giải nén toàn bộ.
2. Mở **Edge Rewards.exe** trong thư mục vừa giải nén.
3. Lần đầu, chờ app tải các thành phần cần thiết. Máy cần kết nối Internet; không cần cài Python trước.
4. Bấm **Đăng nhập**, rồi đăng nhập Microsoft trong cửa sổ Edge do app mở.
5. Chọn số lượt tìm kiếm, thời gian nghỉ và bấm **Bắt đầu**.

App chờ bạn bấm **Bắt đầu** mỗi lần mở. Giữ tệp EXE cùng các thư mục đi kèm để app hoạt động.

## Có gì trong app?

- **Quản lý tài khoản:** hiển thị tên/email Microsoft đã nhận diện; thêm, đổi tên, chuyển và gỡ hồ sơ khỏi danh sách app.
- **Kiểm tra nhiệm vụ:** ưu tiên các streak, sau đó kiểm tra quest và từng task còn thiếu; bỏ qua mục đã được xác nhận hoàn tất.
- **Tìm kiếm bằng Edge:** gửi tìm kiếm Bing trong trình duyệt, không thao tác Windows Search.
- **Tự dừng:** khi Bing search đủ hạn mức điểm hôm nay, dừng tìm kiếm bổ sung và tiếp tục quest còn thiếu. Kết thúc lượt kiểm tra thì app tự dừng.
- **Giao diện linh hoạt:** hỗ trợ cửa sổ nhỏ, phóng to, thay ảnh nền, ô số và công tắc hiện đại.
- **Báo cáo:** xem tiến độ, nhiệm vụ chưa xác nhận và nhật ký của hồ sơ đang chọn.

## Đổi tên tài khoản

Vào **Đổi tài khoản** → chọn hồ sơ → **Đổi tên** → nhập tên mới → **Lưu tên**.

Tên hồ sơ được lưu ngay, tối đa 60 ký tự và không trùng với hồ sơ khác. Đổi tên giữ nguyên phiên đăng nhập, tên và email Microsoft; không tự mở đăng nhập hoặc chạy nhiệm vụ.

## Cập nhật app

Với nguồn phát hành công khai, bấm **Kiểm tra cập nhật** ở cuối thanh bên. Khi có bản mới, xác nhận để app tải, kiểm tra và cài; app sẽ đóng rồi mở lại.

Dừng lượt chạy trước khi cập nhật. Tài khoản, phiên đăng nhập, cấu hình và ảnh nền cá nhân được giữ nguyên.

**Kho này hiện là riêng tư.** Đăng nhập GitHub bằng tài khoản có quyền truy cập để tải bản ZIP từ [Releases](https://github.com/xbbz67/edge-rewards/releases). Updater trong app hiện chưa hỗ trợ xác thực kho GitHub riêng tư, nên chưa tải tự động được từ kho này.

## Những điều cần biết

Việc mở một nhiệm vụ hoặc gửi tìm kiếm chưa bảo đảm được cộng điểm. App chỉ ghi nhận hoàn tất khi đọc được trạng thái xác nhận từ Rewards.

Các nhiệm vụ yêu cầu Bing mobile, Windows Search, nhiều ngày, mua hàng hoặc thao tác chưa được hỗ trợ có thể còn thiếu. Bấm **Báo cáo** để xem kết quả. Nếu Edge yêu cầu xác minh hoặc gặp quiz chưa hỗ trợ, bạn cần tự thao tác; bấm **Tiếp tục** khi app đang chờ.

Phiên đăng nhập và báo cáo được lưu cục bộ trong thư mục `data/`. Mỗi hồ sơ dùng phiên Edge riêng, tách khỏi Edge thường dùng.

## Khi cần hỗ trợ

| Tình huống | Cách xử lý |
| --- | --- |
| Lần đầu mở mất thời gian | Giữ kết nối Internet và chờ tải các thành phần. |
| Đã đăng nhập nhưng app vẫn chờ | Kiểm tra đúng cửa sổ Edge do app mở, quay về Rewards rồi bấm **Tiếp tục** nếu cần. |
| Nhiệm vụ vẫn chưa đủ task | Mở **Báo cáo** để xem bước còn thiếu và lý do chưa xác nhận. |
| Không kiểm tra được bản mới | Kiểm tra mạng rồi thử lại bằng **Kiểm tra cập nhật**. |

Bạn có thể [báo lỗi tại Issues](https://github.com/xbbz67/edge-rewards/issues), kèm mô tả, phiên bản app và ảnh lỗi đã che thông tin tài khoản.

<details>
<summary><strong>Dành cho người phát triển</strong></summary>

Mã giao diện nằm trong `app/ui/`, mã xử lý trình duyệt trong `app/`, cấu hình mặc định trong `config/` và các bài kiểm tra trong `tests/`.

Sau khi app đã thiết lập runtime, chạy kiểm tra chức năng:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\test.ps1
```

Tạo gói phát hành mới, thay số phiên bản bằng phiên bản tiếp theo:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-release.ps1 -Version 1.0.3 -Repository xbbz67/edge-rewards
```

Đính kèm `EdgeRewards-update.zip`, `EdgeRewards-update.zip.sha256` và `latest.json` trong `dist/1.0.3/` vào release ổn định có tag `v1.0.3`. Mỗi lần phát hành cần tăng phiên bản. Gói phát hành loại dữ liệu tài khoản, runtime và các tệp hướng dẫn.

Font **Be Vietnam Pro** đi kèm [giấy phép SIL Open Font License](assets/fonts/OFL.txt). Nguồn ảnh được ghi tại [assets/README.md](assets/README.md).

</details>
