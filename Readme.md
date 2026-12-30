# SmartHome IoT — Hệ Thống Nhà Thông Minh Đa Hộ Gia Đình

Hệ thống **SmartHome IoT** toàn diện cho phép giám sát môi trường, điều khiển thiết bị thời gian thực, thiết lập kịch bản tự động hóa (IF–THEN), thống kê điện năng tiêu thụ và phân tích cảnh báo/gợi ý bằng AI. Hệ thống hỗ trợ mô hình **đa hộ gia đình (Multi-tenant)** và phân quyền người dùng theo vai trò (**RBAC**).

---

## 1. Kiến trúc & Công nghệ sử dụng

Dự án gồm 4 thành phần chính:

| Phân hệ | Thư mục | Công nghệ chính | Chức năng |
| :--- | :--- | :--- | :--- |
| **Backend API & Engine** | `backend/` | Rust, Axum 0.8, Tiberius (Microsoft SQL Server), `bb8`, `rumqttc`, WebSocket, Argon2, JWT | Xử lý REST API, WebSocket realtime, MQTT worker, Automation engine, đo đếm điện năng, phân tích AI (Z-Score & Habit Mining) |
| **ESP32 Firmware** | `esp32_firmware/` | PlatformIO (Arduino ESP32), `PubSubClient`, `DHT`, `ArduinoJson`, Wokwi Simulator | Mô phỏng phần cứng ESP32 (Đèn, Quạt, nút bấm vật lý, DHT22, LDR, PIR), giao tiếp MQTT 2 chiều & LWT |
| **Web Dashboard** | `web/` | React 19, TypeScript, Vite, Tailwind CSS v4, `xlsx` | Giao diện quản trị trên trình duyệt (Dark/Light theme), điều khiển thiết bị, quản lý nhà/phòng, biểu đồ điện năng, AI & nhập/xuất Excel |
| **Mobile App** | `mobile/` | Flutter (Dart), `provider`, `web_socket_channel`, `http`, `excel`, `file_picker` | Ứng dụng di động/desktop đa nền tảng đầy đủ tính năng đồng bộ realtime với Web và Backend |

---

## 2. Tính năng nổi bật

- **Đa hộ gia đình (Multi-tenant) & Phân quyền (RBAC)**:
  - Người dùng đăng ký mới tự động trở thành **Chủ nhà (`Owner`)** với không gian dữ liệu độc lập (`owner_id`).
  - Chủ nhà / Quản trị phụ (`Admin`) có thể tạo và quản lý tài khoản thành viên (`Admin`, `Member`, `Guest`), hỗ trợ nhập/xuất danh sách tài khoản bằng file Excel (`.xlsx`).
  - Hỗ trợ khôi phục mật khẩu qua mã xác nhận OTP 6 chữ số, gửi qua email khi đã cấu hình SMTP (Bước 2).
- **Quản lý Không gian & Thiết bị IoT**:
  - Phân cấp **Ngôi nhà (`houses`) → Phòng (`rooms`) → Thiết bị (`devices`)**.
  - **MQTT Discovery**: Tự động quét và nhận diện thiết bị ESP32 đang online qua topic `smarthome/discovery`.
  - Hỗ trợ nhập/xuất hàng loạt danh sách Nhà, Phòng, Thiết bị qua Excel (`.xlsx`).
- **Điều khiển & Giám sát thời gian thực (MQTT + WebSocket)**:
  - Đồng bộ trạng thái 2 chiều: lệnh điều khiển từ Web/Mobile đi qua Backend → MQTT `.../control` → ESP32 thực thi → phản hồi `.../state` (State ACK) → cập nhật SQL Server và đẩy qua WebSocket tới mọi client trong cùng hộ gia đình.
  - Theo dõi trạng thái **Online / Offline** phần cứng tự động qua MQTT Last Will & Testament (`.../availability`).
  - Hiển thị dữ liệu cảm biến trực tiếp: **Nhiệt độ (°C)**, **Độ ẩm (%)**, **Cường độ ánh sáng (Lux)** và **Chuyển động (PIR)**.
- **Kịch bản Tự động hóa (IF–THEN)**:
  - Thiết lập luật tự động theo ngưỡng cảm biến (`temperature`, `humidity`, `lux`, `motion`) với các toán tử `>`, `>=`, `<`, `<=`, `==` và các mẫu kích hoạt nhanh cho Wokwi.
  - Luật theo giờ, chạy hằng ngày theo giờ Việt Nam: `Thời gian đạt 23:00`.
  - Luật nhiều điều kiện (tối đa 4), nối bằng chữ "và", phải đúng cùng lúc mới chạy: `Chuyển động == 1 và Ánh sáng < 300 và từ 18:00 đến 23:00`. Các số liệu phải đến từ cùng một ESP32. Luật có cả giờ chạy lẫn cảm biến thì tới giờ mới xét số liệu của 2 phút gần nhất.
  - Luật cảm biến chạy một lần mỗi khi điều kiện chuyển từ sai sang đúng, nên không giành quyền với người vừa tắt thiết bị bằng tay.
