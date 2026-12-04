import { defineConfig } from 'vite';

export default defineConfig({
  base: './',
  build: {
    target: 'es2022',
    rollupOptions: {
      external: (id) => /^https?:\/\//.test(id),
    },
    sourcemap: true,
    assetsInlineLimit: 0,
  },
  server: {
    host: '0.0.0.0',
    port: 5173,
    strictPort: true,
  },
});