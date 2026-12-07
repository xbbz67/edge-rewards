Ảnh giao diện được giữ nguyên tệp gốc; app vẽ ảnh theo đúng tỷ lệ.

`app-icon.jpg` là ảnh chú chó người dùng cung cấp. `app.ico` chứa 7 kích thước (16–256 px), được nhúng vào `Edge Rewards.exe` và dùng cho cửa sổ app. Để tạo lại launcher với cùng icon: chạy `scripts/build-launcher.ps1 -ImagePath assets/app-icon.jpg`.

- `calm-lake.jpg`: ảnh hồ và núi dùng mặc định trong giao diện xanh lam–tím. Nguồn: https://images.unsplash.com/photo-1470770841072-f978cf4d019e (tải bản rộng 1600px).
- `background.jpg`: ảnh Frieren người dùng chọn trước đây. Nguồn: https://www.pinterest.com/pin/4292562138732628/ ; tệp https://i.pinimg.com/736x/63/92/24/639224f094deff2ebf9cd261fba24004.jpg .
- `appearance.jpg`: ảnh Napoleon cưỡi khủng long được giữ lại. Nguồn: https://steamcommunity.com/sharedfiles/filedetails/?id=1976837991 .

Bấm **Đổi ảnh nền** để chọn JPG/PNG/BMP trên máy. App hiển thị ảnh rõ trong thẻ phong cảnh và ảnh mờ phủ xanh ở nền. Đường dẫn được lưu trong `data/appearance.json`. Giao diện mới chuyển ảnh mặc định Frieren sang hồ núi; các ảnh cá nhân khác vẫn được giữ. Bạn có thể chọn lại Frieren bằng nút đổi ảnh.
