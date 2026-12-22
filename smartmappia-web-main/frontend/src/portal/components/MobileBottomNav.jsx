// ---------------------------------------------------------------------
// Mobile / Android-style bottom navigation bar.
// Visible on phones (< md) and in Android App View preview.
// ---------------------------------------------------------------------
import { Link, useLocation } from 'react-router-dom';
import {
  Home,
  UtensilsCrossed,
  ShoppingBag,
  PlaneTakeoff,
  UserCircle,
  LayoutDashboard,
  Smartphone,
} from 'lucide-react';
import { useAuth } from '../lib/AuthProvider';
import { roleHome } from '../lib/constants';
import { isAndroidPreview, setAndroidPreview } from '../lib/platformView';

function isTabActive(pathname, match) {
  if (match === '/') return pathname === '/' || pathname === '/home';
  return pathname === match || pathname.startsWith(`${match}/`);
}

export default function MobileBottomNav() {
  const { pathname } = useLocation();
  const { session, role } = useAuth();
  const preview = isAndroidPreview();

  const homePath = session ? '/home' : '/';
  const accountTab = session
    ? role && role !== 'passenger'
      ? {
          id: 'portal',
          label: role === 'admin' ? 'Admin' : role === 'driver' ? 'Driver' : 'Merchant',
          to: roleHome(role),
          match: roleHome(role),
          Icon: LayoutDashboard,
        }
      : {
          id: 'account',
          label: 'Account',
          to: '/profile',
          match: '/profile',
          Icon: UserCircle,
        }
    : {
        id: 'login',
        label: 'Sign In',
        to: '/login',
        match: '/login',
        Icon: UserCircle,
      };

  const tabs = [
    { id: 'home', label: 'Home', to: homePath, match: '/', Icon: Home },
    { id: 'food', label: 'Food', to: '/food', match: '/food', Icon: UtensilsCrossed },
    { id: 'shop', label: 'Shop', to: '/shop', match: '/shop', Icon: ShoppingBag },
    { id: 'ride', label: 'Ride', to: '/book', match: '/book', Icon: PlaneTakeoff },
    accountTab,
  ];

  return (
    <>
      {preview && (
        <div className="fixed bottom-[calc(4.5rem+env(safe-area-inset-bottom,0px))] right-3 z-50">
          <button
            type="button"
            onClick={() => setAndroidPreview(false)}
            className="inline-flex items-center gap-1.5 rounded-full bg-brand-black/90 text-white text-[11px] font-bold px-3 py-1.5 shadow-lg border border-white/15 cursor-pointer hover:bg-brand-black"
          >
            <Smartphone className="w-3.5 h-3.5 text-brand-orange" />
            Exit Android View
          </button>
        </div>
      )}

      <nav
        aria-label="Mobile navigation"
        className={`fixed bottom-0 inset-x-0 z-40 bg-white/95 backdrop-blur-md border-t border-brand-border shadow-[0_-4px_20px_rgba(17,24,39,0.06)] ${
          preview ? '' : 'md:hidden'
        }`}
        style={{ paddingBottom: 'env(safe-area-inset-bottom, 0px)' }}
      >
        <div className="max-w-lg mx-auto grid grid-cols-5 h-16 px-1">
          {tabs.map(({ id, label, to, match, Icon }) => {
            const active = isTabActive(pathname, match);
            return (
              <Link
                key={id}
                to={to}
                className={`flex flex-col items-center justify-center gap-1 rounded-xl transition-colors ${
                  active ? 'text-brand-orange' : 'text-brand-grey hover:text-brand-dark'
                }`}
              >
                <span
                  className={`flex items-center justify-center w-9 h-7 rounded-full transition-colors ${
                    active ? 'bg-brand-warm' : ''
                  }`}
                >
                  <Icon className="w-[19px] h-[19px]" strokeWidth={active ? 2.5 : 2} />
                </span>
                <span className="text-[10px] font-bold leading-none tracking-tight">{label}</span>
              </Link>
            );
          })}
        </div>
      </nav>
    </>
  );
}
