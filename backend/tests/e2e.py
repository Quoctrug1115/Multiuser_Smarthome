#!/usr/bin/env python3
"""Kiểm tra đầu-cuối: đăng nhập, phân quyền, WebSocket, tự động hóa và nhật ký.

Chỉ chạy với database và broker MQTT dành cho thử nghiệm, vì script tạo tài khoản mới
và đóng vai một ESP32. Chỉ cần Python 3, không cần cài thêm gói.

    API_URL=http://127.0.0.1:3100 MQTT_ADDR=127.0.0.1:1884 \
        MQTT_USER=backend MQTT_PASS=... python3 backend/tests/e2e.py

MQTT_USER/MQTT_PASS là tài khoản backend của broker thử; ESP32 giả dùng chung tài khoản này.
"""
import base64
import json
import os
import socket
import struct
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from urllib.parse import urlparse

if not (os.environ.get("API_URL") and os.environ.get("MQTT_ADDR")):
    sys.exit(__doc__)
API = os.environ["API_URL"].rstrip("/")
MQTT_HOST, MQTT_PORT = os.environ["MQTT_ADDR"].split(":")
MQTT_USER, MQTT_PASS = os.environ.get("MQTT_USER", ""), os.environ.get("MQTT_PASS", "")
RUN = os.urandom(4).hex()
failed = 0


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(("ĐẠT  " if ok else "HỎNG ") + name + ("" if ok else f"  -> {detail}"), flush=True)


def wait_for(cond, seconds=8):
    end = time.time() + seconds
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.1)
    return False


def call(method, path, body=None, token=None, headers=None):
    req = urllib.request.Request(API + "/api/v1" + path, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    data = json.dumps(body).encode() if body is not None else None
    try:
        with urllib.request.urlopen(req, data, timeout=15) as res:
            raw, status = res.read(), res.status
    except urllib.error.HTTPError as e:
        raw, status = e.read(), e.code
    try:
        return status, json.loads(raw)
    except ValueError:
        return status, raw.decode(errors="replace")


class Esp32:
    """ESP32 giả: nhận lệnh ở .../control và trả trạng thái ở .../state như firmware thật."""

    def __init__(self, chip):
        self.chip = chip
        self.commands = []  # lệnh đèn, quạt
        self.times = []  # thời điểm nhận lệnh hẹn giờ
        self.sock = socket.create_connection((MQTT_HOST, int(MQTT_PORT)), 8)
        self.sock.settimeout(None)  # ESP32 có thể im lặng lâu giữa hai lệnh
        login = self._str(MQTT_USER) + self._str(MQTT_PASS) if MQTT_USER else b""
        flags = b"\xc2" if login else b"\x02"
        self._send(0x10, self._str("MQTT") + b"\x04" + flags + b"\x00\x78" + self._str("esp_" + os.urandom(4).hex()) + login)
        self._send(0x82, b"\x00\x01" + self._str(f"smarthome/{chip}/+/control") + b"\x00")
        threading.Thread(target=self._read, daemon=True).start()

    @staticmethod
    def _str(text):
        raw = text.encode()
        return struct.pack(">H", len(raw)) + raw

    def _send(self, head, body):
        size, n = b"", len(body)
        while True:
            n, d = divmod(n, 128)
            size += bytes([d | (128 if n else 0)])
            if not n:
                break
        self.sock.sendall(bytes([head]) + size + body)

    def _exact(self, n):
        buf = b""
        while len(buf) < n:
            part = self.sock.recv(n - len(buf))
            if not part:
                raise ConnectionError
            buf += part
        return buf

    def _read(self):
        try:
            while True:
                head, n, shift = self._exact(1)[0], 0, 0
                while True:
                    b = self._exact(1)[0]
                    n |= (b & 127) << shift
                    shift += 7
                    if not b & 128:
                        break
                body = self._exact(n)
                if head >> 4 == 3:
                    size = struct.unpack(">H", body[:2])[0]
                    channel = body[2 : 2 + size].decode().split("/")[2]
                    is_on = body[2 + size :].decode() == "ON"
                    if channel == "timer":
                        self.times.append(time.time())
                    else:
                        self.commands.append((channel, is_on))
                    self.state(channel, is_on, "mqtt")
        except (ConnectionError, OSError):
            pass

    def publish(self, path, payload, retain=False):
        self._send(0x31 if retain else 0x30, self._str(f"smarthome/{self.chip}/{path}") + json.dumps(payload).encode())

    def state(self, channel, is_on, source):
        self.publish(f"{channel}/state", {"is_on": is_on, "status": "ON" if is_on else "OFF", "source": source}, True)

    def telemetry(self, **values):
        self.publish("telemetry", values)


class Ws:
    def __init__(self, token):
        url = urlparse(API)
        self.events, self.closed = [], False
        self.sock = socket.create_connection((url.hostname, url.port), 8)
        self.sock.settimeout(None)
        key = base64.b64encode(os.urandom(16)).decode()
        path = "/ws" + (f"?token={token}" if token else "")
        self.sock.sendall(
            f"GET {path} HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode()
        )
        self.file = self.sock.makefile("rb")
        self.status = int(self.file.readline().split()[1])
        while self.file.readline().strip():
            pass
        if self.status == 101:
            threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        try:
            while True:
                n = self.file.read(2)[1] & 127
                if n == 126:
                    n = struct.unpack(">H", self.file.read(2))[0]
                self.events.append(json.loads(self.file.read(n)))
        except (IndexError, ValueError, OSError):
            self.closed = True

    def toggle(self, device_id, is_on):
        raw = json.dumps({"action": "TOGGLE_DEVICE", "device_id": device_id, "is_on": is_on}).encode()
        mask = os.urandom(4)
        head = bytes([0x81, 0x80 | len(raw)]) if len(raw) < 126 else bytes([0x81, 0xFE]) + struct.pack(">H", len(raw))
        self.sock.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(raw)))


