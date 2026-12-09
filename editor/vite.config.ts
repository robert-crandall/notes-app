import { defineConfig } from "vite";
import path from "node:path";

export default defineConfig({
  base: "./",
  build: {
    outDir: path.resolve(__dirname, "../Sources/NotesApp/Resources/EditorBundle"),
    emptyOutDir: true,
    sourcemap: false,
    target: "safari17",
    rollupOptions: {
      output: {
        entryFileNames: "editor.js",
        chunkFileNames: "chunk-[name].js",
        assetFileNames: "editor.[ext]",
      },
    },
  },
});
