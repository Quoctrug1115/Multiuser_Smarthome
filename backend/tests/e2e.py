#!/usr/bin/env python3
"""Kiểm tra đầu-cuối: đăng nhập, phân quyền, WebSocket, tự động hóa và nhật ký.

Chỉ chạy với database và broker MQTT dành cho thử nghiệm, vì script tạo tài khoản mới
và đóng vai một ESP32. Chỉ cần Python 3, không cần cài thêm gói.

    API_URL=http://127.0.0.1:3100 MQTT_ADDR=127.0.0.1:1884 \
        MQTT_USER=backend MQTT_PASS=... python3 backend/tests/e2e.py

MQTT_USER/MQTT_PASS là tài khoản backend của broker thử; ESP32 giả dùng chung tài khoản này.

Muốn kiểm tra cả thông báo đẩy thì thêm FCM_PORT=<cổng trống>: script đóng vai máy chủ Firebase ở
cổng đó. Backend thử phải chạy với FCM_ENDPOINT=http://127.0.0.1:<cổng> và FCM_SERVICE_ACCOUNT là một
file khóa tự tạo có token_uri=http://127.0.0.1:<cổng>/token. Không dùng khóa Firebase thật.

Có thêm SQL_CONTAINER (container SQL Server thử) và MSSQL_SA_PASSWORD thì kiểm tra được cả những việc
phải chờ nhiều ngày, bằng cách lùi ngày trong database thử.
"""
import base64
import json
import os
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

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


SQL_CONTAINER = os.environ.get("SQL_CONTAINER")


def sql(text):
    """Chạy câu lệnh trên database thử, để không phải chờ nhiều ngày."""
    subprocess.run(["docker", "exec", "-i", "-e", "SQLCMDPASSWORD=" + os.environ["MSSQL_SA_PASSWORD"], SQL_CONTAINER, "/opt/mssql-tools18/bin/sqlcmd",
                    "-C", "-b", "-I", "-f", "65001", "-S", "localhost", "-U", "sa", "-d", "smarthome_e2e", "-Q", text], check=True, stdout=subprocess.DEVNULL)


class Esp32:
    """ESP32 giả: nhận lệnh ở .../control và trả trạng thái ở .../state như firmware thật."""

    def __init__(self, chip):
        self.chip = chip
        self.commands = []  # lệnh đèn, quạt
        self.times = []  # thời điểm nhận lệnh hẹn giờ
        self.measures = []  # lệnh đo
        self.acks = []  # mã SOS đã được máy chủ xác nhận
        self.sock = socket.create_connection((MQTT_HOST, int(MQTT_PORT)), 8)
        self.sock.settimeout(None)  # ESP32 có thể im lặng lâu giữa hai lệnh
        login = self._str(MQTT_USER) + self._str(MQTT_PASS) if MQTT_USER else b""
        flags = b"\xc2" if login else b"\x02"
        self._send(0x10, self._str("MQTT") + b"\x04" + flags + b"\x00\x78" + self._str("esp_" + os.urandom(4).hex()) + login)
        self._send(0x82, b"\x00\x01" + self._str(f"smarthome/{chip}/+/control") + b"\x00" + self._str(f"smarthome/{chip}/sos/ack") + b"\x00")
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
                    if channel == "sos":
                        self.acks.append(body[2 + size :].decode())
                        continue
                    if channel == "measure":
                        self.measures.append(json.loads(body[2 + size :]))
                        continue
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


class FakeFirebase(BaseHTTPRequestHandler):
    """Máy chủ Firebase giả: cấp token rồi ghi lại các thông báo nhận được."""

    grants, sent, gone = [], [], set()

    def do_POST(self):
        raw = self.rfile.read(int(self.headers["Content-Length"])).decode()
        status, body = 200, {}
        if self.path == "/token":
            claims = parse_qs(raw)["assertion"][0].split(".")[1]
            self.grants.append(json.loads(base64.urlsafe_b64decode(claims + "==")))
            body = {"access_token": "the-gia", "expires_in": 3600}
        else:
            message = json.loads(raw)["message"]
            self.sent.append((self.path, self.headers["Authorization"], message))
            status = 404 if message["fid"] in self.gone else 200
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


FCM_PORT = os.environ.get("FCM_PORT")
if FCM_PORT:
    threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", int(FCM_PORT)), FakeFirebase).serve_forever, daemon=True).start()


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
# Hộ B: cùng giờ đó nhưng kèm điều kiện cảm biến, một luật đúng và một luật sai
b_esp.state("timer", True, "mqtt")
b_esp.telemetry(temperature=40)
at_rules = [call("POST", "/automations", {"name": name, "condition_text": f"Lúc {at:%H:%M} và {extra}", "action_text": action}, b)[0]
            for name, extra, action in [("Nóng thì tắt", "Nhiệt độ > 35", "Tắt Đèn hẹn giờ (OFF)"), ("Chưa đủ nóng", "Nhiệt độ > 90", "Bật Đèn thử (ON)")]]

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
check("hộ khác không nhận được", a_esp.chip not in json.dumps(ws_b.events), ws_b.events)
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

print("\n-- Luật nhiều điều kiện")
vn_now = datetime.now(timezone(timedelta(hours=7)))
hours = lambda start, end: f"từ {vn_now + timedelta(hours=start):%H:%M} đến {vn_now + timedelta(hours=end):%H:%M}"
multi = lambda text, action="Bật Quạt thử (ON)": call("POST", "/automations", {"name": "Nhiều điều kiện", "condition_text": text, "action_text": action}, a)
for text in ["Nhiệt độ > 30 và", "Nhiệt độ > 30 và trời đẹp", "sau 18:00 và trước 23:00", "Nhiệt độ > 30 và " + "x" * 300]:
    check(f"từ chối '{text[:32]}'", multi(text)[0] == 400)
status, both = multi(f"Có chuyển động và Nhiệt độ > 30 và {hours(-1, 1)}")
_, late = multi(f"Nhiệt độ > 30 và {hours(2, 3)}", "Bật Đèn thử (ON)")
a_esp.state("light", False, "button")
wait_for(lambda: not is_on(a, a_dev["light"]))
a_esp.commands.clear()
for values in [{"temperature": 34, "motion": False}, {"temperature": 25, "motion": True}, {"motion": True}]:
    a_esp.telemetry(**values)
    time.sleep(0.5)
check("mới đúng một phần thì chưa chạy", status == 201 and not a_esp.commands, (both, a_esp.commands))
a_esp.telemetry(temperature=34, motion=True)
check("đúng hết thì chạy", wait_for(lambda: a_esp.commands == [("fan", True)]), a_esp.commands)
time.sleep(0.5)
check("ngoài khung giờ thì không chạy", a_esp.commands == [("fan", True)], a_esp.commands)
for r in (both, late):
    call("DELETE", f"/automations/{r['id']}", token=a)

print("\n-- Kịch bản một chạm")
act = lambda **want: [{"device_id": a_dev[k], "is_on": v} for k, v in want.items()]
scene = lambda method, path="", body=None, token=a: call(method, "/scenes" + path, body, token)
status, made = scene("POST", body={"name": " Đi ngủ ", "actions": act(light=False, fan=False)})
sid = made.get("id")
check("tạo kịch bản", status == 201, made)
check("cả nhà xem được danh sách", [(s["name"], [(x["device"], x["is_on"]) for x in s["actions"]]) for s in scene("GET")[1]] == [("Đi ngủ", [("Đèn thử", False), ("Quạt thử", False)])], scene("GET"))
for name, actions in [("", act(light=True)), ("Trống", []), ("Cảm biến", act(telemetry=True)), ("Nhà khác", [{"device_id": b_dev["light"], "is_on": True}])]:
    check(f"từ chối kịch bản sai '{name}'", scene("POST", body={"name": name, "actions": actions})[0] == 400)
