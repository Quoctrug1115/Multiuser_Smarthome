import React, { useState } from 'react';
import { API_BASE } from '../utils/api';
import { Button, Field } from './ui';

interface ForgotPasswordFormProps {
  initialEmail: string;
  onBack: () => void;
  onDone: (email: string, message: string) => void;
}

async function post(path: string, body: Record<string, string>) {
  const res = await fetch(`${API_BASE}/auth/${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  }).catch(() => {
    throw new Error('Không thể kết nối tới máy chủ Backend.');
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || 'Có lỗi xảy ra, vui lòng thử lại.');
  return data;
}

/** Khôi phục mật khẩu hai bước: lấy mã OTP theo email, rồi đặt mật khẩu mới. */
export function ForgotPasswordForm({ initialEmail, onBack, onDone }: ForgotPasswordFormProps) {
  const [step, setStep] = useState<1 | 2>(1);
  const [email, setEmail] = useState(initialEmail);
  const [otp, setOtp] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    if (step === 2 && password !== confirmPassword) {
      setError('Mật khẩu xác nhận không khớp.');
      return;
    }
    setLoading(true);
    try {
      if (step === 1) {
        const data = await post('forgot-password', { email: email.trim() });
        // Chưa cấu hình email: backend trả mã khi chạy trong mạng nội bộ, còn lại xem ở terminal
        setNotice(
          data.sent_by_email
            ? data.message
            : data.dev_otp
            ? `Mã OTP kiểm thử: ${data.dev_otp} (hiệu lực 15 phút).`
            : 'Mã OTP đã được tạo, hiệu lực 15 phút. Hãy hỏi người quản trị máy chủ để lấy mã.'
        );
        setStep(2);
      } else {
        const data = await post('reset-password', {
          email: email.trim(),
          otp: otp.trim(),
          new_password: password,
        });
        onDone(email.trim(), data.message || 'Đặt lại mật khẩu thành công.');
      }
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setLoading(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} className="space-y-4">
      <div>
        <h2 className="text-base font-semibold">Khôi phục mật khẩu</h2>
        <p className="text-[0.8125rem] text-muted">
          {step === 1
            ? 'Bước 1/2: Nhập email tài khoản để lấy mã xác nhận.'
            : 'Bước 2/2: Nhập mã OTP và mật khẩu mới.'}
        </p>
      </div>

      <Field label="Email">
        <input
          type="email"
          required
          autoComplete="email"
          readOnly={step === 2}
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          className="field"
        />
      </Field>

      {step === 2 && (
        <>
          <div role="status" className="rounded-2xl bg-accent-soft p-3 text-sm font-medium text-accent">
            {notice}
          </div>
          <Field label="Mã OTP (6 chữ số)">
            <input
              type="text"
              required
              autoFocus
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]{6}"
              title="Mã gồm 6 chữ số"
              value={otp}
              onChange={(e) => setOtp(e.target.value)}
              className="field"
            />
          </Field>
          <Field label="Mật khẩu mới (ít nhất 6 ký tự)">
            <input
              type="password"
              required
              minLength={6}
              autoComplete="new-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="field"
            />
          </Field>
          <Field label="Nhập lại mật khẩu mới">
            <input
              type="password"
              required
              autoComplete="new-password"
              value={confirmPassword}
              onChange={(e) => setConfirmPassword(e.target.value)}
              className="field"
            />
          </Field>
        </>
      )}

      {error && (
        <div role="alert" className="rounded-2xl bg-danger-soft p-3 text-sm font-medium text-danger">
          {error}
        </div>
      )}

      <Button type="submit" variant="primary" disabled={loading} className="w-full">
        {loading ? 'Đang xử lý...' : step === 1 ? 'Lấy mã xác nhận' : 'Đặt lại mật khẩu'}
      </Button>
      <Button variant="ghost" className="w-full" onClick={step === 1 ? onBack : () => setStep(1)}>
        {step === 1 ? 'Quay lại đăng nhập' : 'Lấy mã khác hoặc đổi email'}
      </Button>
    </form>
  );
}