- **Kịch bản một chạm**: một nút bật/tắt nhiều thiết bị, có sẵn mẫu "Đi ngủ", "Ra khỏi nhà", "Về nhà". Chủ nhà và Admin tạo, mọi thành viên trừ Khách chạy được. Thiết bị mất kết nối được báo lại.
- **Chế độ vắng nhà**: mọi thành viên trừ Khách bật/tắt được ở Tổng quan; Chủ nhà và Admin sửa cài đặt. Tắt sẵn.
  - Bắt đầu canh sau 5 phút. Cảm biến thấy chuyển động thì báo cả nhà, mỗi cảm biến tối đa 15 phút một lần. Mất kết nối quá 10 phút thì báo là đang không canh được chỗ đó.
  - Các đèn đã chọn tự bật/tắt như có người ở (mặc định 18:00–22:30, mỗi ngày lệch một chút). Có thể chạy kèm một kịch bản một chạm, ví dụ "Ra khỏi nhà".
  - Đây là lớp báo thêm, **không thay cho hệ thống chống trộm**. Theo dõi người thân bằng cảm biến vẫn chạy khi vắng nhà.
- **Lịch sử hoạt động**: ai, luật nào, kịch bản nào hay công tắc nào đã bật/tắt thiết bị và lúc nào, lọc được theo thiết bị và cách bật. Khách không xem được.
- **Khách có thời hạn (`Guest`)**: mặc định chỉ được xem; chủ nhà cấp quyền điều khiển trong một số giờ và thu hồi bất cứ lúc nào.
- **Sổ sức khỏe gia đình**: huyết áp, nhịp tim, SpO2, nhiệt độ, đường huyết, cân nặng, kèm biểu đồ 7/30/90 ngày và cảnh báo khi vượt ngưỡng.
  - Riêng tư mặc định: chỉ chính người đó xem được, kể cả Chủ nhà cũng không, cho tới khi người đó chia sẻ (chỉ xem hoặc nhập giúp). Khách không bao giờ xem được.
  - Hồ sơ của người không có tài khoản (ông bà, trẻ nhỏ) do Chủ nhà và Admin quản lý.
  - Chỉ để theo dõi, không chẩn đoán và không thay thế bác sĩ. Ngưỡng mặc định dành cho người từ 18 tuổi và sửa được cho từng người. Ngưỡng SpO2, nhịp tim và nhiệt độ là **giá trị tạm, cần người có chuyên môn y tế xác nhận**.
- **Nhắc uống thuốc**: lịch theo giờ và ngày trong tuần, ghi ai đã xác nhận, có thể bật đèn để nhắc. Quá 30 phút chưa xác nhận thì báo người được chia sẻ. Điện thoại Android vẫn nhắc khi tắt app; thông báo không ghi tên người hay tên thuốc.
  - **Báo sắp hết thuốc**: nhập số viên đang có, mỗi lần bấm "Đã uống" thì trừ đi. Còn đủ dưới 5 ngày thì nhắc mua. Số này chỉ đúng khi xác nhận đủ các lần uống.
- **Nhắc lịch tái khám**: thêm tay hoặc đọc từ giấy khám ("tái khám ngày 10/01/2027", "tái khám sau 2 tuần"). Báo người được xem hồ sơ từ 8:00 sáng hôm trước; điện thoại Android nhắc lúc 19:00 tối hôm trước kể cả khi tắt app hoặc mất mạng.
- **Theo dõi bằng cảm biến trong nhà**: tự bật cho từng người, báo khi lâu không thấy chuyển động, phòng quá nóng hoặc quá ẩm liên tục 10 phút, và báo riêng khi cảm biến mất kết nối. Cảm biến chỉ biết có người, không biết là ai.
- **Báo cáo mang đi khám**: gom số đo, biểu đồ, các lần vượt ngưỡng và tình hình uống thuốc trong 30 ngày, 90 ngày hoặc 6 tháng. Web in ra giấy hoặc lưu PDF, mobile tạo file PDF để gửi hoặc in. Không tính số đo giả lập.
- **Xu hướng sức khỏe**: so trung bình 7 ngày qua với mức thường ngày của **chính người đó** (4 tuần trước). Cần ít nhất 3 ngày đo trong tuần này và 5 ngày trước đó; không trộn hai cách đo, bỏ số giả lập và số chép từ giấy khám. Không chẩn đoán, không gây cảnh báo. Mức lệch tối thiểu (huyết áp và nhịp tim 5 đơn vị, SpO2 1,5%, nhiệt độ 0,3°C, cân nặng 1 kg, đường huyết 0,5 mmol/L) là **giá trị tạm, cần người có chuyên môn y tế xác nhận**.
- **Quét giấy khám (Android)**: chụp giấy sau khi đi khám, app đọc chữ ngay trên điện thoại rồi điền sẵn ngày, nơi khám, kết luận và các chỉ số để người dùng so với giấy trước khi lưu. Ảnh gốc được lưu kèm, xem lại được trên cả web. Chữ viết tay thường không đọc được nên phải tự nhập. Ngưỡng huyết áp mặc định 135/85 dành cho số đo ở nhà; ở phòng khám thường dùng mốc 140/90.
- **Đo bằng ESP32**: chọn người, bấm "Đo bằng cảm biến", đặt ngón tay khoảng 30 giây để đo nhịp tim và SpO2 (MAX30102), kèm nhiệt độ **da** (MLX90614). Xem kết quả rồi mới lưu. Tín hiệu kém thì báo đo lại, không đưa ra số đoán. ESP32 chỉ nhận một mã ngẫu nhiên, không biết đang đo cho ai.
  - Số đo từ cảm biến **chỉ để tham khảo**, chưa hiệu chuẩn với máy y tế. Bản mô phỏng Wokwi gửi số mẫu, luôn gắn nhãn "Giả lập" và không gây cảnh báo.