def new_home(tag):
    email = f"{tag}_{RUN}@test.vn"
    status, body = call("POST", "/auth/register", {"name": tag, "email": email, "password": "matkhau1"})
    assert status in (200, 201), body
    chip, token = f"{tag}{RUN}", body["token"]
    ids = {}
    for name, kind, path in [("Đèn thử", "light", "light"), ("Quạt thử", "fan", "fan"), ("Đèn hẹn giờ", "light", "timer"), ("Cảm biến", "sensor", "telemetry")]:
        status, dev = call("POST", "/devices", {"name": name, "device_type": kind, "mqtt_topic": f"smarthome/{chip}/{path}"}, token)
        assert status in (200, 201), dev
        ids[path] = dev["id"]
    return email, token, ids, Esp32(chip)


def is_on(token, device_id):
    return next(d for d in call("GET", "/devices", token=token)[1] if d["id"] == device_id)["is_on"]


a_mail, a, a_dev, a_esp = new_home("a")
b_mail, b, b_dev, b_esp = new_home("b")

# Luật hẹn giờ cần chờ tới phút sau, nên tạo trước rồi kiểm tra ở cuối
a_esp.state("timer", True, "mqtt")
at = datetime.now(timezone(timedelta(hours=7))) + timedelta(minutes=1)
due = at.replace(second=0, microsecond=0).timestamp()
timer_status, timer = call("POST", "/automations", {"name": "Hẹn giờ", "condition_text": f"Thời gian đạt {at:%H:%M}", "action_text": "Tắt Đèn hẹn giờ (OFF)"}, a)

print("\n-- Đăng nhập và mật khẩu")
check("sai mật khẩu bị từ chối", call("POST", "/auth/login", {"email": a_mail, "password": "sai"})[0] == 401)
check("không có token bị từ chối", call("GET", "/devices")[0] == 401)
_, body = call("POST", "/auth/forgot-password", {"email": b_mail}, headers={"X-Forwarded-For": "1.2.3.4"})
check("yêu cầu từ internet không nhận được mã OTP", "dev_otp" not in body, body)
_, body = call("POST", "/auth/forgot-password", {"email": b_mail})
status, _ = call("POST", "/auth/reset-password", {"email": b_mail, "otp": body.get("dev_otp"), "new_password": "matkhau2"})
check("đổi mật khẩu bằng OTP", status == 200, body)
check("đổi mật khẩu thì token cũ hết dùng được", call("GET", "/auth/me", token=b)[0] == 401)
check("WebSocket cũng từ chối token cũ", Ws(b).status == 401)
status, body = call("POST", "/auth/login", {"email": b_mail, "password": "matkhau2"})
check("đăng nhập bằng mật khẩu mới", status == 200, body)
b = body["token"]