check("Khách không xem, không chạy, không tạo được", [scene("GET", token=v)[0], scene("POST", f"/{sid}/run", token=v)[0], scene("POST", body={"name": "x", "actions": act(light=True)}, token=v)[0]] == [403] * 3)
check("hộ khác không thấy, không chạy, không xóa được", [scene("GET", token=b)[1], scene("POST", f"/{sid}/run", token=b)[0], scene("DELETE", f"/{sid}", token=b)[0]] == [[], 404, 404])
wait_for(lambda: is_on(a, a_dev["fan"]))
a_esp.commands.clear()
status, ran = scene("POST", f"/{sid}/run")
check("một nút gửi lệnh tới mọi thiết bị", status == 200 and ran == {"sent": 2, "missed": []} and wait_for(lambda: sorted(a_esp.commands) == [("fan", False), ("light", False)]), (ran, a_esp.commands))
logged = [(i["device"], i["rule"], i["is_on"], i["person"]) for i in call("GET", "/activity?source=scene", token=a)[1]["items"]]
check("lịch sử chỉ ghi thiết bị thật sự đổi", logged == [("Quạt thử", "Đi ngủ", False, "a")], logged)
check("sửa kịch bản", scene("PUT", f"/{sid}", {"name": "Về nhà", "actions": act(light=True)})[0] == 200 and scene("GET")[1][0]["name"] == "Về nhà")
check("xóa kịch bản", scene("DELETE", f"/{sid}")[0] == 204 and scene("GET")[1] == [] and scene("POST", f"/{sid}/run")[0] == 404)

print("\n-- Lịch sử hoạt động")
history = lambda token, query="": call("GET", "/activity" + query, token=token)
status, page = history(a)
items = page["items"]
check("ghi đủ ai, luật nào, kịch bản nào, công tắc nào", status == 200 and {i["source"] for i in items} == {"app", "button", "automation", "scene"}, page)
ran = next(i for i in items if i["rule"] == "Làm mát")
check("luật tự chạy ghi tên luật và lý do", (ran["rule"], ran["is_on"], ran["device"]) == ("Làm mát", True, "Quạt thử") and "30" in ran["reason"], ran)
check("bật trên app ghi tên người bấm", next(i for i in items if i["source"] == "app")["person"] == "Khách", items)
check("mới nhất trước", [i["created_at"] for i in items] == sorted((i["created_at"] for i in items), reverse=True))
check("lọc theo thiết bị và cách bật", {i["device_id"] for i in history(a, f"?device_id={a_dev['light']}")[1]["items"]} == {a_dev["light"]} and {i["source"] for i in history(a, "?source=button")[1]["items"]} == {"button"})
check("Khách không xem được, hộ khác không thấy", history(v)[0] == 403 and not {i["device_id"] for i in history(b)[1]["items"]} & set(a_dev.values()) and history(b, f"?device_id={a_dev['fan']}")[1]["items"] == [])
check("vị trí trang sai bị từ chối", history(a, "?cursor=abc")[0] == 400)
for i in range(60):
    a_esp.state("fan", i % 2 == 0, "button")
total = len(items) + 60
seen_ids, cursor, pages = [], "", 0
wait_for(lambda: len(history(a, "?source=button")[1]["items"]) == 50)
time.sleep(1)
while cursor is not None and pages < 5:
    page = history(a, f"?cursor={cursor}" if cursor else "")[1]
    seen_ids += [i["id"] for i in page["items"]]
    cursor, pages = page["next"], pages + 1
check("xem hết các trang, không sót không trùng", len(seen_ids) == len(set(seen_ids)) == total and pages == 2, (len(seen_ids), total, pages))
a_esp.state("fan", False, "button")
wait_for(lambda: not is_on(a, a_dev["fan"]))

print("\n-- Sức khỏe: quyền riêng tư")
H = "/health/profiles"
member = lambda name, role="Member": (call("POST", "/users", {"name": name, "email": f"{name}_{RUN}@test.vn", "password": "matkhau1", "role": role}, a)[1]["id"], login(f"{name}_{RUN}@test.vn")[1]["token"])
(u_id, u), (w_id, w), (ad_id, ad) = member("me"), member("con"), member("quantri", "Admin")
status, mine = call("POST", H, {"for_self": True, "full_name": "Mẹ", "birth_date": "1970-05-01", "emergency_phone": "0901 234 567"}, u)
check("tự tạo hồ sơ của mình", status == 201, mine)
pid = mine["id"]
check("mỗi người chỉ có một hồ sơ", call("POST", H, {"for_self": True, "full_name": "Mẹ", "birth_date": "1970-05-01"}, u)[0] == 409)
bp = {"kind": "blood_pressure", "value": 120, "value2": 80}
status, r1 = call("POST", f"{H}/{pid}/readings", bp, u)
check("ghi số đo và xếp mức", status == 201 and r1["level"] == "normal", r1)
everyone = {"Chủ nhà": a, "Admin": ad, "thành viên khác": w, "Khách": g, "hộ khác": b}
paths = [("GET", f"{H}/{pid}/readings"), ("GET", f"{H}/{pid}/thresholds"), ("GET", f"{H}/{pid}/viewers"), ("GET", f"{H}/{pid}/export"), ("GET", f"{H}/{pid}/report"), ("GET", f"{H}/{pid}/trends"), ("DELETE", f"{H}/{pid}"), ("DELETE", f"/health/readings/{r1['id']}")]
writes = [("POST", f"{H}/{pid}/readings", bp), ("PUT", f"{H}/{pid}", {"full_name": "x", "birth_date": "1970-05-01"}), ("PUT", f"{H}/{pid}/viewers", [{"user_id": w_id}]), ("PUT", f"{H}/{pid}/thresholds", {"kind": "spo2", "limits": {}})]
for who, token in everyone.items():
    leaks = [p for m, p in paths if call(m, p, token=token)[0] != 404] + [p for m, p, d in writes if call(m, p, d, token)[0] != 404]
    seen = [p for p in call("GET", H, token=token)[1] if p["id"] == pid]
    check(f"{who} không thấy hồ sơ chưa được chia sẻ", not leaks and not seen, leaks or seen)
check("chính chủ vẫn đủ dữ liệu", len(call("GET", f"{H}/{pid}/readings", token=u)[1]) == 1)

share = lambda viewers, token=u: call("PUT", f"{H}/{pid}/viewers", viewers, token)
v_id = call("GET", "/auth/me", token=v)[1]["id"]
b_id = call("GET", "/auth/me", token=b)[1]["id"]
check("không chia sẻ được cho Khách", share([{"user_id": v_id}])[0] == 400)
check("không chia sẻ được cho hộ khác", share([{"user_id": b_id}])[0] == 400)
check("chia sẻ quyền xem", share([{"user_id": w_id, "can_edit": False}])[0] == 200)
check("người được chia sẻ xem được", len(call("GET", f"{H}/{pid}/readings", token=w)[1]) == 1)
check("quyền xem thì không ghi được", call("POST", f"{H}/{pid}/readings", bp, w)[0] == 403)
check("quyền xem thì không chia sẻ tiếp được", share([{"user_id": ad_id}], w)[0] == 403)
check("Chủ nhà vẫn không thấy", call("GET", f"{H}/{pid}/readings", token=a)[0] == 404)
check("cho nhập giúp", share([{"user_id": w_id, "can_edit": True}])[0] == 200 and call("POST", f"{H}/{pid}/readings", bp, w)[0] == 201)

