import React, { useRef, useState } from 'react';
import { Ban, Download, Pencil, Plus, Trash2, Upload, X } from 'lucide-react';
import type { ExcelUserPreviewItem, UserProfile } from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';
import { getXlsxLib, normalizeExcelKey, readExcelRows } from '../../utils/excelHelpers';
import { Badge, Button, Field, PageHeader, Panel } from '../ui';

interface AccountsTabProps {
  currentUser: UserProfile;
  usersList: UserProfile[];
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

const GUEST_DURATIONS = [
  { hours: 2, label: '2 giờ' },
  { hours: 6, label: '6 giờ' },
  { hours: 12, label: '12 giờ' },
  { hours: 24, label: '1 ngày' },
  { hours: 72, label: '3 ngày' },
  { hours: 168, label: '7 ngày' },
];

export function AccountsTab({
  currentUser,
  usersList,
  appendLog,
  onRefresh,
}: AccountsTabProps) {
  const [newUserName, setNewUserName] = useState('');
  const [newUserEmail, setNewUserEmail] = useState('');
  const [newUserPassword, setNewUserPassword] = useState('');
  const [newUserRole, setNewUserRole] = useState('Member');
  const [guestHours, setGuestHours] = useState(24);
  const [editingUser, setEditingUser] = useState<UserProfile | null>(null);

  const userExcelInputRef = useRef<HTMLInputElement | null>(null);
  const [excelPreviewUsers, setExcelPreviewUsers] = useState<ExcelUserPreviewItem[]>([]);
  const [excelFileName, setExcelFileName] = useState<string>('');
  const [isImportingUsers, setIsImportingUsers] = useState<boolean>(false);

  const handleCreateSubUser = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newUserName.trim() || !newUserEmail.trim() || !newUserPassword.trim()) return;