- **Nút SOS**: giữ nút trên ESP32 1,5 giây để báo cho cả nhà (trừ Khách). Web và mobile hiện cảnh báo phủ kín màn hình, kèm số liên hệ khẩn cấp và nút "Tôi đang xử lý". Đèn SOS nhấp nháy khi đang gửi, sáng liền khi máy chủ đã nhận. **SOS chỉ báo người nhà, không tự gọi 115.**
- **Thông báo khi tắt app (Android, tùy chọn)**: SOS và cảnh báo sức khỏe được đẩy qua Firebase, nội dung luôn chung chung, không có tên hay số đo. Xem Bước 6.
- **Chế độ tivi (Web)**: nút hình tivi trên thanh trên cùng phóng to chữ và công tắc để nhìn từ xa.
- **Thống kê Điện năng tiêu thụ**:
  - Background worker tự động ghi nhận mức tiêu thụ mỗi 15 giây cho các thiết bị đang bật và online vào bảng `dbo.energy_logs`.
  - Trực quan hóa theo **24 giờ (Ngày) / 7 ngày (Tuần) / 30 ngày (Tháng)**, tính chi phí ước tính và phân bổ công suất tức thời theo từng thiết bị.
  - Công suất từng thiết bị nhập được khi thêm hoặc sửa. Để trống thì dùng mức thường gặp của loại thiết bị.
  - **Hạn mức tiền điện**: đặt mức mỗi tháng và giá điện trung bình (mặc định 2.500 đ/kWh), xem dự báo cuối tháng, báo cả nhà khi dùng tới 80% và khi vượt. Chỉ tính thiết bị trong app, không phải cả hóa đơn, và không tính giá bậc thang. Giá trung bình lấy bằng tổng tiền trên hóa đơn chia cho số kWh.
- **Trung tâm Trí tuệ Nhân tạo (AI)**:
  - **Phát hiện bất thường (Z-Score)**: Kiểm tra biến động dữ liệu cảm biến (`Z-Score > 3.0`), hỗ trợ nút kiểm thử/mô phỏng bất thường trên dữ liệu cảm biến thật.
  - **Gợi ý thông minh**: Khai phá thói quen bật/tắt theo khung giờ (`HABIT`), đề xuất tiện nghi theo cảm biến (`COMFORT`) và đề xuất tắt thiết bị để tiết kiệm điện (`ENERGY`).

---

## 3. Cấu trúc thư mục dự án

