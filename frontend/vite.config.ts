import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { VitePWA } from 'vite-plugin-pwa';
import path from 'path';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

// https://vite.dev/config/
export default defineConfig({
  plugins: [
    react(),
    VitePWA({
      registerType: 'autoUpdate',
      injectRegister: null,
      includeAssets: ['favicon.ico', 'apple-touch-icon.png', 'favicon.svg'],
      manifest: {
        name: 'Zenify – Free Music Player & Synced Lyrics',
        short_name: 'Zenify',
        description: 'Free ad-free open-source music streaming platform with sub-second synchronized lyrics, 8D spatial audio, 3-band EQ, Room Together, and local FLAC/MP3 playback.',
        theme_color: '#030303',
        background_color: '#030303',
        display: 'standalone',
        start_url: '/',
        scope: '/',
        categories: ['music', 'entertainment'],
        icons: [
          {
            src: '/favicon-32x32.png',
            sizes: '32x32',
            type: 'image/png'
          },
          {
            src: '/favicon-192x192.png',
            sizes: '192x192',
            type: 'image/png'
          },
          {
            src: '/favicon_z_512.png',
            sizes: '512x512',
            type: 'image/png',
            purpose: 'any maskable'
          }
        ]
      },
      workbox: {
        // Install only the small shell. Cache hashed chunks and fonts when visited.
        globPatterns: ['assets/index-*.js', 'assets/index-*.css', 'favicon.ico'],
        globIgnores: ['**/node_modules/**/*', '**/sw.js', '**/workbox-*.js'],
        navigateFallback: null,
        cleanupOutdatedCaches: true,
        clientsClaim: true,
        skipWaiting: true,
        runtimeCaching: [
          {
            urlPattern: ({sameOrigin, url}) => sameOrigin && /^\/assets\/.+-[\w-]{8,}\.(js|css)$/.test(url.pathname),
            handler: 'CacheFirst',
            options: { cacheName: 'zenify-chunks', expiration: { maxEntries: 100, maxAgeSeconds: 30 * 86400 } }
          },
          {
            urlPattern: ({sameOrigin, url}) => sameOrigin && /^\/moods\/.+\.webp$/i.test(url.pathname),
            handler: 'CacheFirst',
            options: { cacheName: 'zenify-moods', expiration: { maxEntries: 24, maxAgeSeconds: 30 * 86400 } }
          },
          {
            urlPattern: ({sameOrigin, request}) => sameOrigin && request.destination === 'font',
            handler: 'StaleWhileRevalidate',
            options: { cacheName: 'zenify-fonts', expiration: { maxEntries: 15 } }
          },
          {
            urlPattern: /^https:\/\/res\.cloudinary\.com\/.*/i,
            handler: 'CacheFirst',
            options: {
              cacheName: 'cloudinary-images',
              expiration: {
                maxEntries: 100,
                maxAgeSeconds: 60 * 60 * 24 * 30 // 30 days
              },
              cacheableResponse: { statuses: [0, 200] }
            }
          }
        ]
      }
    })
  ],
  server: {
    port: 3001,
    proxy: {
      '/api': {
        target: 'http://localhost:3000',
        changeOrigin: true,
      },
      '/ws': {
        target: 'http://localhost:3000',
        changeOrigin: true,
        ws: true,
      }
    }
  },
  resolve: {
    alias: {
      '@': path.resolve(__dirname, './src'),
      'next/link': path.resolve(__dirname, './src/lib/next-link-compat.tsx'),
      'next/navigation': path.resolve(__dirname, './src/lib/next-navigation-compat.ts'),
    },
  },
  envPrefix: ['VITE_', 'NEXT_PUBLIC_'],
  esbuild: {
    drop: process.env.NODE_ENV === 'production' ? ['console', 'debugger'] : [],
  },
  build: {
    rollupOptions: {
      onwarn(warning, warn) {
        // Suppress "use client" directive warnings
        if (warning.code === 'MODULE_LEVEL_DIRECTIVE') {
          return;
        }
        warn(warning);
      },
      output: {
        manualChunks(id) {
          const normalized = id.replace(/\\/g, '/');
          if (normalized.includes('/node_modules/')) {
            if (normalized.includes('lucide-react') || normalized.includes('@animateicons')) {
              return 'vendor-icons';
            }
            if (normalized.includes('@radix-ui') || normalized.includes('/radix-ui/')) {
              return 'vendor-radix';
            }
            if (normalized.includes('framer-motion')) {
              return 'vendor-motion';
            }
            if (normalized.includes('@tanstack')) {
              return 'vendor-query';
            }
            if (normalized.includes('react-hook-form') || normalized.includes('@hookform') || normalized.includes('/zod/')) {
              return 'vendor-forms';
            }
            if (normalized.includes('@hello-pangea') || normalized.includes('react-day-picker')) {
              return 'vendor-heavy-ui';
            }
            if (
              normalized.includes('/node_modules/react/') ||
              normalized.includes('/node_modules/react-dom/') ||
              normalized.includes('/node_modules/react-router-dom/') ||
              normalized.includes('/node_modules/react-router/') ||
              normalized.includes('/node_modules/zustand/') ||
              normalized.includes('/node_modules/react-helmet-async/') ||
              normalized.includes('/node_modules/scheduler/')
            ) {
              return 'vendor-react';
            }
            if (normalized.includes('axios') || normalized.includes('date-fns') || normalized.includes('idb-keyval') || normalized.includes('clsx') || normalized.includes('tailwind-merge')) {
              return 'vendor-utils';
            }
          }
        }
      }
    },
  },
});
