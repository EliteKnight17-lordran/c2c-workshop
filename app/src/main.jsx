// Entry point: puts the <App /> component into the <div id="root"> in index.html.
// (No React StrictMode here: in dev it calls the API twice, which would make
// the visitor counter jump by 2 and confuse everyone.)
import { createRoot } from "react-dom/client";
import App from "./App.jsx";
import "./index.css";

createRoot(document.getElementById("root")).render(<App />);
