// Vite builds the React app into plain static files in dist/,
// which is exactly what S3 + CloudFront serve.
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
});