```text
smarthome/
├── backend/                     # Rust Axum Backend + MQTT + AI + SQL Server
│   ├── Cargo.toml
│   ├── docker-compose.yml       # Broker MQTT riêng (Mosquitto, bắt buộc đăng nhập)
│   ├── mosquitto/               # setup.sh tạo mật khẩu; config/acl phân quyền topic cho từng chip
│   ├── backup/                  # Sao lưu và khôi phục database (file mã hóa)
│   └── src/
│       ├── main.rs             # Khởi động: nối các phần bên dưới lại với nhau
│       ├── routes.rs           # Danh sách API
│       ├── state.rs            # Trạng thái dùng chung (AppState)
│       ├── automation/         # Luật tự động hóa: condition (hiểu câu điều kiện), mod (xét luật và gửi lệnh)
│       ├── mqtt/               # worker (kết nối, phân loại gói tin), state_sync, availability, telemetry, discovery, sos, measure (đo sức khỏe)
│       ├── ws/socket.rs        # WebSocket realtime
│       ├── ai/                 # Phát hiện bất thường Z-Score & khai phá thói quen
│       ├── controllers/        # Auth, House, Room, Device, Automation, Scene (kịch bản một chạm), Activity (lịch sử bật/tắt), Away (vắng nhà), Energy, EnergyBudget (hạn mức), AI, User, Guest, health/ (sổ sức khỏe)
│       ├── db/                 # Kết nối (pool), bổ sung bảng/cột (schema) & smarthome.sql
│       ├── models/             # Structs & DTOs
│       └── services/           # JWT, phiên đăng nhập, chặn dò mật khẩu, RBAC, nhật ký thiết bị, đo điện năng, health_* (quyền xem, ngưỡng, cảnh báo sức khỏe), hẹn giờ nhắc thuốc và tái khám, theo dõi cảm biến trong nhà, vắng nhà, hạn mức tiền điện, SOS, thông báo đẩy, phiên đo bằng ESP32
├── esp32_firmware/              # Firmware ESP32 (PlatformIO + Wokwi)
│   ├── platformio.ini
│   ├── diagram.json             # Sơ đồ phần cứng Wokwi (ESP32, LED, Button, DHT22, LDR, PIR)
│   ├── wokwi.toml
│   ├── include/secrets.h        # Mật khẩu chip và Wi-Fi (setup.sh tạo, không đưa lên git)
│   ├── src/
│   │   ├── main.cpp             # Khởi động và vòng lặp chính
│   │   ├── config.h             # Số chân GPIO, tên topic
│   │   ├── net.cpp              # Wi-Fi và MQTT
│   │   ├── devices.cpp          # Đèn, quạt và công tắc
│   │   ├── sensors.cpp          # DHT22, ánh sáng, chuyển động
│   │   ├── sos.cpp              # Nút SOS
│   │   ├── health.cpp           # Đo bằng MAX30102 và MLX90614 (bản Wokwi gửi số mẫu)
│   │   └── ppg.cpp              # Tính nhịp tim và SpO2, thử được trên máy tính
│   └── test/                    # Test cho ppg.cpp
├── web/                         # Web Dashboard (React + TypeScript + Vite)
│   ├── package.json
│   └── src/
│       ├── App.tsx
│       ├── context/AuthContext.tsx
│       ├── hooks/useSmartHomeSocket.ts
│       ├── components/          # AuthScreen, Sidebar, TopHeader, EnergyAnalyticsPanel & các tab
│       │   └── tabs/devices/    # Các phần của tab Thiết bị: form thêm, bộ lọc, nhập Excel
│       │   ├── tabs/automations/ # Kịch bản một chạm và các ô chọn điều kiện
│       │   └── tabs/health/     # Các phần của tab Sức khỏe: nhập số đo, thuốc, cảm biến trong nhà, biểu đồ, chia sẻ, ngưỡng, báo cáo
│       └── utils/               # API helper & Excel helper
├── mobile/                      # Ứng dụng Flutter
│   ├── pubspec.yaml
│   └── lib/
│       ├── main.dart
│       ├── models/
│       ├── screens/             # Login, MainTab, Home, SpaceDeviceManagement, Energy, Automation, AiAlerts, Health, Activity, UserManagement, Settings
│       ├── services/            # ApiService (services/api/ chia theo nhóm API) & WebSocketService
│       ├── theme/
│       ├── utils/
│       └── widgets/             # home/, spaces/, automation/, ai/, users/, health/: các phần của từng màn hình
├── data/                        # File Excel mẫu (Nhà/Phòng, Thiết bị, Tài khoản)
├── commands/
├── sensors/
└── Readme.md
```

---

## 4. Yêu cầu môi trường

Để chạy đầy đủ toàn bộ hệ thống, cần chuẩn bị:

- **Microsoft SQL Server** (cổng mặc định `1433`).
- **Rust & Cargo** (phiên bản hỗ trợ Rust edition 2021).
- **Node.js & npm** (để chạy Web Dashboard).
- **Flutter SDK** (`^3.13.5`, để chạy Mobile/Desktop App).
- **PlatformIO** (VS Code extension hoặc CLI) + **Wokwi Simulator** (để biên dịch và mô phỏng ESP32).
- **Docker & Docker Compose** (để chạy broker MQTT riêng).

---

## 5. Hướng dẫn chạy dự án

### Bước 1: Khởi tạo Cơ sở dữ liệu (SQL Server)

1. Mở SQL Server Management Studio (SSMS) hoặc Azure Data Studio / công cụ kết nối SQL Server.
2. Tạo database tên `smarthome`:
   ```sql
   CREATE DATABASE smarthome;
   GO
   ```
3. Mở file [`backend/src/db/smarthome.sql`](backend/src/db/smarthome.sql) và chạy các lệnh DDL khởi tạo bảng (`roles`, `users`, `user_sessions`, `houses`, `rooms`, `devices`, `guest_access`, `device_logs`, `sensor_data`, `ai_alerts`, `ai_suggestions`, `automations`, `energy_logs`, `password_resets`).
   > **Lưu ý:** File `smarthome.sql` có kèm các đoạn truy vấn kiểm tra/cập nhật thử ở phần cuối, bạn chỉ cần chạy phần tạo bảng, index và dữ liệu seed phù hợp với nhu cầu. Khi backend khởi động, server cũng tự động kiểm tra và bổ sung các bảng/cột còn thiếu như `energy_logs`, `password_resets`, `ai_alerts`, `ai_suggestions`, `is_online`, `current_state`.

---

### Bước 2: Cấu hình và chạy Backend (Rust)

1. Di chuyển vào thư mục `backend/`:
   ```bash
   cd backend
   ```