print("\n-- Sức khỏe: số đo và cảnh báo")
sockets = {"me": Ws(u), "con": Ws(w), "Chủ nhà": Ws(a), "Khách": Ws(v), "hộ khác": Ws(b)}
time.sleep(0.5)
add = lambda kind, value, value2=None, token=u, **more: call("POST", f"{H}/{pid}/readings", {"kind": kind, "value": value, "value2": value2, **more}, token)
status, r = add("blood_pressure", 185, 121)
check("vượt mức khẩn", status == 201 and r["level"] == "urgent", r)
alerts_of = lambda ws: [e["data"] for e in ws.events if e["type"] == "HEALTH_ALERT"]
check("mẹ và người được chia sẻ nhận cảnh báo", wait_for(lambda: alerts_of(sockets["me"]) and alerts_of(sockets["con"])))
time.sleep(0.5)
leaked = [who for who in ("Chủ nhà", "Khách", "hộ khác") if any(e["type"].startswith("HEALTH") for e in sockets[who].events)]
check("người khác không nhận gì qua WebSocket", not leaked, leaked)
check("cảnh báo nhắc gọi 115", "115" in alerts_of(sockets["con"])[0]["message"])
listed = call("GET", "/health/alerts", token=w)[1]
check("danh sách cảnh báo chỉ cho người được xem", len(listed) == 1 and call("GET", "/health/alerts", token=a)[1] == [], listed)
check("người lạ không xác nhận được cảnh báo", call("POST", f"/health/alerts/{listed[0]['id']}/ack", token=a)[0] == 404)
check("xác nhận đã biết", call("POST", f"/health/alerts/{listed[0]['id']}/ack", token=w)[0] == 204 and call("GET", "/health/alerts", token=u)[1][0]["acked_by"] == "con")
add("heart_rate", 110), add("heart_rate", 112)
check("mức nhắc nhở không lặp lại liên tục", len(call("GET", "/health/alerts", token=u)[1]) == 2)
old = (datetime.now(timezone.utc) - timedelta(days=3)).isoformat()
add("spo2", 85, measured_at=old)
check("nhập bù số cũ thì không báo động", len(call("GET", "/health/alerts", token=u)[1]) == 2)
bad = [add("temperature", 375), add("blood_pressure", 80, 120), add("blood_pressure", 120), add("spo2", 98, measured_at=(datetime.now(timezone.utc) + timedelta(hours=1)).isoformat())]
check("chặn số vô lý và thời điểm tương lai", [s for s, _ in bad] == [400] * 4, bad)
check("đường huyết chưa có ngưỡng thì không xếp mức", add("glucose", 7.5)[1]["level"] is None)
limits = lambda kind, value: call("PUT", f"{H}/{pid}/thresholds", {"kind": kind, "limits": value}, u)
check("ngưỡng ngược bị từ chối", limits("glucose", {"notice_high": 15, "urgent_high": 7})[0] == 400)
check("tự đặt ngưỡng", limits("glucose", {"notice_high": 7, "urgent_high": 15})[0] == 200 and add("glucose", 7.5)[1]["level"] == "notice")
limits("heart_rate", {})
check("tắt nhắc nhở cho một chỉ số", add("heart_rate", 200)[1]["level"] is None)
limits("heart_rate", None)
check("quay về ngưỡng mặc định", add("heart_rate", 200)[1]["level"] == "urgent")
latest = next(p for p in call("GET", H, token=u)[1] if p["id"] == pid)["latest"]
check("số mới nhất của từng chỉ số", latest["blood_pressure"]["value"] == 185 and latest["glucose"]["level"] == "notice", latest)
data = call("GET", f"{H}/{pid}/export", token=u)[1]
check("xuất toàn bộ dữ liệu của mình", len(data["readings"]) >= 8 and data["shared_with"], data)

status, report = call("GET", f"{H}/{pid}/report?days=30", token=w)
section = next(k for k in report["kinds"] if k["kind"] == "blood_pressure")
check("người được chia sẻ xem được báo cáo", status == 200 and report["profile"]["full_name"] == "Mẹ", report)
check("báo cáo tóm tắt đúng", section["stats"]["max"] == 185 and section["stats"]["min"] == 120 and section["urgent"] == 1 and section["stats2"]["max"] == 121, section)
check("báo cáo theo đúng khoảng thời gian", "spo2" in str(report["kinds"]) and "spo2" not in str(call("GET", f"{H}/{pid}/report?days=2", token=u)[1]["kinds"]))

print("\n-- Sức khỏe: giấy khám")
D = f"{H}/{pid}/documents"
photo = b"\xff\xd8\xff\xe0" + os.urandom(1_500_000)
last_week = (datetime.now(timezone(timedelta(hours=7))) - timedelta(days=7)).strftime("%Y-%m-%d")
paper = {"examined_on": last_week, "place": "Bệnh viện Quận 1", "conclusion": "Tăng huyết áp độ 1", "image": base64.b64encode(photo).decode(),
         "readings": [{"kind": "blood_pressure", "value": 145, "value2": 92}, {"kind": "weight", "value": 58.5}]}