    const isGuest = newUserRole === 'Guest';
    const res = await fetch(`${API_BASE}/${isGuest ? 'guests' : 'users'}`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: newUserName.trim(),
        email: newUserEmail.trim(),
        password: newUserPassword,
        role: newUserRole,
        ...(isGuest && { duration_hours: guestHours }),
      }),
    });

    const data = await res.json().catch(() => ({}));
    if (res.ok) {
      appendLog(`Đã tạo tài khoản thành viên ${newUserEmail.trim()} (${newUserRole}).`);
      setNewUserName('');
      setNewUserEmail('');
      setNewUserPassword('');
      setNewUserRole('Member');
      onRefresh();
    } else {
      alert(data.error || 'Không thể tạo tài khoản');
    }
  };

  const handleUpdateUser = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingUser || !editingUser.name.trim()) return;

    const res = await fetch(`${API_BASE}/users/${editingUser.id}`, {
      method: 'PUT',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: editingUser.name.trim(),
        role: editingUser.role,
      }),
    });
    if (res.ok) {
      appendLog(`Đã cập nhật tài khoản ${editingUser.email} (${editingUser.role}).`);
      setEditingUser(null);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể cập nhật tài khoản');
    }
  };

  const handleDeleteUser = async (u: UserProfile) => {
    if (
      !confirm(
        `Xóa tài khoản "${u.name}" (${u.email}) khỏi gia đình?\n\nSổ sức khỏe của người này (nếu có) cũng bị xóa vĩnh viễn. Nếu cần giữ, hãy để họ tải dữ liệu về trước.`
      )
    )
      return;
    const res = await fetch(`${API_BASE}/users/${u.id}`, {
      method: 'DELETE',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      appendLog(`Đã xóa tài khoản ${u.email}.`);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể xóa tài khoản này');
    }
  };

  const handleRevokeGuest = async (u: UserProfile) => {
    if (!confirm(`Thu hồi quyền điều khiển thiết bị của khách "${u.name}"?`)) return;
    const res = await fetch(`${API_BASE}/guests/${u.id}/revoke`, {
      method: 'POST',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      appendLog(`Đã thu hồi quyền điều khiển của khách ${u.email}.`);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể thu hồi quyền');
    }
  };

  const handleExportUsersExcel = () => {
    const xlsxLib = getXlsxLib();
    const sourceList = usersList.length > 0 ? usersList : [currentUser];
    const rows = sourceList.map((u, idx) => ({
      STT: idx + 1,
      HoTen: u.name,
      Email: u.email,
      MatKhau: '',
      VaiTro: u.role,
    }));

    const worksheet = xlsxLib.utils.json_to_sheet(
      rows.length > 0
        ? rows
        : [
            {
              STT: 1,
              HoTen: 'Nguyễn Văn C',
              Email: 'member1@family.vn',
              MatKhau: '123456',
              VaiTro: 'Member',
            },
          ]
    );
    const workbook = xlsxLib.utils.book_new();
    xlsxLib.utils.book_append_sheet(workbook, worksheet, 'TaiKhoan_GiaDinh');
    xlsxLib.writeFile(workbook, `SmartHome_Accounts_${new Date().toISOString().slice(0, 10)}.xlsx`);
    appendLog('Đã xuất danh sách tài khoản gia đình ra file Excel (.xlsx).');
  };

  const handleImportUsersExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;

    let jsonRows: Record<string, unknown>[] = [];
    try {
      jsonRows = await readExcelRows(file);
    } catch (err) {
      console.error('Parse Excel error:', err);
      alert(`Lỗi đọc file Excel: ${(err as Error)?.message || 'File không hợp lệ'}`);
      if (userExcelInputRef.current) userExcelInputRef.current.value = '';
      return;
    }

    if (jsonRows.length === 0) {
      alert('File Excel trống, không có dòng dữ liệu nào.');
      if (userExcelInputRef.current) userExcelInputRef.current.value = '';
      return;
    }

    const existingEmails = new Set<string>(
      [...usersList, currentUser].map((u) => u.email.trim().toLowerCase())
    );
    const seenInFile = new Set<string>();
    const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

    const previewItems: ExcelUserPreviewItem[] = jsonRows.map((row, idx) => {
      const normalizedRow: Record<string, string> = {};
      Object.entries(row).forEach(([k, v]) => {
        normalizedRow[normalizeExcelKey(k)] = String(v ?? '').trim();
      });

      const name =
        normalizedRow['hoten'] ||
        normalizedRow['tenthanhvien'] ||
        normalizedRow['hovaten'] ||
        normalizedRow['name'] ||
        normalizedRow['fullname'] ||
        '';

      const email = (normalizedRow['email'] || normalizedRow['emaildangnhap'] || '').toLowerCase();
      const rawPassword = normalizedRow['matkhau'] || normalizedRow['password'] || '';
      const rawRole = (normalizedRow['vaitro'] || normalizedRow['role'] || '').toLowerCase();

      let isValid = true;
      let errorReason = '';

      if (!name) {
        isValid = false;
        errorReason = 'Thiếu họ và tên';
      } else if (!email || !emailRegex.test(email)) {
        isValid = false;
        errorReason = 'Email không hợp lệ';
      } else if (existingEmails.has(email)) {
        isValid = false;
        errorReason = 'Email đã tồn tại trong gia đình';
      } else if (seenInFile.has(email)) {
        isValid = false;
        errorReason = 'Trùng email ngay trong file Excel';
      } else if (rawRole && !['admin', 'member', 'guest'].includes(rawRole)) {
        isValid = false;
        errorReason = `Vai trò "${rawRole}" không hợp lệ (chỉ nhận Admin/Member/Guest)`;
      }

      if (email) seenInFile.add(email);

      const normalizedRole: 'Admin' | 'Member' | 'Guest' =
        rawRole === 'admin' ? 'Admin' : rawRole === 'guest' ? 'Guest' : 'Member';

      return {
        rowNumber: idx + 2,
        name,
        email,
        password: rawPassword || '123456',
        isDefaultPassword: !rawPassword,
        role: normalizedRole,
        isValid,
        errorReason: isValid ? undefined : errorReason,
      };
    });

    const validCount = previewItems.filter((i) => i.isValid).length;
    setExcelFileName(file.name);
    setExcelPreviewUsers(previewItems);
    appendLog(`Đã đọc file "${file.name}": ${validCount}/${previewItems.length} tài khoản hợp lệ.`);

    if (userExcelInputRef.current) userExcelInputRef.current.value = '';
  };

  const handleRemovePreviewUser = (rowNumber: number) => {
    setExcelPreviewUsers((prev) => {
      const next = prev.filter((item) => item.rowNumber !== rowNumber);
      if (next.length === 0) setExcelFileName('');
      return next;
    });
  };

  const handleConfirmImportValidUsers = async () => {
    const validItems = excelPreviewUsers.filter((item) => item.isValid);
    if (validItems.length === 0) return;

    setIsImportingUsers(true);
    let createdCount = 0;
    const failedMap = new Map<number, string>();

    try {
      for (const item of validItems) {
        const res = await fetch(`${API_BASE}/users`, {
          method: 'POST',
          headers: getAuthHeaders(),
          body: JSON.stringify({
            name: item.name,
            email: item.email,
            password: item.password,
            role: item.role,
          }),
        });

        if (res.ok) {
          createdCount++;
        } else {
          const errData = await res.json().catch(() => ({}));
          const rawMsg = String(errData.error || `Lỗi HTTP ${res.status}`);
          const friendlyMsg = rawMsg.includes('users_email_key')
            ? 'Email đã được đăng ký ở tài khoản khác trên hệ thống'
            : rawMsg;
          failedMap.set(item.rowNumber, friendlyMsg);
        }
      }

      appendLog(`Đã tạo thành công ${createdCount} tài khoản hợp lệ từ file Excel.`);
      await onRefresh();

      if (failedMap.size === 0) {
        setExcelPreviewUsers([]);
        setExcelFileName('');
      } else {
        setExcelPreviewUsers((prev) =>
          prev
            .filter((item) => !item.isValid || failedMap.has(item.rowNumber))
            .map((item) =>
              failedMap.has(item.rowNumber)
                ? { ...item, isValid: false, errorReason: failedMap.get(item.rowNumber) }
                : item
            )
        );
      }
    } finally {
      setIsImportingUsers(false);
    }
  };

  const validCount = excelPreviewUsers.filter((u) => u.isValid).length;
  const invalidCount = excelPreviewUsers.length - validCount;

  return (
    <>
      <PageHeader
        title="Quản lý Tài khoản Thành viên trong Gia đình"
        hint="Cấp tài khoản phụ (Admin / Member / Guest) • Hỗ trợ nhập/xuất hàng loạt qua Excel (cột: HoTen, Email, MatKhau, VaiTro)"
      >
        <input
          ref={userExcelInputRef}
          type="file"
          accept=".xlsx,.xls,.csv"
          onChange={handleImportUsersExcel}
          className="hidden"
        />
        <Button onClick={() => userExcelInputRef.current?.click()}>
          <Upload size={16} /> Nhập Excel
        </Button>
        <Button onClick={handleExportUsersExcel}>
          <Download size={16} /> Xuất Excel
        </Button>
      </PageHeader>

      {/* Bảng xem trước khi nhập Excel */}
      {excelPreviewUsers.length > 0 && (
        <Panel className="space-y-4 p-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-base font-semibold">
                Danh sách kiểm tra dữ liệu từ file: {excelFileName}
              </h2>
              <div className="mt-1 flex flex-wrap items-center gap-2 text-[0.8125rem] text-muted">
                <span>
                  Tổng cộng: <strong className="text-ink">{excelPreviewUsers.length}</strong> dòng
                </span>
                <Badge tone="accent">Hợp lệ: {validCount}</Badge>
                {invalidCount > 0 && (
                  <Badge tone="danger">Không hợp lệ / Bị trùng: {invalidCount}</Badge>
                )}
              </div>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <Button
                disabled={isImportingUsers}
                onClick={() => {
                  setExcelPreviewUsers([]);
                  setExcelFileName('');
                }}
              >
                Hủy bỏ
              </Button>
              <Button
                variant="primary"
                disabled={validCount === 0 || isImportingUsers}
                onClick={handleConfirmImportValidUsers}
              >
                {isImportingUsers
                  ? 'Đang tạo tài khoản...'
                  : `Xác nhận tạo ${validCount} tài khoản hợp lệ`}
              </Button>
            </div>
          </div>

          <div className="max-h-72 overflow-auto rounded-2xl border border-line">
            <table className="data-table text-[0.8125rem]">
              <thead className="sticky top-0">
                <tr>
                  <th>Dòng</th>
                  <th>Họ và tên</th>
                  <th>Email</th>
                  <th>Mật khẩu</th>
                  <th>Vai trò</th>
                  <th>Trạng thái kiểm tra</th>
                  <th className="text-right">Bỏ</th>
                </tr>
              </thead>
              <tbody>
                {excelPreviewUsers.map((item) => (
                  <tr key={item.rowNumber}>
                    <td className="text-muted">#{item.rowNumber}</td>
                    <td className="font-semibold">
                      {item.name || <span className="text-danger">(Trống)</span>}
                    </td>
                    <td>{item.email || <span className="text-danger">(Trống)</span>}</td>
                    <td className="whitespace-nowrap text-muted">
                      {item.isDefaultPassword ? '123456 (mặc định)' : '••••••'}
                    </td>
                    <td>{item.role}</td>
                    <td className={`font-medium ${item.isValid ? 'text-accent' : 'text-danger'}`}>
                      {item.isValid ? 'Hợp lệ (Sẵn sàng tạo)' : item.errorReason}
                    </td>
                    <td className="text-right">
                      <Button
                        variant="ghost"
                        size="icon"
                        onClick={() => handleRemovePreviewUser(item.rowNumber)}
                        title="Loại khỏi danh sách nhập"
                        aria-label={`Loại dòng ${item.rowNumber} khỏi danh sách nhập`}
                      >
                        <X size={16} />
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      )}

      {/* Tạo 1 tài khoản thủ công */}
      <Panel className="p-5">
        <form
          onSubmit={handleCreateSubUser}
          className="grid grid-cols-1 items-end gap-3 sm:grid-cols-2 xl:grid-cols-[1fr_1fr_1fr_1fr_auto]"
        >
          <Field label="Họ và tên">
            <input
              type="text"
              required
              value={newUserName}
              onChange={(e) => setNewUserName(e.target.value)}
              placeholder="Nguyễn Văn C"
              className="field"
            />
          </Field>
          <Field label="Email đăng nhập">
            <input
              type="email"
              required
              value={newUserEmail}
              onChange={(e) => setNewUserEmail(e.target.value)}
              placeholder="member@family.vn"
              className="field"
            />
          </Field>
          <Field label="Mật khẩu">
            <input
              type="password"
              required
              autoComplete="new-password"
              value={newUserPassword}
              onChange={(e) => setNewUserPassword(e.target.value)}
              placeholder="••••••"
              className="field"
            />
          </Field>
          <Field label="Vai trò">
            <select
              value={newUserRole}
              onChange={(e) => setNewUserRole(e.target.value)}
              className="field"
            >
              <option value="Member">Member (Thành viên)</option>
              <option value="Admin">Admin (Quản trị phụ)</option>
              <option value="Guest">Guest (Khách)</option>
            </select>
          </Field>
          {newUserRole === 'Guest' && (
            <Field label="Khách được điều khiển thiết bị trong">
              <select
                value={guestHours}
                onChange={(e) => setGuestHours(Number(e.target.value))}
                className="field"
              >
                {GUEST_DURATIONS.map((d) => (
                  <option key={d.hours} value={d.hours}>
                    {d.label}
                  </option>
                ))}
              </select>
            </Field>
          )}
          <Button type="submit" variant="primary">
            <Plus size={16} /> Tạo Tài khoản
          </Button>
        </form>
      </Panel>

      {/* Sửa thành viên */}
      {editingUser && (
        <form
          onSubmit={handleUpdateUser}
          className="flex flex-wrap items-end gap-3 glass border-accent! p-5"
        >
          <h2 className="w-full font-semibold">Sửa thành viên ({editingUser.email})</h2>
          <Field label="Họ và tên" className="grow basis-48">
            <input
              type="text"
              required
              value={editingUser.name}
              onChange={(e) => setEditingUser({ ...editingUser, name: e.target.value })}
              className="field"
            />
          </Field>
          <Field label="Vai trò" className="grow basis-32">
            <select
              value={editingUser.role}
              onChange={(e) => setEditingUser({ ...editingUser, role: e.target.value })}
              className="field"
            >
              <option value="Member">Member</option>
              <option value="Admin">Admin</option>
              <option value="Guest">Guest</option>
            </select>
          </Field>
          <Button type="submit" variant="primary">
            Lưu
          </Button>
          <Button onClick={() => setEditingUser(null)}>Hủy</Button>
        </form>
      )}

      {/* Danh sách thành viên hiện tại */}
      <Panel className="overflow-x-auto">
        <table className="data-table">
          <thead>
            <tr>
              <th className="sm:pl-5">Tên thành viên</th>
              <th className="max-sm:hidden">Email</th>
              <th>Vai trò</th>
              <th className="text-right sm:pr-5">Thao tác</th>
            </tr>
          </thead>
          <tbody>
            {(usersList.length > 0 ? usersList : [currentUser]).map((u) => {
              const isCurrentSelf =
                u.email.trim().toLowerCase() === currentUser.email.trim().toLowerCase();
              const isGuest = (u.role || '').trim().toLowerCase() === 'guest';
              const isRootOwner = (u.role || '').trim().toLowerCase() === 'owner';

              return (
                <tr key={u.id}>
                  <td className="sm:pl-5">
                    <span className="mr-2 font-semibold">{u.name}</span>
                    {isCurrentSelf && <Badge tone="accent">Bạn</Badge>}
                    <span className="block text-[0.8125rem] break-all text-muted sm:hidden">{u.email}</span>
                  </td>
                  <td className="text-muted max-sm:hidden">{u.email}</td>
                  <td>
                    {u.role}
                    {isGuest && (
                      <span className="block text-xs text-muted">
                        {u.expires_at ? `Điều khiển đến ${u.expires_at}` : 'Chỉ xem'}
                      </span>
                    )}
                  </td>
                  <td className="text-right sm:pr-5">
                    {isCurrentSelf || isRootOwner ? (
                      <span className="text-[0.8125rem] text-muted">
                        {isCurrentSelf ? 'Đang đăng nhập' : 'Chủ nhà gốc'}
                      </span>
                    ) : (
                      <div className="inline-flex items-center gap-1">
                        {isGuest && u.expires_at && (
                          <Button
                            variant="ghost"
                            size="icon"
                            onClick={() => handleRevokeGuest(u)}
                            title="Thu hồi quyền điều khiển"
                            aria-label={`Thu hồi quyền điều khiển của ${u.name}`}
                          >
                            <Ban size={16} />
                          </Button>
                        )}
                        <Button
                          variant="ghost"
                          size="icon"
                          onClick={() => setEditingUser(u)}
                          title="Sửa"
                          aria-label={`Sửa ${u.name}`}
                        >
                          <Pencil size={16} />
                        </Button>
                        <Button
                          variant="danger"
                          size="icon"
                          onClick={() => handleDeleteUser(u)}
                          title="Xóa"
                          aria-label={`Xóa ${u.name}`}
                        >
                          <Trash2 size={16} />
                        </Button>
                      </div>
                    )}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </Panel>
    </>
  );
}