2. Tạo hoặc kiểm tra file `backend/.env`:
   ```env
   MSSQL_HOST=127.0.0.1
   MSSQL_PORT=1433
   MSSQL_USER=sa
   MSSQL_PASSWORD=<MAT_KHAU_SQL_SERVER_CUA_BAN>
   MSSQL_DATABASE=smarthome

   JWT_SECRET=<CHUOI_BI_MAT_JWT>

   PORT=3000

   # Mã các chip ESP32 trong nhà (cách nhau bằng dấu phẩy)
   ALLOWED_CHIP_IDS=QTRUNG000001
   # Bật khi mở ra internet: mã OTP chỉ in ở terminal backend
   # APP_ENV=production

   # Gửi mã OTP đặt lại mật khẩu qua email (tùy chọn). Có đủ thì mã chỉ đi qua email.
   # SMTP_HOST=smtp.gmail.com
   # SMTP_PORT=587
   # SMTP_USER=<email dùng để gửi>
   # SMTP_PASS='<mật khẩu ứng dụng>'
   ```
   Với Gmail, `SMTP_PASS` là **mật khẩu ứng dụng** 16 ký tự, không phải mật khẩu đăng nhập: bật xác minh 2 bước cho tài khoản Google rồi tạo tại https://myaccount.google.com/apppasswords. Nên dùng một email riêng cho việc này. Mỗi tài khoản chỉ xin được 1 mã mỗi phút và 5 mã mỗi giờ.
3. Tạo broker MQTT riêng (chỉ cần một lần):
   ```bash
   bash mosquitto/setup.sh
   ```
   Script tạo mật khẩu ngẫu nhiên, ghi `MQTT_HOST/PORT/USER/PASS` vào `backend/.env`, ghi mật khẩu chip vào `esp32_firmware/include/secrets.h` rồi chạy Mosquitto ở cổng 1883. Mỗi chip chỉ gửi và nhận được topic của chính nó. Thêm chip khác: `bash mosquitto/setup.sh MA_CHIP`.
   > **Không mở cổng 1883 ra internet** vì MQTT ở đây không mã hóa. Điều khiển từ xa đi qua backend.
4. Chạy Backend:
   ```bash
   cargo run
   ```
   Khi khởi động thành công, server sẽ lắng nghe tại:
   - REST API: `http://127.0.0.1:3000/api/v1`
   - WebSocket: `ws://127.0.0.1:3000/ws`

---

### Bước 3: Biên dịch và mô phỏng ESP32 trên Wokwi

Mã chip và mật khẩu nằm trong `esp32_firmware/include/secrets.h` do `backend/mosquitto/setup.sh` tạo (chưa có thì firmware không build được). Có hai bản build:

| Lệnh | Dùng cho | Wi-Fi | Broker |
|---|---|---|---|
| `pio run -e esp32dev` | Mô phỏng Wokwi | `Wokwi-GUEST` | `host.wokwi.internal` (máy đang chạy mô phỏng) |
| `pio run -e esp32real -t upload` | Chip thật | `WIFI_SSID`, `WIFI_PASSWORD` trong `secrets.h` | `MQTT_HOST_LAN` trong `secrets.h` |

- **Sơ đồ chân (GPIO)** theo [`esp32_firmware/diagram.json`](esp32_firmware/diagram.json):
  - `GPIO 2`: Đèn LED vàng (Đèn thông minh) — `smarthome/QTRUNG000001/light`
  - `GPIO 4`: Đèn LED xanh (Quạt thông minh) — `smarthome/QTRUNG000001/fan`
  - `GPIO 12`: Công tắc vật lý Đèn
  - `GPIO 14`: Công tắc vật lý Quạt
  - `GPIO 15`: Cảm biến nhiệt độ & độ ẩm **DHT22**
  - `GPIO 36 (VP)`: Cảm biến ánh sáng **LDR**
  - `GPIO 13`: Cảm biến chuyển động **PIR**
  - `GPIO 27`: Nút **SOS** (giữ 1,5 giây)
  - `GPIO 26`: Đèn LED đỏ báo tình trạng SOS (nối qua điện trở 220 Ω)
  - `GPIO 21 (SDA)`, `GPIO 22 (SCL)`: **MAX30102** và **MLX90614**, chỉ dùng ở chip thật
- **Nối cảm biến đo sức khỏe (chip thật)**: hai cảm biến mắc song song trên cùng hai dây I2C.

  | Chân cảm biến | Nối vào ESP32 |
  |---|---|
  | `VIN` (hoặc `VCC`) | `3V3`, không dùng `5V` |
  | `GND` | `GND` |
  | `SDA` | `GPIO 21` |
  | `SCL` | `GPIO 22` |

  - Cần mua: ESP32 DevKit, MAX30102, MLX90614 loại 3,3 V, nút nhấn, LED kèm điện trở 220 Ω, breadboard và dây nối. Thiếu MLX90614 thì vẫn đo được nhịp tim và SpO2.
  - Hai cảm biến này **không đo được huyết áp**. Hãy dùng máy đo thông thường rồi nhập tay.
  - Nên đo cùng lúc với một máy đo SpO2 kẹp ngón tay để biết cảm biến lệch bao nhiêu trước khi dùng.
