import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';

export default defineConfig({
  plugins: [svelte()],
  assetsInclude: ['**/*.glsl'],
  build: {
    rollupOptions: {
      output: {
        manualChunks: {
          'three': ['three'],
          'tone': ['tone']
        }
      }
    },
    // Enable minification (using esbuild, which is faster than terser)
    minify: 'esbuild',
    target: 'es2020'
  },
  // Optimize dependency pre-bundling
  optimizeDeps: {
    include: ['three'],
    exclude: ['tone'] // Lazy-loaded, don't pre-bundle
  }
});
