import type { Config } from "tailwindcss";

export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        goday: {
          yellow: "#ffd200",
          yellowDark: "#e7b900",
          teal: "#16bfd1",
          blue: "#1c9ad6",
          orange: "#f4a51c",
          ink: "#101010",
          muted: "#6f6f6f",
          cream: "#fff9d8",
          surface: "#ffffff",
          line: "#111111"
        }
      },
      boxShadow: {
        goday: "0 8px 24px rgba(0,0,0,0.10)",
        tab: "0 -5px 14px rgba(0,0,0,0.16)"
      },
      borderRadius: {
        goday: "18px",
        card: "16px",
        pill: "999px"
      },
      fontFamily: {
        sans: ["Inter", "Arial", "Tahoma", "system-ui", "sans-serif"],
        display: ["Trebuchet MS", "Inter", "Arial", "sans-serif"],
        serifgo: ["Georgia", "Times New Roman", "serif"]
      }
    }
  },
  plugins: []
} satisfies Config;