- **Cách chạy**:
  1. Mở thư mục `esp32_firmware/` trong VS Code đã cài đặt **PlatformIO IDE** và **Wokwi Simulator**.
  2. Build firmware bằng PlatformIO (tạo `.pio/build/esp32dev/firmware.bin` và `firmware.elf`):
     ```bash
     cd esp32_firmware
     pio run -e esp32dev
     ```
  3. Mở file `diagram.json` và nhấn **Start Simulation (Play)** trên Wokwi.
  4. Khi kết nối thành công, ESP32 tự gửi gói tin Discovery lên `smarthome/discovery` để Web/Mobile có thể dùng tính năng **Quét thiết bị (Wokwi)** thêm vào nhà.

---

### Bước 4: Chạy Web Dashboard (React + Vite)

1. Di chuyển vào thư mục `web/`:
   ```bash
   cd web
   ```
2. Kiểm tra file `web/.env`:
   ```env
   VITE_API_URL=http://127.0.0.1:3000/api/v1
   ```
   *(Nếu backend chạy qua tên miền/ngrok hoặc IP LAN khác, cập nhật lại `VITE_API_URL` tương ứng; `WS_URL` sẽ tự động suy ra từ `VITE_API_URL` nếu không đặt `VITE_WS_URL`.)*
3. Cài đặt thư viện và chạy ở chế độ phát triển:
   ```bash
   npm install
   npm run dev
   ```
4. Mở trình duyệt truy cập địa chỉ Vite hiển thị trên terminal (mặc định `http://localhost:5173`).

---

### Bước 5: Chạy Mobile App (Flutter)

1. Di chuyển vào thư mục `mobile/`:
   ```bash
   cd mobile
   ```
2. Khi chạy thử, app tự gọi backend trên máy tính: `http://127.0.0.1:3000` (Linux, Chrome) hoặc `http://10.0.2.2:3000` (máy ảo Android). Với điện thoại thật dùng chung Wi-Fi, truyền địa chỉ IP của máy tính:
   ```bash
   flutter run --dart-define=API_URL=http://<IP_MAY_TINH>:3000/api/v1
   ```
   Bản phát hành (`flutter build apk`) dùng địa chỉ trong [`api_service.dart`](mobile/lib/services/api_service.dart). Có thể đổi địa chỉ trong tab **Cài đặt** sau khi đăng nhập.
3. Tải dependencies và chạy ứng dụng:
   ```bash
   flutter pub get
   flutter run
   ```

---

### Bước 6: Thông báo khi tắt app (tùy chọn)

Chưa làm bước này thì SOS và cảnh báo vẫn hiện khi web hoặc app đang mở. Cần tài khoản Google; gói miễn phí của Firebase là đủ.