print("\n-- Phiên đăng nhập")
login = lambda mail, ip=None, password="matkhau1": call("POST", "/auth/login", {"email": mail, "password": password}, headers={"X-Forwarded-For": ip} if ip else None)
m_mail = f"thanhvien_{RUN}@test.vn"
status, member = call("POST", "/users", {"name": "Thành viên", "email": m_mail, "password": "matkhau1", "role": "Member"}, a)
m1, m2 = login(m_mail)[1]["token"], login(m_mail)[1]["token"]
check("đăng xuất hủy phiên ở máy chủ", call("POST", "/auth/logout", token=m1)[0] == 204 and call("GET", "/devices", token=m1)[0] == 401)
check("phiên khác của cùng người vẫn dùng được", call("GET", "/devices", token=m2)[0] == 200)
ws_m = Ws(m2)
call("PUT", f"/users/{member['id']}", {"is_active": False}, a)
check("khóa tài khoản có hiệu lực ngay", call("GET", "/devices", token=m2)[0] == 401)
kicked_from = time.time()
x_mail = f"sexoa_{RUN}@test.vn"
_, gone = call("POST", "/users", {"name": "Sẽ xóa", "email": x_mail, "password": "matkhau1", "role": "Member"}, a)
x = login(x_mail)[1]["token"]
call("DELETE", f"/users/{gone['id']}", token=a)
check("xóa tài khoản có hiệu lực ngay", call("GET", "/devices", token=x)[0] == 401)
for _ in range(5):
    login(b_mail, "9.9.9.9", "sai")
status, body = login(b_mail, "9.9.9.9", "matkhau2")
check("sai 5 lần thì tạm chặn, kể cả nhập đúng sau đó", status == 429 and "phút" in body["error"], body)
check("người ở địa chỉ khác không bị vạ lây", login(b_mail, "8.8.8.8", "matkhau2")[0] == 200)

print("\n-- WebSocket")
check("không có token bị từ chối", Ws(None).status == 401)
check("token sai bị từ chối", Ws("abc.def.ghi").status == 401)
ws_a, ws_b = Ws(a), Ws(b)
check("token đúng kết nối được", ws_a.status == 101 and ws_b.status == 101)
time.sleep(0.5)
a_esp.telemetry(temperature=25, humidity=60, lux=500, motion=False)
seen = wait_for(lambda: any(e["type"] == "SENSOR_UPDATE" for e in ws_a.events))
time.sleep(0.5)
check("chủ hộ nhận số liệu của mình", seen)
check("hộ khác không nhận được", not ws_b.events, ws_b.events)
ws_b.toggle(a_dev["fan"], True)
time.sleep(1)
check("hộ khác không bật được thiết bị", not a_esp.commands, a_esp.commands)
check("hộ khác bị chặn qua API", call("POST", f"/devices/{a_dev['fan']}/control", {"is_on": True}, b)[0] == 404)

print("\n-- Khách")
g_mail = f"khach_{RUN}@test.vn"
status, guest = call("POST", "/guests", {"name": "Khách", "email": g_mail, "password": "matkhau1", "duration_hours": 2}, a)
check("tạo khách có thời hạn", status == 201 and guest["device_count"] == 3, guest)
v_mail = f"xem_{RUN}@test.vn"
status, _ = call("POST", "/users", {"name": "Chỉ xem", "email": v_mail, "password": "matkhau1", "role": "Guest"}, a)
g = call("POST", "/auth/login", {"email": g_mail, "password": "matkhau1"})[1]["token"]
v = call("POST", "/auth/login", {"email": v_mail, "password": "matkhau1"})[1]["token"]
check("khách còn hạn bật được đèn", call("POST", f"/devices/{a_dev['light']}/control", {"is_on": True}, g)[0] == 200)
check("khách không được cấp quyền thì bị chặn", call("POST", f"/devices/{a_dev['light']}/control", {"is_on": False}, v)[0] == 403)
check("danh sách ghi đúng quyền", [d["can_control"] for d in call("GET", "/devices", token=v)[1]] == [False] * 4)
check("khách không tạo được khách khác", call("POST", "/guests", {"email": "x@y.z"}, g)[0] == 403)
listed = {x["guest_name"]: x["status"] for x in call("GET", "/guests", token=a)[1]}
check("chủ hộ xem được danh sách khách", listed == {"Khách": "ACTIVE"}, listed)
check("hộ khác không thấy khách", call("GET", "/guests", token=b)[1] == [])
check("hộ khác không thu hồi được", call("POST", f"/guests/{guest['id']}/revoke", token=b)[0] == 404)
check("thu hồi quyền", call("POST", f"/guests/{guest['id']}/revoke", token=a)[0] == 200)
check("khách bị thu hồi không bật/tắt được nữa", call("POST", f"/devices/{a_dev['light']}/control", {"is_on": False}, g)[0] == 403)
ws_g = Ws(g)
wait_for(lambda: len(a_esp.commands) >= 1)
before = len(a_esp.commands)
ws_g.toggle(a_dev["light"], False)
time.sleep(1)
check("khách bị thu hồi cũng bị chặn qua WebSocket", len(a_esp.commands) == before, a_esp.commands)

