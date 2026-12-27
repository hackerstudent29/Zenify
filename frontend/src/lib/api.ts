import { matchesRelease, normalizeMedia } from "./mediaIdentity";
import axios from 'axios';
import { useAuthStore } from '@/store/authStore';
import { getApiBaseUrl } from '@/lib/utils';

let rawApiUrl = getApiBaseUrl();
// Ensure it cleanly ends with /api/
const cleanUrl = rawApiUrl.replace(/\/+$/, '');
// Handle both relative proxy paths (/api) and absolute URLs
const fullApiUrl = cleanUrl.endsWith('/api') ? `${cleanUrl}/` : `${cleanUrl}/api/`;

const api = axios.create({
  baseURL: fullApiUrl, 
  withCredentials: true, // Important for cookies
});

// Debug Logger (Dev only)
api.interceptors.request.use((config) => {
  config.headers['x-zenify-platform'] = 'web';
  if (config.baseURL?.endsWith('/') && config.url?.startsWith('/')) {
    config.url = config.url.substring(1);
  }
  if (import.meta.env.DEV) {
    console.log(`🚀 API Request: ${config.method?.toUpperCase()} ${config.url}`);
  }
  return config;
});

api.interceptors.response.use(
  (response) => {
    if (response.config.method === "get" && /^\/?(?:homepage|search|queue|playlists|tracks|albums|artists)(?:\/|\?|$)/.test(response.config.url || "")) {
      const albumPath = response.config.url?.match(/^\/?albums\/([^/?]+)$/);
      if (albumPath && albumPath[1] !== "liked" && Array.isArray(response.data?.tracks) &&
          !matchesRelease(decodeURIComponent(albumPath[1]), response.data)) {
        throw new Error("The requested release is unavailable");
      }
      normalizeMedia(response.data);
    }
    if (import.meta.env.DEV) {
      console.log(`✅ API Response: ${response.status} from ${response.config.url}`);
    }
    return response;
  },
  (error) => {
    const fullUrl = error.config?.baseURL ? `${error.config.baseURL}${error.config.url}` : error.config?.url;
    
    // Suppress expected 401s for guest session checks (auth/me, auth/refresh)
    const isGuestAuthCheck = error.response?.status === 401 && (fullUrl?.includes('auth/me') || fullUrl?.includes('auth/refresh'));

    // Suppress expected 404s for gracefully handled UI states to prevent dev overlays and alarm
    const isExpected404 = error.response?.status === 404 && (
      fullUrl?.includes('sync-lyrics') || 
      fullUrl?.includes('search/smart') ||
      fullUrl?.includes('/tracks/')
    );

    if (isGuestAuthCheck || isExpected404) {
      if (import.meta.env.DEV) {
        console.debug(`ℹ️ Handled API Response: ${error.response?.status} from ${fullUrl}`);
      }
    } else {
      console.error(`❌ API Error: ${error.response?.status || 'Network'} from ${fullUrl}`);
    }
    return Promise.reject(error);
  }
);

// Request interceptor to add access token header
api.interceptors.request.use((config) => {
  const token = useAuthStore.getState().accessToken;
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
});

let isRefreshing = false;
let refreshTokenPromise: Promise<string | null> | null = null;

// Response interceptor for silent refresh
api.interceptors.response.use(
  (response) => response,
  async (error) => {
    const originalRequest = error.config;

    // Never attempt silent refresh on auth endpoints
    const AUTH_ENDPOINTS = ['auth/refresh', 'auth/login', 'auth/register', 'auth/google', 'auth/verify-email', 'auth/reset-password', 'auth/request-otp', 'auth/password'];
    const cleanReqUrl = originalRequest.url?.replace(/^\//, '') || '';
    if (AUTH_ENDPOINTS.some(ep => cleanReqUrl.includes(ep)) || originalRequest._retry) {
      return Promise.reject(error);
    }

    if (error.response?.status === 401) {
      originalRequest._retry = true;

      if (!isRefreshing) {
        isRefreshing = true;
        refreshTokenPromise = new Promise(async (resolve, reject) => {
          try {
            const storedRefresh = useAuthStore.getState().refreshToken;
            const res = await api.post(
              'auth/refresh',
              storedRefresh ? { refreshToken: storedRefresh } : undefined,
            );
            const { accessToken, refreshToken, user } = res.data;
            if (accessToken && user) {
              useAuthStore.getState().login(user, accessToken, refreshToken);
              resolve(accessToken);
            } else {
              reject(new Error("No token returned"));
            }
          } catch (refreshError: any) {
            const isAuthError = refreshError.response?.status === 401 || refreshError.response?.status === 403;

            if (isAuthError) {
              try {
                await api.post('auth/logout');
              } catch (e) { }

              useAuthStore.getState().logout();

              // Do not force-redirect to /login if user is on a public page
              const publicPaths = ['/login', '/register', '/terms', '/privacy', '/download', '/updates', '/android', '/download-app', '/app', '/faq', '/features', '/about', '/about-zenify', '/creator', '/local-library', '/new', '/discover', '/search', '/radio', '/track', '/artist', '/album', '/playlist', '/explore', '/section', '/videos'];
              const currentPath = window.location.pathname;
              const isCurrentlyPublic = currentPath === '/' || publicPaths.some(p => currentPath.startsWith(p));
              if (!isCurrentlyPublic) {
                window.location.href = '/login';
              }
            }
            reject(refreshError);
          } finally {
            isRefreshing = false;
            refreshTokenPromise = null;
          }
        });
      }

      try {
        const newAccessToken = await refreshTokenPromise;
        if (newAccessToken) {
          originalRequest.headers.Authorization = `Bearer ${newAccessToken}`;
          return api(originalRequest);
        }
      } catch (err) {
        return Promise.reject(err);
      }
    }
    return Promise.reject(error);
  }
);

export const getArtist = (id: string) => api.get(`artists/${id}`);
export const getArtistByName = (name: string) => api.get(`artists/name/${encodeURIComponent(name)}`);

export default api;
