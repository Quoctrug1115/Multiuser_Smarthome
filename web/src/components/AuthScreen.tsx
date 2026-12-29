import React, { useState } from 'react';
import { useAuth } from '../context/AuthContext';
import { HubLogoIcon } from './HubLogoIcon';
import { Button, Field, Segmented } from './ui';

const AUTH_MODES = [
  { key: 'login', label: 'Đăng nhập' },
  { key: 'register', label: 'Đăng ký Chủ nhà' },
] as const;

interface AuthScreenProps {
  onSuccessLog: (msg: string) => void;
}

export function AuthScreen({ onSuccessLog }: AuthScreenProps) {
  const { login, register } = useAuth();
  const [authMode, setAuthMode] = useState<'login' | 'register'>('login');
  const [authName, setAuthName] = useState('');
  const [authEmail, setAuthEmail] = useState('');
  const [authPassword, setAuthPassword] = useState('');
  const [authError, setAuthError] = useState('');
  const [authLoading, setAuthLoading] = useState(false);

  const handleAuthSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setAuthError('');
    setAuthLoading(true);

    try {
      const user =
        authMode === 'login'
          ? await login(authEmail, authPassword)
          : await register(authName, authEmail, authPassword);

      setAuthName('');
      setAuthEmail('');
      setAuthPassword('');
      onSuccessLog(`Đăng nhập thành công với vai trò ${user.role}.`);
    } catch (err) {
      setAuthError((err as Error)?.message || 'Không thể kết nối tới máy chủ Backend.');
    } finally {
      setAuthLoading(false);
    }
  };

  return (
    <main className="flex min-h-dvh items-center justify-center p-4 lg:in-data-[theme=dark]:justify-end lg:in-data-[theme=dark]:pr-[6vw]">
      <div className="w-full max-w-md glass p-6 sm:p-8">
        <div className="mb-7 flex items-center gap-3">
          <HubLogoIcon size={44} />
          <div>
            <h1 className="text-xl font-semibold tracking-tight">SmartHome IoT</h1>
            <p className="text-[13px] text-muted">
              Hệ thống điều khiển nhà thông minh đa hộ gia đình
            </p>
          </div>
        </div>

        <Segmented
          className="mb-5"
          label="Chọn đăng nhập hoặc đăng ký"
          options={AUTH_MODES}
          value={authMode}
          onChange={(mode) => {
            setAuthMode(mode);
            setAuthError('');
          }}
        />

        <form onSubmit={handleAuthSubmit} className="space-y-4">
          {authMode === 'register' && (
            <Field label="Họ và tên Chủ nhà">
              <input
                type="text"
                required
                autoComplete="name"
                value={authName}
                onChange={(e) => setAuthName(e.target.value)}
                placeholder="Ví dụ: Nguyễn Văn A"
                className="field"
              />
            </Field>
          )}

          <Field label="Email">
            <input
              type="email"
              required
              autoComplete="email"
              value={authEmail}
              onChange={(e) => setAuthEmail(e.target.value)}
              placeholder="owner@smarthome.vn"
              className="field"
            />
          </Field>

          <Field label="Mật khẩu">
            <input
              type="password"
              required
              autoComplete={authMode === 'login' ? 'current-password' : 'new-password'}
              value={authPassword}
              onChange={(e) => setAuthPassword(e.target.value)}
              placeholder="••••••••"
              className="field"
            />
          </Field>

          {authError && (
            <div role="alert" className="rounded-2xl bg-danger-soft p-3 text-sm font-medium text-danger">
              {authError}
            </div>
          )}

          <Button type="submit" variant="primary" disabled={authLoading} className="w-full">
            {authLoading
              ? 'Đang xử lý...'
              : authMode === 'login'
              ? 'Đăng nhập hệ thống'
              : 'Đăng ký tài khoản Chủ nhà'}
          </Button>

          {authMode === 'register' && (
            <p className="text-[13px] text-muted">
              Tài khoản đăng ký mới sẽ tự động là{' '}
              <strong className="text-ink">Chủ nhà (Owner)</strong> với không gian quản lý nhà,
              phòng, thiết bị và thành viên độc lập.
            </p>
          )}
        </form>
      </div>
    </main>
  );
}