print("\n-- Tự động hóa theo cảm biến")
status, body = call("POST", "/automations", {"name": "mơ hồ", "condition_text": "khi nào đó", "action_text": "Bật Quạt thử"}, a)
check("điều kiện không hiểu được bị từ chối", status == 400, body)
status, rule = call("POST", "/automations", {"name": "Làm mát", "condition_text": "Nhiệt độ > 30", "action_text": "Bật Quạt thử (ON)"}, a)
check("tạo luật và chọn đúng quạt", status == 201 and rule["device_id"].lower() == a_dev["fan"], rule)
check("khách không tắt được luật", call("POST", f"/automations/{rule['id']}/toggle", {"is_active": False}, g)[0] == 403)
a_esp.commands.clear()
b_esp.telemetry(temperature=40, humidity=60, lux=500, motion=False)
time.sleep(1)
check("số liệu của hộ khác không kích hoạt luật", not a_esp.commands, a_esp.commands)
ws_a.events.clear()
a_esp.telemetry(humidity=60)
time.sleep(1)
check("cảm biến lỗi thì báo thiếu số, không bịa", [e["data"]["temperature"] for e in ws_a.events if e["type"] == "SENSOR_UPDATE"] == [None], ws_a.events)
check("gói tin thiếu nhiệt độ không kích hoạt luật", not a_esp.commands, a_esp.commands)
a_esp.telemetry(temperature=33, humidity=60, lux=500, motion=False)
check("nóng quá ngưỡng thì quạt tự bật", wait_for(lambda: a_esp.commands == [("fan", True)]), a_esp.commands)
check("trạng thái quạt được cập nhật", wait_for(lambda: is_on(a, a_dev["fan"])))
a_esp.telemetry(temperature=33)
time.sleep(1)
a_esp.commands.clear()
a_esp.state("fan", False, "button")
wait_for(lambda: not is_on(a, a_dev["fan"]))
for _ in range(3):
    a_esp.telemetry(temperature=34)
    time.sleep(0.4)
check("người dùng tự tắt thì luật không bật lại ngay", not a_esp.commands, a_esp.commands)
a_esp.telemetry(temperature=28)
time.sleep(0.5)
a_esp.telemetry(temperature=34)
check("mát rồi nóng lại thì luật chạy lại", wait_for(lambda: a_esp.commands == [("fan", True)]), a_esp.commands)
call("POST", f"/automations/{rule['id']}/toggle", {"is_active": False}, a)
a_esp.state("fan", False, "button")
wait_for(lambda: not is_on(a, a_dev["fan"]))
a_esp.commands.clear()
a_esp.telemetry(temperature=28)
time.sleep(0.5)
a_esp.telemetry(temperature=36)
time.sleep(1)
check("luật đã tắt thì không chạy", not a_esp.commands, a_esp.commands)

print("\n-- Tự động hóa theo giờ")
check("tạo luật theo giờ", timer_status == 201 and timer["condition_type"] == "schedule", timer)
early = [t for t in a_esp.times if t < due]
check("tới giờ thì đèn tự tắt", wait_for(lambda: a_esp.times, 70), a_esp.commands)
check("không chạy trước giờ", not early, early)
time.sleep(6)
check("chỉ chạy một lần", len(a_esp.times) == 1, a_esp.times)

check("tài khoản bị khóa cũng bị ngắt WebSocket", wait_for(lambda: ws_m.closed, 70 - min(60, time.time() - kicked_from)))

print(f"\n{'TẤT CẢ ĐẠT' if not failed else f'{failed} MỤC HỎNG'}")
sys.exit(bool(failed))