def raw_image(doc, token):
    req = urllib.request.Request(f"{API}/api/v1/health/documents/{doc}/image", headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req, timeout=15) as res:
            return res.status, res.read(), dict(res.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read(), {}


alerts_before = len(call("GET", "/health/alerts", token=u)[1])
readings_before = len(call("GET", f"{H}/{pid}/readings?days=30", token=u)[1])
status, doc = call("POST", D, paper, w)
check("người nhập giúp lưu được giấy khám", status == 201, doc)
status, docs = call("GET", D, token=u)
check("giấy khám đủ thông tin, không kèm ảnh", status == 200 and docs[0]["place"] == "Bệnh viện Quận 1" and docs[0]["examined_on"] == last_week and [r["value"] for r in docs[0]["readings"]] == [145, 58.5] and "image" not in docs[0], docs)
status, got_photo, headers = raw_image(doc["id"], u)
check("ảnh gốc tải về đúng từng byte", status == 200 and got_photo == photo and headers.get("content-type") == "image/jpeg" and headers.get("cache-control") == "no-store", (status, len(got_photo), headers))
from_paper = [r for r in call("GET", f"{H}/{pid}/readings?days=30", token=u)[1] if r["source"] == "document"]
check("số trên giấy vào sổ đúng ngày khám", len(from_paper) == 2 and all(r["measured_at"].startswith(last_week) for r in from_paper), from_paper)
check("giấy cũ không gây báo động", len(call("GET", "/health/alerts", token=u)[1]) == alerts_before)
leaks = [who for who, t in {"Chủ nhà": a, "Khách": v, "hộ khác": b}.items() if [call("GET", D, token=t)[0], raw_image(doc["id"], t)[0], call("POST", D, paper, t)[0], call("DELETE", f"/health/documents/{doc['id']}", token=t)[0]] != [404] * 4]
check("người không được chia sẻ không thấy giấy khám", not leaks, leaks)
share([{"user_id": w_id, "can_edit": False}])
check("người chỉ xem không thêm, không xóa được", raw_image(doc["id"], w)[0] == 200 and call("POST", D, paper, w)[0] == 403 and call("DELETE", f"/health/documents/{doc['id']}", token=w)[0] == 403)
share([{"user_id": w_id, "can_edit": True}])
tomorrow = (datetime.now(timezone.utc) + timedelta(days=2)).strftime("%Y-%m-%d")
bad = [call("POST", D, {**paper, **x}, u)[0] for x in ({"examined_on": tomorrow}, {"image": base64.b64encode(b"<svg/>").decode()}, {"image": "???"}, {"readings": [{"kind": "weight", "value": 5850}]}, {"readings": paper["readings"] + [{"kind": "weight", "value": 60}]}, {"image": base64.b64encode(photo[:4] + bytes(5 * 1024 * 1024)).decode()})]
check("giấy sai bị từ chối, không lưu dở dang", bad == [400] * 6 and len(call("GET", D, token=u)[1]) == 1, bad)
report = call("GET", f"{H}/{pid}/report?days=30", token=u)[1]
check("báo cáo có lần đi khám", [d["conclusion"] for d in report["documents"]] == ["Tăng huyết áp độ 1"] and call("GET", f"{H}/{pid}/report?days=2", token=u)[1]["documents"] == [], report["documents"])
check("bản xuất có giấy khám", call("GET", f"{H}/{pid}/export", token=u)[1]["documents"][0]["place"] == "Bệnh viện Quận 1")
status, _ = call("DELETE", f"/health/documents/{doc['id']}", token=u)
check("xóa giấy khám xóa cả ảnh và số đo của nó", status == 204 and raw_image(doc["id"], u)[0] == 404 and len(call("GET", f"{H}/{pid}/readings?days=30", token=u)[1]) == readings_before)
check("để lại một tờ để thử xóa cả hồ sơ", call("POST", D, paper, u)[0] == 201)

print("\n-- Sức khỏe: lịch tái khám")
VN = timezone(timedelta(hours=7))
P = f"{H}/{pid}/appointments"
day = lambda n: (datetime.now(VN) + timedelta(days=n)).strftime("%Y-%m-%d")
visit = {"due_on": day(10), "due_time": "08:30", "place": "Bệnh viện Quận 1", "note": "Nhịn ăn sáng"}
status, ap = call("POST", P, visit, w)
check("người nhập giúp thêm được lịch", status == 201, ap)
aid = ap["id"]
visits = lambda token=u: call("GET", P, token=token)[1]
check("lịch hẹn đủ thông tin", visits() == [{**visit, "id": aid, "done": False}], visits())
leaks = [who for who, t in {"Chủ nhà": a, "Khách": v, "hộ khác": b}.items() if [call("GET", P, token=t)[0], call("POST", P, visit, t)[0], call("PUT", f"/health/appointments/{aid}", visit, t)[0], call("DELETE", f"/health/appointments/{aid}", token=t)[0]] != [404] * 4]
check("người không được chia sẻ không thấy, không sửa được lịch", not leaks, leaks)
share([{"user_id": w_id, "can_edit": False}])
check("người chỉ xem thấy nhưng không sửa được lịch", len(visits(w)) == 1 and [call("POST", P, visit, w)[0], call("PUT", f"/health/appointments/{aid}", visit, w)[0], call("DELETE", f"/health/appointments/{aid}", token=w)[0]] == [403] * 3)
bad = [call("POST", P, {**visit, **x}, u)[0] for x in ({"due_on": day(-1)}, {"due_on": day(4000)}, {"due_time": "25:00"}, {"place": "x" * 201})]
check("lịch hẹn sai bị từ chối", bad == [400] * 4, bad)
check("dời lịch và xác nhận đã khám", call("PUT", f"/health/appointments/{aid}", {**visit, "due_on": day(12), "due_time": None, "done": True}, u)[0] == 204 and (visits()[0]["due_on"], visits()[0]["due_time"], visits()[0]["done"]) == (day(12), None, True), visits())
check("không dời về ngày đã qua", call("PUT", f"/health/appointments/{aid}", {**visit, "due_on": day(-2)}, u)[0] == 400)
check("bản xuất có lịch hẹn", call("GET", f"{H}/{pid}/export", token=u)[1]["appointments"][0]["place"] == "Bệnh viện Quận 1")
check("xóa lịch", call("DELETE", f"/health/appointments/{aid}", token=u)[0] == 204 and visits() == [])
docs_before = len(call("GET", D, token=u)[1])
check("ngày tái khám sai thì không lưu giấy", call("POST", D, {**paper, "follow_up_on": day(-1)}, u)[0] == 400 and len(call("GET", D, token=u)[1]) == docs_before and visits() == [])
status, doc = call("POST", D, {**paper, "follow_up_on": day(14)}, u)
check("lưu giấy khám tạo luôn lịch tái khám", status == 201 and [(x["due_on"], x["place"]) for x in visits()] == [(day(14), "Bệnh viện Quận 1")], visits())
call("DELETE", f"/health/documents/{doc['id']}", token=u)
check("xóa giấy khám vẫn giữ lịch hẹn", len(visits()) == 1)
visit_alerts = lambda who: [e["data"] for e in sockets[who].events if e["type"] == "HEALTH_ALERT" and e["data"]["kind"] == "appointment"]
call("POST", P, {**visit, "due_on": day(1)}, u)
if SQL_CONTAINER:
    # Trước 8 giờ sáng chỉ nhắc lịch của hôm nay, từ 8 giờ thì nhắc lịch ngày mai
    near = 1 if datetime.now(VN).hour >= 8 else 0
    sql(f"UPDATE dbo.health_appointments SET due_on = '{day(near)}', due_time = '23:59', reminded = 0 WHERE due_on = '{day(14)}';"
        f"INSERT INTO dbo.health_appointments (id, profile_id, due_on, due_time, place) VALUES (NEWID(), '{pid}', '{day(0)}', '00:00', N'Đã qua giờ')")
    check("nhắc trước lịch tái khám", wait_for(lambda: visit_alerts("me") and visit_alerts("con"), 30))
    time.sleep(21)
    check("chỉ nhắc một lần, bỏ lịch đã qua và lịch vừa tự nhập cho ngày mai", len(visit_alerts("me")) == 1 and visit_alerts("me")[0]["message"].startswith("Ngày mai" if near else "Hôm nay"), visit_alerts("me"))
    check("người khác không nhận nhắc lịch tái khám", not any(visit_alerts(who) for who in ("Chủ nhà", "Khách", "hộ khác")))
for x in visits():
    call("DELETE", f"/health/appointments/{x['id']}", token=u)
share([{"user_id": w_id, "can_edit": True}])

print("\n-- Sức khỏe: nhắc uống thuốc")
M = f"{H}/{pid}/medications"
now_vn = datetime.now(VN)
soon = now_vn + timedelta(minutes=1 if now_vn.second < 50 else 2)
later = now_vn + timedelta(hours=1)
# Sau 23 giờ thì "một tiếng nữa" sang ngày khác: dùng luôn giờ sắp tới
later = later if later.date() == now_vn.date() else soon
body = {"name": "Amlodipine", "dose": "1 viên 5 mg", "times": [later.strftime("%H:%M")], "days": 127}
status, med = call("POST", M, body, u)
check("thêm thuốc", status == 201, med)
mid = med["id"]
doses = lambda token=u: call("GET", f"{H}/{pid}/doses", token=token)[1]
check("lần uống hôm nay", [d["status"] for d in doses()] == ["upcoming"], doses())
share([{"user_id": w_id, "can_edit": False}])
check("người chỉ xem thấy lịch thuốc", len(doses(w)) == 1)
mark = lambda st, due, token=u, m=mid: call("POST", f"/health/medications/{m}/doses", {"due_at": due, "status": st}, token)
dose_at = doses()[0]["due_at"]
leaks = [who for who, t in {"Chủ nhà": a, "Khách": v, "hộ khác": b}.items() if [call("GET", M, token=t)[0], call("GET", f"{H}/{pid}/doses", token=t)[0], call("POST", M, body, t)[0], call("PUT", f"/health/medications/{mid}", body, t)[0], call("DELETE", f"/health/medications/{mid}", token=t)[0], mark("taken", dose_at, t)[0]] != [404] * 6]
check("người không được chia sẻ không thấy, không sửa được", not leaks, leaks)
check("người chỉ xem không xác nhận hộ được", mark("taken", dose_at, w)[0] == 403)
share([{"user_id": w_id, "can_edit": True}])
check("người nhập giúp xác nhận hộ được", mark("taken", dose_at, w)[0] == 204 and doses()[0]["status"] == "taken" and doses()[0]["marked_by"] == "con")
check("không xác nhận hai lần", mark("taken", dose_at)[0] == 409)
check("hoàn tác", mark("pending", dose_at)[0] == 204 and doses()[0]["status"] == "upcoming")
meds = lambda token=u: next(m for m in call("GET", M, token=token)[1] if m["id"] == mid)
stock = lambda mode, amount, per=1, token=u: call("POST", f"/health/medications/{mid}/stock", {"mode": mode, "amount": amount, "per_dose": per}, token)[0]
check("chưa nhập số viên thì không theo dõi", (meds()["stock"], meds()["is_low"]) == (None, False), meds())
check("nhập số viên, tính ra ngày hết", stock("set", 12, 0.5) == 204 and (meds()["stock"], meds()["per_dose"], meds()["is_low"]) == (12, 0.5, False) and meds()["covered_until"] == day(23), (meds(), day(23)))
mark("taken", dose_at)
check("bấm đã uống thì trừ", meds()["stock"] == 11.5 and mark("taken", dose_at, w)[0] == 409 and meds()["stock"] == 11.5, meds())
check("hoàn tác cộng lại đúng số đã trừ", mark("pending", dose_at)[0] == 204 and mark("pending", dose_at)[0] == 204 and meds()["stock"] == 12, meds())
mark("skipped", dose_at)
check("bỏ qua thì không trừ", meds()["stock"] == 12)
mark("pending", dose_at)
threads = [threading.Thread(target=mark, args=("taken", dose_at, t)) for t in (u, w) * 4]
[t.start() for t in threads], [t.join() for t in threads]
check("nhiều người bấm cùng lúc chỉ trừ một lần", meds()["stock"] == 11.5, meds())
stock("set", 0.25, 0.5)
mark("pending", dose_at)
check("đã đếm lại thì hoàn tác không cộng thêm", meds()["stock"] == 0.25, meds())
mark("taken", dose_at)
check("không trừ quá số đang có, sửa ghi chú không đổi số viên", meds()["stock"] == 0 and call("PUT", f"/health/medications/{mid}", {**body, "note": "Uống sau ăn"}, u)[0] == 200 and meds()["stock"] == 0, meds())
mark("pending", dose_at)
check("mua thêm thì cộng vào", stock("add", 30) == 204 and meds()["stock"] == 30.25, meds())
bad = [stock("set", -1), stock("set", 1.3), stock("set", 10000), stock("add", None), stock("set", 5, 0)]
check("số viên sai bị từ chối", bad == [400] * 5, bad)
leaks = [stock("set", 1, 1, t) for t in (a, v, b)]
check("người khác không sửa được số viên", leaks == [404] * 3, leaks)
share([{"user_id": w_id, "can_edit": False}])
check("người chỉ xem thấy nhưng không sửa được số viên", meds(w)["stock"] == 30.25 and stock("set", 1, 1, w) == 403)
share([{"user_id": w_id, "can_edit": True}])
low_alerts = lambda who="me": [e["data"]["message"] for e in sockets[who].events if e["type"] == "HEALTH_ALERT" and e["data"]["kind"] == "medication_stock"]
low_before = len(low_alerts())
stock("set", 3)
check("sắp hết thì báo", wait_for(lambda: len(low_alerts()) == low_before + 1, 15) and "còn 3 viên" in low_alerts()[-1], low_alerts())
check("người khác không nhận báo hết thuốc", not any(low_alerts(who) for who in ("Chủ nhà", "Khách", "hộ khác")))
low_since = time.time()
check("giờ không có trong lịch bị từ chối", mark("taken", (datetime.now(timezone.utc) + timedelta(minutes=7, seconds=13)).isoformat())[0] == 400)
bad = [call("POST", M, {**body, **x}, u)[0] for x in ({"times": []}, {"times": ["25:00"]}, {"days": 0}, {"name": " "}, {"light_device_id": str(uuid.uuid4())}, {"light_device_id": a_dev["fan"]})]
check("lịch sai bị từ chối, và chỉ nhắc được bằng đèn", bad == [400] * 6, bad)
is_on = lambda name: next(d["is_on"] for d in call("GET", "/devices", token=a)[1] if d["id"] == a_dev[name])
call("POST", f"/devices/{a_dev['light']}/control", {"is_on": False}, a)
check("tắt đèn trước khi thử nhắc", wait_for(lambda: not is_on("light")))
due_seen = {who: len([e for e in ws.events if e["type"] == "MEDICATION_DUE"]) for who, ws in sockets.items()}
status, med2 = call("POST", M, {**body, "name": "Vitamin D", "times": [soon.strftime("%H:%M")], "light_device_id": a_dev["light"]}, u)
got = lambda who: len([e for e in sockets[who].events if e["type"] == "MEDICATION_DUE"]) > due_seen[who]
check("tới giờ thì báo người uống và người nhập giúp", wait_for(lambda: got("me") and got("con"), 130))
check("đèn nhắc tự bật", wait_for(lambda: is_on("light")))
check("người khác không nhận báo giờ thuốc", not any(got(who) for who in ("Chủ nhà", "Khách", "hộ khác")))
check("lời báo không có tên thuốc", "Vitamin" not in str([e for e in sockets["me"].events if e["type"] == "MEDICATION_DUE"]))
check("lần uống đang chờ xác nhận", next(p for p in call("GET", H, token=u)[1] if p["id"] == pid)["waiting_doses"] == 1 and any(d["status"] == "due" for d in doses()))
taken = lambda: next(m for m in call("GET", f"{H}/{pid}/report", token=u)[1]["medications"] if m["id"] == med2["id"])
check("vừa tới giờ thì báo cáo chưa tính là quên", (taken()["due"], taken()["missed"]) == (0, 0), taken())
mark("taken", next(d["due_at"] for d in doses() if d["name"] == "Vitamin D"), m=med2["id"])
check("báo cáo đếm lần đã uống", (taken()["due"], taken()["taken"], taken()["missed"]) == (1, 1, 0), taken())
mark("pending", next(d["due_at"] for d in doses() if d["name"] == "Vitamin D"), m=med2["id"])
wait_for(lambda: time.time() - low_since > 21, 25)
check("sắp hết chỉ báo một lần", len(low_alerts()) == low_before + 1, low_alerts())
stock("add", 30)
check("mua thêm rồi thì thôi báo, thôi theo dõi được", not meds()["is_low"] and stock("set", None) == 204 and meds()["stock"] is None, meds())
check("ngừng thuốc thì hết nhắc", call("PUT", f"/health/medications/{med2['id']}", {**body, "name": "Vitamin D", "times": [soon.strftime("%H:%M")], "is_active": False}, u)[0] == 200 and all(d["name"] != "Vitamin D" for d in doses()))
check("xóa thuốc", call("DELETE", f"/health/medications/{med2['id']}", token=u)[0] == 204 and len(call("GET", M, token=u)[1]) == 1)

print("\n-- Đo bằng cảm biến")
begin = lambda token, chip=a_esp.chip: call("POST", f"{H}/{pid}/measure", {"chip_id": chip}, token)
view = lambda sid, token=u: call("GET", f"/health/measure/{sid}", token=token)
count = lambda: len(call("GET", f"{H}/{pid}/readings?days=1", token=u)[1])
share([{"user_id": w_id, "can_edit": False}])
check("người không được nhập giúp thì không đo được", [begin(t)[0] for t in (a, v, b, w)] == [404, 404, 404, 403])
check("không dùng được máy đo của hộ khác", begin(u, b_esp.chip)[0] == 400)
status, m = begin(u)
sid = m["id"]
check("bắt đầu đo", status == 201 and view(sid)[1]["phase"] == "connecting", m)
check("chip nhận đúng mã phiên, không kèm thông tin người đo", wait_for(lambda: a_esp.measures == [{"action": "start", "id": sid}]), a_esp.measures)
share([{"user_id": w_id, "can_edit": True}])
check("máy đang đo thì người khác phải chờ", begin(w)[0] == 409)
check("chỉ người bấm đo xem được", [view(sid, t)[0] for t in (w, a, b)] == [404] * 3)
say = lambda esp=a_esp, i=None, **values: esp.publish("measure", {"id": i or sid, **values})
phase = lambda i=None: view(i or sid)[1]["phase"]
say(b_esp, status="done", heart_rate=60, spo2=99)
say(status="waiting_finger")
check("bỏ qua kết quả từ chip khác", wait_for(lambda: phase() == "waiting_finger"), view(sid))
say(status="measuring", progress=55)
check("theo dõi tiến độ", wait_for(lambda: view(sid)[1]["progress"] == 55))
check("chưa đo xong thì chưa lưu được", call("POST", f"/health/measure/{sid}/save", token=u)[0] == 404)
say(status="done", heart_rate=140, spo2=97, skin_temperature=34.26)
check("có kết quả", wait_for(lambda: phase() == "done") and view(sid)[1]["values"] == [{"kind": "heart_rate", "value": 140}, {"kind": "spo2", "value": 97}, {"kind": "skin_temperature", "value": 34.3}], view(sid))
before, urgent = count(), len(call("GET", "/health/alerts", token=u)[1])
check("người khác không lưu hộ được", call("POST", f"/health/measure/{sid}/save", token=w)[0] == 404 and count() == before)
check("xác nhận thì mới lưu", call("POST", f"/health/measure/{sid}/save", token=u)[0] == 204 and count() == before + 3)
check("bấm lưu lần nữa không tạo trùng", call("POST", f"/health/measure/{sid}/save", token=u)[0] == 404 and count() == before + 3)
latest = next(p for p in call("GET", H, token=u)[1] if p["id"] == pid)["latest"]
check("ghi nguồn là cảm biến ESP32", latest["heart_rate"]["source"] == "esp32" and latest["skin_temperature"]["level"] is None, latest)
check("số đo vượt ngưỡng vẫn cảnh báo", len(call("GET", "/health/alerts", token=u)[1]) == urgent + 1)
sid = begin(u)[1]["id"]
say(status="done", heart_rate=150, spo2=97, simulated=True)
check("số giả lập được đánh dấu", wait_for(lambda: phase() == "done") and view(sid)[1]["simulated"])
call("POST", f"/health/measure/{sid}/save", token=u)
latest = next(p for p in call("GET", H, token=u)[1] if p["id"] == pid)["latest"]
check("số giả lập không làm người nhà hoảng", latest["heart_rate"]["source"] == "simulated" and len(call("GET", "/health/alerts", token=u)[1]) == urgent + 1, latest)
sid = begin(u)[1]["id"]
say(status="failed", reason="removed")
check("đo hỏng thì nói rõ lý do", wait_for(lambda: phase() == "failed") and "rời cảm biến" in view(sid)[1]["error"], view(sid))
sid = begin(u)[1]["id"]
wait_for(lambda: a_esp.measures[-1] == {"action": "start", "id": sid})
a_esp.measures.clear()
check("dừng đo thì chip cũng dừng", call("DELETE", f"/health/measure/{sid}", token=u)[0] == 204 and wait_for(lambda: a_esp.measures == [{"action": "cancel", "id": sid}]), a_esp.measures)
sid = begin(w)[1]["id"]
share([])
say(status="done", heart_rate=70, spo2=98)
wait_for(lambda: view(sid, w)[1]["phase"] == "done")
before = count()
check("bị thu hồi quyền trong lúc đo thì không lưu được", call("POST", f"/health/measure/{sid}/save", token=w)[0] == 404 and count() == before)
share([{"user_id": w_id, "can_edit": True}])
silent = begin(u)[1]["id"]
silent_from = time.time()

print("\n-- SOS")
sos = lambda token: call("GET", "/sos", token=token)
phones = {who: f"may-{who}-{RUN}".encode("ascii", "ignore").decode().replace(" ", "") for who in ("con", "admin", "xem", "b")}
enabled = [call("POST", "/push/devices", {"token": phones[k]}, t) for k, t in (("con", w), ("admin", ad), ("xem", v), ("b", b))]
check("đăng ký nhận thông báo đẩy", [x[0] for x in enabled] == [200] * 4 and enabled[0][1]["enabled"] == bool(FCM_PORT), enabled)
check("mã thiết bị lạ bị từ chối", call("POST", "/push/devices", {"token": " "}, w)[0] == 400)
check("chưa bấm thì chưa có SOS", sos(w) == (200, []), sos(w))
FakeFirebase.sent.clear()
calls = lambda who: len([e for e in sockets[who].events if e["type"] == "SOS_CHANGED"])
press = "bam1" + RUN
for _ in range(3):
    a_esp.publish("sos", {"id": press})
check("chip nhận được xác nhận cho mỗi lần gửi", wait_for(lambda: a_esp.acks == [press] * 3), a_esp.acks)
check("cả nhà nhận SOS", wait_for(lambda: all(calls(who) == 1 for who in ("me", "con", "Chủ nhà"))), {k: calls(k) for k in sockets})
time.sleep(0.5)
check("Khách và hộ khác không nhận gì", calls("Khách") == 0 and calls("hộ khác") == 0)
check("gửi lặp lại chỉ báo một lần", calls("con") == 1 and len(sos(w)[1]) == 1, sos(w))
check("Khách không xem được SOS, hộ khác không thấy", sos(v)[0] == 403 and sos(b)[1] == [])
event = sos(w)[1][0]
check("số liên hệ khẩn cấp cho người được chia sẻ", [c["phone"] for c in event["contacts"]] == ["0901 234 567"], event)
check("người chưa được chia sẻ không thấy số liên hệ", sos(ad)[1][0]["contacts"] == [] and sos(a)[1][0]["contacts"] == [])
if FCM_PORT:
    to = lambda: sorted(m["fid"] for _, _, m in FakeFirebase.sent)
    check("đẩy tới đúng điện thoại trong nhà", wait_for(lambda: to() == sorted([phones["con"], phones["admin"]])), to())
    time.sleep(0.5)
    path, auth, message = FakeFirebase.sent[0]
    check("đẩy bằng token vừa xin", auth == "Bearer the-gia" and path.endswith("/messages:send") and FakeFirebase.grants[0]["scope"].endswith("firebase.messaging"), (path, auth))
    check("thông báo không có chi tiết", len(to()) == 2 and message["notification"]["body"] == "Có cảnh báo mới, mở app để xem" and message["data"] == {"kind": "sos"} and a_esp.chip not in str(message), message)
a_esp.publish("sos", {"id": "bam2" + RUN})
check("bấm lại khi chưa ai nhận thì báo lại, không tạo thêm", wait_for(lambda: calls("con") == 2) and len(sos(w)[1]) == 1, sos(w))
for wrong in ({"id": "x"}, {"id": "a b;c d"}, {}, "SOS"):
    a_esp.publish("sos", wrong)
nobody = Esp32("lachoac" + RUN)
nobody.publish("sos", {"id": press})
time.sleep(1)
check("gói tin sai và chip chưa thuộc nhà nào không được xác nhận", len(a_esp.acks) == 4 and not nobody.acks, (a_esp.acks, nobody.acks))
handle = lambda token: call("POST", f"/sos/{event['id']}/handle", token=token)[0]
check("Khách và hộ khác không nhận xử lý được", handle(v) == 403 and handle(b) == 409 and sos(w)[1][0]["handled_at"] is None)
check("nhận xử lý", handle(w) == 204 and sos(ad)[1][0]["handled_by"] == "con", sos(ad))
check("người bấm sau được báo là đã có người nhận", handle(ad) == 409 and sos(ad)[1][0]["handled_by"] == "con")
check("cả nhà được cập nhật khi có người nhận", wait_for(lambda: calls("me") >= 3), calls("me"))
FakeFirebase.sent.clear()
FakeFirebase.gone.add(phones["admin"])
con2 = login(f"con_{RUN}@test.vn")[1]["token"]
call("POST", "/push/devices", {"token": phones["con"]}, con2)
call("POST", "/auth/logout", token=con2)
a_esp.publish("sos", {"id": "bam3" + RUN})
check("bấm lại sau khi đã xử lý là việc mới", wait_for(lambda: len(sos(ad)[1]) == 2), sos(ad))
if FCM_PORT:
    wait_for(lambda: to())
    time.sleep(0.5)
    check("đăng xuất thì điện thoại hết nhận thông báo", to() == [phones["admin"]], to())
    FakeFirebase.sent.clear()
    a_esp.publish("sos", {"id": "bam4" + RUN})
    wait_for(lambda: len(a_esp.acks) == 6)
    time.sleep(1)
    check("máy đã gỡ app bị xóa khỏi danh sách", to() == [], to())
    call("POST", "/push/devices", {"token": phones["con"]}, w)
    add("heart_rate", 210)
    check("cảnh báo sức khỏe cũng được đẩy, chỉ tới người được xem", wait_for(lambda: to() == [phones["con"]]) and FakeFirebase.sent[0][2]["data"] == {"kind": "health"}, FakeFirebase.sent)
    check("dùng lại token, không xin mỗi lần", len(FakeFirebase.grants) == 1, len(FakeFirebase.grants))

time.sleep(max(0, 9 - (time.time() - silent_from)))
check("máy đo im lặng thì báo không trả lời", "không trả lời" in (view(silent)[1]["error"] or ""), view(silent))

print("\n-- Sức khỏe: hồ sơ không có tài khoản")
kid = {"full_name": "Bé Na", "birth_date": f"{datetime.now().year - 6}-01-01"}
check("thành viên thường không tạo được hồ sơ cho người khác", call("POST", H, kid, w)[0] == 403)
check("Khách không tạo được hồ sơ", call("POST", H, {**kid, "for_self": True}, v)[0] == 403)
status, na = call("POST", H, kid, a)
check("Chủ nhà tạo hồ sơ cho trẻ", status == 201, na)
check("Admin cùng quản lý, thành viên khác không thấy", call("GET", f"{H}/{na['id']}/viewers", token=ad)[0] == 200 and call("GET", f"{H}/{na['id']}/readings", token=w)[0] == 404)
check("trẻ em không bị áp ngưỡng người lớn", call("POST", f"{H}/{na['id']}/readings", {"kind": "heart_rate", "value": 115}, a)[1]["level"] is None)
care = f"{H}/{na['id']}/care"
watch = {"chip_id": a_esp.chip, "motion_enabled": True, "motion_hours": 4, "active_from": "07:00", "active_to": "21:00", "climate_enabled": True, "max_temperature": 35, "max_humidity": 80}
status, body = call("GET", care, token=a)
check("chưa theo dõi cảm biến khi chưa bật", status == 200 and body["settings"] is None and [c["chip_id"] for c in body["chips"]] == [a_esp.chip], body)
check("không chọn được cảm biến của hộ khác", call("PUT", care, {**watch, "chip_id": b_esp.chip}, a)[0] == 400)
for name, wrong in [("khung giờ ngược", {"active_from": "21:00", "active_to": "07:00"}), ("khung giờ ngắn hơn số giờ chờ", {"active_to": "10:00"}), ("số giờ quá nhỏ", {"motion_hours": 0.1}), ("nhiệt độ vô lý", {"max_temperature": 90})]:
    check(f"từ chối {name}", call("PUT", care, {**watch, **wrong}, a)[0] == 400)
check("bật theo dõi cảm biến", call("PUT", care, watch, a)[0] == 204)
a_esp.telemetry(temperature=29.5, humidity=61, lux=500, motion=True)
b_esp.telemetry(temperature=41, humidity=90, lux=500, motion=True)
seen = lambda: call("GET", care, token=ad)[1]
check("thấy số liệu mới nhất của phòng", wait_for(lambda: (seen()["latest"] or {}).get("temperature") == 29.5 and seen()["latest"]["last_motion"]), seen())
check("lưu đúng cài đặt", seen()["settings"] == watch, seen())
check("thành viên khác không xem được cảm biến theo dõi", call("GET", care, token=w)[0] == 404)
check("Chủ nhà không bật theo dõi được người có tài khoản", call("PUT", f"{H}/{pid}/care", watch, a)[0] == 404)
check("người chỉ được chia sẻ không đổi được theo dõi", call("PUT", f"{H}/{pid}/care", watch, w)[0] == 403)
check("bỏ chia sẻ thì mất quyền ngay", share([])[0] == 200 and call("GET", f"{H}/{pid}/readings", token=w)[0] == 404)
share([{"user_id": w_id}])
call("PUT", f"/users/{w_id}", {"role": "Guest"}, a)
check("chuyển thành Khách thì mất quyền ngay", call("GET", f"{H}/{pid}/readings", token=w)[0] == 404)
check("xóa tài khoản xóa luôn sổ sức khỏe", call("DELETE", f"/users/{u_id}", token=a)[0] == 204)
check("xóa được cả người đang được chia sẻ", call("DELETE", f"/users/{w_id}", token=a)[0] == 204)
check("xóa hồ sơ của trẻ", call("DELETE", f"{H}/{na['id']}", token=a)[0] == 204 and call("GET", H, token=a)[1] == [])

print("\n-- Sức khỏe: xu hướng")
_, own = call("POST", H, {"for_self": True, "full_name": "Hộ B", "birth_date": "1970-05-01"}, b)
trend_of = lambda: {x["kind"]: x for x in call("GET", f"{H}/{own['id']}/trends", token=b)[1]}
check("chưa đo thì chưa có xu hướng", trend_of() == {})
ago = lambda days: (datetime.now(timezone.utc) - timedelta(days=days)).isoformat()
measure = lambda kind, days, value, value2=None: call("POST", f"{H}/{own['id']}/readings", {"kind": kind, "value": value, "value2": value2, "measured_at": ago(days)}, b)
saved = [measure("blood_pressure", d, 122, 78)[0] for d in range(10, 16)] + [measure("blood_pressure", d, 133, 79)[0] for d in (0, 1, 2)]
measure("weight", 0, 60)
tr = trend_of()
check("so tuần này với mức thường ngày", set(saved) == {201} and (tr["blood_pressure"]["direction"], tr["blood_pressure"]["recent"], tr["blood_pressure"]["usual"]) == ("higher", {"value": 133.0, "value2": 79.0, "days": 3}, {"value": 122.0, "value2": 78.0, "days": 6}), tr)
check("ít số đo thì không kết luận", tr["weight"]["direction"] == "not_enough" and tr["weight"]["usual"] is None, tr)

print("\n-- Tiền điện")
devs = lambda token: {d["id"]: d for d in call("GET", "/devices", token=token)[1]}
put_dev = lambda body, token: call("PUT", f"/devices/{a_dev['light']}", body, token)[0]
check("chưa nhập công suất thì dùng mức của loại", (devs(a)[a_dev["light"]]["rated_watt"], devs(a)[a_dev["light"]]["power_watt"], devs(a)[a_dev["fan"]]["power_watt"]) == (None, 15, 45), devs(a))
check("nhập công suất thật", put_dev({"rated_watt": 9.5}, a) == 200 and devs(a)[a_dev["light"]]["power_watt"] == 9.5)
check("sửa tên không làm mất công suất", put_dev({"name": "Đèn thử"}, a) == 200 and devs(a)[a_dev["light"]]["rated_watt"] == 9.5)
check("từ chối công suất vô lý", [put_dev({"rated_watt": w}, a) for w in (-5, 0.01, 50000)] == [400] * 3)
check("xóa công suất đã nhập", put_dev({"rated_watt": 0}, a) == 200 and devs(a)[a_dev["light"]]["rated_watt"] is None)
budget = lambda token: call("GET", "/energy/budget", token=token)
set_budget = lambda price, limit, token: call("PUT", "/energy/budget", {"unit_price": price, "monthly_limit": limit}, token)
m3_mail = f"xemtien_{RUN}@test.vn"
call("POST", "/users", {"name": "Xem tiền", "email": m3_mail, "password": "matkhau1", "role": "Member"}, a)
m3 = login(m3_mail)[1]["token"]
status, body = budget(m3)
check("thành viên xem được, chưa đặt hạn mức", status == 200 and (body["unit_price"], body["monthly_limit"], body["status"], body["forecast_cost"]) == (2500, None, "none", None), body)
check("Khách không xem được", budget(v)[0] == 403)
check("thành viên và Khách không sửa được", [set_budget(3000, 100000, t)[0] for t in (m3, v)] == [403, 403])
check("từ chối đơn giá và hạn mức vô lý", [set_budget(p, l, a)[0] for p, l in ((0, None), (-1, None), (2500, 0), (2500, -9))] == [400] * 4)
if SQL_CONTAINER:
    vn = timezone(timedelta(hours=7))
    today = datetime.now(vn)
    owner_a = call("GET", "/auth/me", token=a)[1]["id"]
    used = lambda days, kwh: sql(f"INSERT INTO dbo.energy_logs (device_id, owner_id, power_watt, kwh_consumed, kwh, [time], recorded_at) VALUES ('{a_dev['fan']}', '{owner_a}', 45, {kwh}, {kwh}, DATEADD(DAY, -{days}, SYSDATETIMEOFFSET()), DATEADD(DAY, -{days}, SYSDATETIMEOFFSET()))")
    near = lambda got, want: got is not None and abs(got - want) < 100
    used(0, 20)
    used(1, 2), used(2, 4)
    check("chưa đủ 3 ngày thì chưa dự báo", budget(a)[1]["forecast_cost"] is None, budget(a))
    used(3, 6)
    month_kwh = 20 + sum(k for d, k in ((1, 2), (2, 4), (3, 6)) if (today - timedelta(days=d)).month == today.month)
    days_after = ((today.replace(day=28) + timedelta(days=4)).replace(day=1) - timedelta(days=1)).day - today.day
    m3_phone = f"may-tien-{RUN}"
    call("POST", "/push/devices", {"token": m3_phone}, m3)
    ws_m3 = Ws(m3)
    time.sleep(0.5)
    FakeFirebase.sent.clear()
    status, body = set_budget(3000, round(month_kwh * 3000 / 0.9), ad)
    check("Admin đặt được đơn giá và hạn mức", status == 200 and near(body["used_cost"], month_kwh * 3000) and body["status"] == "near", body)
    check("dự báo cuối tháng", near(body["forecast_cost"], (month_kwh + 4 * days_after) * 3000), body)
    check("biểu đồ dùng đơn giá đã đặt", call("GET", "/energy/analytics?period=day", token=v)[1]["unit_price"] == 3000)
    notices = lambda ws: [e["data"] for e in ws.events if e["type"] == "AI_ALERT" and e["data"].get("alert_type") == "HOME_ENERGY"]
    check("báo khi quá 80%", wait_for(lambda: len(notices(ws_m3)) == 1 and len(notices(sockets["Chủ nhà"])) == 1) and "hạn mức" in notices(ws_m3)[0]["message"], ws_m3.events[-3:])
    set_budget(3000, round(month_kwh * 3000 / 0.9), a)
    time.sleep(0.5)
    check("lưu lại không báo lần nữa", len(notices(ws_m3)) == 1)
    status, body = set_budget(3000, round(month_kwh * 3000 / 1.2), a)
    check("vượt hạn mức thì báo", body["status"] == "over" and wait_for(lambda: len(notices(ws_m3)) == 2) and "vượt" in notices(ws_m3)[1]["title"], notices(ws_m3))
    check("Khách và hộ khác không nhận", not notices(sockets["Khách"]) and not notices(sockets["hộ khác"]))
    listed = lambda token: [x["alert_type"] for x in call("GET", "/ai/alerts", token=token)[1]]
    check("nằm trong danh sách cảnh báo, ẩn với Khách", listed(m3)[:2] == ["HOME_ENERGY"] * 2 and "HOME_ENERGY" not in listed(v), (listed(m3), listed(v)))
    # 23:59 hôm qua đứng sau giờ hiện tại nếu sắp theo chữ
    sql(f"INSERT INTO dbo.ai_alerts (id, owner_id, alert_type, severity, message, created_at) VALUES (NEWID(), '{owner_a}', 'CU', 'LOW', 'cu', DATEADD(SECOND, -1, CAST(CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'SE Asia Standard Time' AS DATE) AS DATETIME2) AT TIME ZONE 'SE Asia Standard Time'))")
    check("cảnh báo mới nhất đứng đầu", listed(m3)[0] == "HOME_ENERGY" and "CU" in listed(m3), listed(m3))
    if FCM_PORT:
        check("đẩy tới điện thoại, không kèm số tiền", wait_for(lambda: len(FakeFirebase.sent) == 2) and all(m["fid"] == m3_phone and m["data"] == {"kind": "home"} and m["notification"]["body"] == "Có cảnh báo mới, mở app để xem" for _, _, m in FakeFirebase.sent), FakeFirebase.sent)
check("bỏ hạn mức", set_budget(2500, None, a)[1]["status"] == "none")
check("mỗi hộ một cài đặt riêng", budget(b)[1]["unit_price"] == 2500 and budget(b)[1]["used_kwh"] < 1, budget(b))

print("\n-- Vắng nhà")
away = lambda token: call("GET", "/away", token=token)
go = lambda is_on, token: call("PUT", "/away", {"is_on": is_on}, token)
plan = lambda token, **changes: call("PUT", "/away/settings", {"lights": [a_dev["light"]], "lights_from": "18:00", "lights_to": "22:30", "scene_id": None, **changes}, token)
status, body = away(m3)
check("tắt sẵn, đèn mặc định 18:00-22:30", status == 200 and body["is_on"] is False and body["settings"] == {"lights": [], "lights_from": "18:00", "lights_to": "22:30", "scene_id": None}, body)
check("Khách không xem, không bật được", [away(v)[0], go(True, v)[0]] == [403, 403])
check("thành viên và Khách không sửa được cài đặt", [plan(t)[0] for t in (m3, v)] == [403, 403])
_, leaving = call("POST", "/scenes", {"name": "Ra khỏi nhà", "actions": [{"device_id": a_dev["fan"], "is_on": False}]}, a)
_, b_scene = call("POST", "/scenes", {"name": "Của hộ B", "actions": [{"device_id": b_dev["fan"], "is_on": False}]}, b)
check("từ chối cài đặt sai", [plan(a, **bad)[0] for bad in ({"lights": [a_dev["fan"]]}, {"lights": [b_dev["light"]]}, {"lights_from": "22:00", "lights_to": "18:00"}, {"lights_from": "18:00", "lights_to": "18:20"}, {"lights_to": "tối"}, {"scene_id": b_scene["id"]})] == [400] * 6)
local = datetime.now(timezone(timedelta(hours=7)))
hhmm = lambda minutes: "%02d:%02d" % divmod(max(0, min(1439, local.hour * 60 + local.minute + minutes)), 60)
status, body = plan(ad, scene_id=leaving["id"], lights_from=hhmm(-60), lights_to=hhmm(60))
check("Admin lưu được cài đặt", status == 200 and body["settings"]["lights"] == [a_dev["light"]] and body["settings"]["scene_id"] == leaving["id"], body)

ws_away = Ws(m3)
a_esp.state("fan", True, "mqtt")
a_esp.state("light", False, "mqtt")
a_esp.telemetry(temperature=25, humidity=60, lux=500, motion=False)
wait_for(lambda: is_on("fan") and not is_on("light"))
a_esp.commands.clear()
status, body = go(True, m3)
check("thành viên bật được, kịch bản chạy theo", status == 200 and body["is_on"] and body["started_by"] == "Xem tiền" and body["scene_run"] == {"name": "Ra khỏi nhà", "sent": 1, "missed": []} and wait_for(lambda: ("fan", False) in a_esp.commands), body)
check("nói rõ cảm biến nào đang canh", [s["status"] for s in body["sensors"]] == ["ok"], body)
check("bấm lần nữa không chạy lại kịch bản", go(True, a)[1]["scene_run"] is None and away(a)[1]["started_by"] == "Xem tiền")
changes = lambda ws: len([e for e in ws.events if e["type"] == "AWAY_CHANGED"])
moves = lambda ws: [e["data"] for e in ws.events if e["type"] == "AI_ALERT" and e["data"].get("alert_type") == "HOME_AWAY"]
check("các màn hình khác được cập nhật", wait_for(lambda: changes(ws_away) == 1))
a_esp.telemetry(temperature=25, humidity=60, lux=500, motion=True)
time.sleep(1.5)
check("mới bật thì chưa báo, để kịp ra khỏi nhà", not moves(ws_away))
if SQL_CONTAINER:
    a_esp.commands.clear()
    FakeFirebase.sent.clear()
    sql(f"UPDATE dbo.away_mode SET started_at = DATEADD(MINUTE, -6, started_at) WHERE owner_id = '{owner_a}'")
    for _ in range(3):
        a_esp.telemetry(temperature=25, humidity=60, lux=500, motion=True)
    check("thấy chuyển động thì báo cả nhà", wait_for(lambda: moves(ws_away) and moves(sockets["Chủ nhà"])) and "thấy chuyển động" in moves(ws_away)[0]["message"], ws_away.events[-3:])
    time.sleep(1.5)
    check("không báo dồn", len(moves(ws_away)) == 1, moves(ws_away))
    check("Khách và hộ khác không biết", not moves(sockets["Khách"]) and not moves(sockets["hộ khác"]) and not changes(sockets["Khách"]) and not changes(sockets["hộ khác"]) and "HOME_AWAY" not in listed(v))
    if FCM_PORT:
        check("đẩy tới điện thoại, không kèm tên phòng", wait_for(lambda: len(FakeFirebase.sent) == 1) and FakeFirebase.sent[0][2]["data"] == {"kind": "home"} and "Phòng" not in str(FakeFirebase.sent), FakeFirebase.sent)
    if 60 <= local.hour * 60 + local.minute < 1380:
        check("đèn đã chọn tự bật trong khung giờ", wait_for(lambda: ("light", True) in a_esp.commands, 30), a_esp.commands)
        a_esp.state("light", True, "mqtt")
        first = call("GET", "/activity?source=away", token=a)[1]["items"]
        check("lịch sử ghi là vắng nhà", [(x["device"], x["is_on"]) for x in first] == [("Đèn thử", True)], first)
a_esp.commands.clear()
status, body = go(False, a)
check("tắt chế độ thì đèn giữ nguyên", status == 200 and body["is_on"] is False and body["started_at"] is None and body["scene_run"] is None)
a_esp.telemetry(temperature=25, humidity=60, lux=500, motion=True)
time.sleep(1.5)
check("tắt rồi thì không báo, không đụng tới đèn", len(moves(ws_away)) <= 1 and not a_esp.commands, a_esp.commands)
call("DELETE", f"/scenes/{leaving['id']}", token=a)
check("xóa kịch bản thì cài đặt cũng bỏ", away(a)[1]["settings"]["scene_id"] is None)
check("hộ khác không bị ảnh hưởng", away(b)[1]["is_on"] is False and away(b)[1]["settings"]["lights"] == [])

print("\n-- Tự động hóa theo giờ")
check("tạo luật theo giờ", timer_status == 201 and timer["condition_type"] == "schedule", timer)
early = [t for t in a_esp.times if t < due]
check("tới giờ thì đèn tự tắt", wait_for(lambda: a_esp.times, 70), a_esp.commands)
check("không chạy trước giờ", not early, early)
check("tới giờ và đủ nóng thì chạy", at_rules == [201, 201] and wait_for(lambda: len(b_esp.times) == 1), b_esp.times)
check("tới giờ nhưng chưa đủ nóng thì không chạy", ("light", True) not in b_esp.commands, b_esp.commands)
time.sleep(6)
check("chỉ chạy một lần", len(a_esp.times) == 1, a_esp.times)

check("tài khoản bị khóa cũng bị ngắt WebSocket", wait_for(lambda: ws_m.closed, 70 - min(60, time.time() - kicked_from)))

print(f"\n{'TẤT CẢ ĐẠT' if not failed else f'{failed} MỤC HỎNG'}")
sys.exit(bool(failed))