1. Vào [Firebase Console](https://console.firebase.google.com), tạo project. Không cần bật Google Analytics.
2. Thêm app Android với package name `com.example.mobile`, tải `google-services.json` rồi đặt vào `mobile/android/app/`.
3. Vào **Project settings → Service accounts → Generate new private key**. Lưu file tải về thành `backend/firebase-service-account.json` và thêm vào `backend/.env`:
   ```env
   FCM_SERVICE_ACCOUNT=firebase-service-account.json
   ```
4. Chạy lại backend (log hiện `[PUSH] Đã bật thông báo đẩy`), cài lại app rồi đăng nhập và cho phép thông báo. Tab **Cài đặt** phải ghi "Nhận SOS khi app đã tắt: đang bật".

Hai file trên không được đưa lên git; file service account là khóa bí mật. Điện thoại cần Android 7 trở lên và có Google Play services.

---

### Bước 7: Sao lưu dữ liệu

```bash
cd backend && bash backup/backup.sh
```

- Lần đầu, script tạo khóa `BACKUP_KEY` trong `backend/.env`. **Hãy chép khóa này sang nơi khác**, ví dụ trình quản lý mật khẩu: mất khóa là không mở được bản sao lưu.
- Khởi động lại backend. Từ đó backend tự sao lưu mỗi ngày một lần khi đang chạy, giữ 14 bản mới nhất trong `~/smarthome-backups` (đổi bằng `BACKUP_DIR` và `BACKUP_KEEP` trong `.env`).
- File đã được mã hóa nên có thể chép sang USB hoặc ổ đĩa mạng. Nên làm việc này định kỳ, vì bản sao lưu nằm cùng máy sẽ mất theo nếu ổ cứng hỏng.
- Xem thử một bản: `bash backup/restore.sh TÊN_FILE` khôi phục vào database riêng `smarthome_restore`. Thêm `--replace` để ghi đè database đang dùng (script sẽ hỏi lại).
- SQL Server phải chạy bằng Docker trên cùng máy. Nếu container không gắn volume, **xóa container là mất dữ liệu**, nên cần sao lưu trước khi đụng tới nó.

---

### Chạy kiểm thử

```bash
cd backend && cargo test      # điều kiện tự động hóa, lọc sự kiện WebSocket, chặn dò mật khẩu, ngưỡng và xu hướng sức khỏe, lịch uống thuốc, theo dõi cảm biến trong nhà, vắng nhà, hạn mức tiền điện, SOS, phiên đo bằng ESP32
cd web && npm test             # câu điều kiện của luật, kịch bản một chạm, đọc file Excel, định dạng số đo, tiền điện, vắng nhà
cd mobile && flutter test     # lưu phiên đăng nhập, quyền của khách, màn Sức khỏe, quét giấy khám, kịch bản một chạm, lịch nhắc thuốc trên điện thoại, tiền điện, vắng nhà, màn SOS, màn đo bằng cảm biến
cd esp32_firmware && pio test -e native   # tính nhịp tim và SpO2 từ tín hiệu mẫu, không cần chip
```

[`backend/tests/e2e.py`](backend/tests/e2e.py) thử toàn bộ luồng (đăng nhập, quyền, MQTT, tự động hóa, quyền riêng tư của sổ sức khỏe, đo bằng ESP32, SOS, thông báo đẩy qua máy chủ Firebase giả). Script tạo dữ liệu thử, nên chỉ chạy với database và broker riêng để kiểm thử, qua các biến môi trường ghi ở đầu file.

Cách chạy dễ nhất là để [`run_e2e.sh`](backend/tests/run_e2e.sh) tự dựng SQL Server và broker tạm, chạy xong thì xóa (cần Docker và khoảng 2 GB RAM trống):

```bash
bash backend/tests/run_e2e.sh
```

**Tự kiểm thử khi push**: [`.github/workflows/test.yml`](.github/workflows/test.yml) chạy tất cả các bài trên và biên dịch thử web, firmware mỗi lần push. Xem kết quả ở tab **Actions** trên GitHub.

---

## 6. Danh sách API chính (Backend)

| Nhóm | Method & Endpoint | Mô tả |
| :--- | :--- | :--- |
| **WebSocket** | `GET /ws?token=<JWT>` | Nhận sự kiện realtime `SENSOR_UPDATE`, `DEVICE_UPDATE`, `AI_ALERT`, `AI_SUGGESTION`, `HEALTH_ALERT`, `HEALTH_CHANGED`, `MEDICATION_DUE` (ba loại này chỉ gửi cho người được xem hồ sơ), `SOS_CHANGED`, `AWAY_CHANGED` (thành viên trong nhà, trừ Khách) và gửi `TOGGLE_DEVICE` |
| **Auth** | `POST /api/v1/auth/register` | Đăng ký tài khoản Chủ nhà (`Owner`) |
| | `POST /api/v1/auth/login` | Đăng nhập và nhận JWT token |
| | `POST /api/v1/auth/logout` | Đăng xuất, hủy phiên ở máy chủ |
| | `GET /api/v1/auth/me` | Lấy thông tin người dùng hiện tại |
| | `POST /api/v1/auth/forgot-password` | Tạo mã OTP 6 chữ số khôi phục mật khẩu |
| | `POST /api/v1/auth/reset-password` | Xác nhận OTP và đặt lại mật khẩu mới |
| **Không gian** | `GET/POST /api/v1/houses`, `PUT/DELETE /api/v1/houses/{id}` | Quản lý danh sách ngôi nhà theo hộ gia đình |
| | `GET/POST /api/v1/rooms`, `PUT/DELETE /api/v1/rooms/{id}` | Quản lý phòng theo ngôi nhà |
| **Thiết bị** | `GET/POST /api/v1/devices`, `PUT/DELETE /api/v1/devices/{id}` | Quản lý thiết bị IoT |
| | `GET /api/v1/devices/discover` | Lấy danh sách thiết bị phát hiện qua MQTT Discovery |
| | `POST /api/v1/devices/{id}/control` | Bật/tắt thiết bị (gửi lệnh MQTT & broadcast WebSocket) |
| **Tự động hóa** | `GET/POST /api/v1/automations`, `DELETE /api/v1/automations/{id}` | Quản lý kịch bản IF–THEN |
| | `POST /api/v1/automations/{id}/toggle` | Bật/tắt kịch bản tự động hóa |
| | `GET/POST /api/v1/scenes`, `PUT/DELETE /api/v1/scenes/{id}` | Kịch bản một chạm: `{"name", "actions": [{"device_id", "is_on"}]}` |
| | `POST /api/v1/scenes/{id}/run` | Chạy kịch bản, trả về số thiết bị đã gửi lệnh và tên thiết bị mất kết nối |
| **Điện năng** | `GET /api/v1/energy/analytics?period=day\|week\|month` | Thống kê sản lượng (kWh), chi phí và công suất đỉnh |
| | `GET/PUT /api/v1/energy/budget` | Tiền điện tháng này, dự báo, đơn giá và hạn mức. Khách không xem được; chỉ Chủ nhà và Admin sửa |
| **Vắng nhà** | `GET/PUT /api/v1/away` | Trạng thái và cảm biến đang canh; bật/tắt bằng `{"is_on"}` |
| | `PUT /api/v1/away/settings` | `{"lights", "lights_from", "lights_to", "scene_id"}`, chỉ Chủ nhà và Admin |
| **AI** | `GET /api/v1/ai/alerts` | Danh sách cảnh báo bất thường Z-Score |
| | `POST /api/v1/ai/simulate-anomaly` | Kiểm thử phát hiện bất thường trên cảm biến thật |
| | `GET /api/v1/ai/suggestions` | Danh sách gợi ý thông minh đang chờ duyệt |
| | `POST /api/v1/ai/suggestions/analyze` | Kích hoạt AI quét thói quen & cảm biến |
| | `POST /api/v1/ai/suggestions/{id}/apply` | Áp dụng gợi ý (tạo automation hoặc bật/tắt ngay) |
| | `POST /api/v1/ai/suggestions/{id}/dismiss` | Bỏ qua gợi ý |
| **Sức khỏe** | `GET/POST /api/v1/health/profiles`, `PUT/DELETE /api/v1/health/profiles/{id}` | Hồ sơ mà người gọi được xem |
| | `GET/POST /api/v1/health/profiles/{id}/readings`, `DELETE /api/v1/health/readings/{id}` | Số đo (`?kind=&days=`) |
| | `GET/PUT /api/v1/health/profiles/{id}/thresholds` | Ngưỡng nhắc nhở và ngưỡng khẩn |
| | `GET/PUT /api/v1/health/profiles/{id}/viewers`, `GET /api/v1/health/members` | Ai được xem hoặc nhập giúp |
| | `GET /api/v1/health/profiles/{id}/report` | Số liệu cho báo cáo mang đi khám (`?days=`) |
| | `GET /api/v1/health/profiles/{id}/trends` | Trung bình 7 ngày qua so với 4 tuần trước đó của chính người đó |
| | `GET/POST /api/v1/health/profiles/{id}/documents`, `GET /api/v1/health/documents/{id}/image`, `DELETE /api/v1/health/documents/{id}` | Giấy khám: danh sách, lưu ảnh kèm chỉ số, xem ảnh, xóa |
| | `GET /api/v1/health/profiles/{id}/export` | Tải toàn bộ dữ liệu của một hồ sơ |
| | `GET/POST /api/v1/health/profiles/{id}/medications`, `PUT/DELETE /api/v1/health/medications/{id}` | Thuốc và lịch uống |
| | `POST /api/v1/health/medications/{id}/stock` | Nhập số viên đang có hoặc cộng thêm khi mới mua |
| | `GET/POST /api/v1/health/profiles/{id}/appointments`, `PUT/DELETE /api/v1/health/appointments/{id}` | Lịch tái khám |
| | `GET /api/v1/health/profiles/{id}/doses`, `POST /api/v1/health/medications/{id}/doses` | Các lần uống hôm nay; xác nhận, bỏ qua hoặc hoàn tác |
| | `GET/PUT /api/v1/health/profiles/{id}/care` | Theo dõi bằng cảm biến trong nhà: cài đặt và số liệu mới nhất |
| | `POST /api/v1/health/profiles/{id}/measure` | Bắt đầu đo bằng ESP32 (`{"chip_id"}`), trả về mã phiên |
| | `GET/DELETE /api/v1/health/measure/{id}`, `POST /api/v1/health/measure/{id}/save` | Tiến độ và kết quả, dừng đo, lưu kết quả |
| | `GET /api/v1/health/alerts`, `POST /api/v1/health/alerts/{id}/ack` | Cảnh báo sức khỏe và xác nhận đã biết |
| **Lịch sử** | `GET /api/v1/activity` | Các lần bật/tắt thiết bị (`?device_id=&source=&cursor=`) |
| **SOS** | `GET /api/v1/sos`, `POST /api/v1/sos/{id}/handle` | SOS trong 24 giờ qua; nhận xử lý |
| | `POST /api/v1/push/devices` | Đăng ký điện thoại nhận thông báo đẩy |
| **Người dùng** | `GET/POST /api/v1/users`, `PUT/DELETE /api/v1/users/{id}` | Quản lý tài khoản phụ (`Admin`, `Member`, `Guest`) |
| **Khách** | `GET/POST /api/v1/guests`, `POST /api/v1/guests/{id}/revoke` | Cấp và thu hồi quyền điều khiển có thời hạn |

---

## 7. Dữ liệu Excel mẫu

Thư mục [`data/`](data/) có sẵn các file Excel mẫu phục vụ kiểm thử tính năng nhập dữ liệu hàng loạt:
- `Danh_Sach_Nha_Phong_2026-11-18.xlsx`
- `Danh_Sach_Thiet_Bi_2026-11-18.xlsx`
- `SmartHome_Accounts_2026-11-18.xlsx`
