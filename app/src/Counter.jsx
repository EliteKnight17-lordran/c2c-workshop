import { useEffect, useState } from "react";

// The API address is "baked in" when you run npm run build (Lab 3).
// It comes from app/.env on your laptop, or from the pipeline in Lab 4.
const API_URL = import.meta.env.VITE_API_URL;

export default function Counter() {
  const [count, setCount] = useState(null);
  const [error, setError] = useState(null);

  // Runs once when the page loads: call GET /count and show the number.
  useEffect(() => {
    if (!API_URL) return; // not connected yet (before Lab 3)

    fetch(API_URL + "/count")
      .then((response) => {
        if (!response.ok) throw new Error("API answered " + response.status);
        return response.json();
      })
      .then((data) => setCount(data.count))
      .catch((err) => setError(err.message));
  }, []);

  if (!API_URL) {
    return <p className="counter muted">Visitor counter not connected yet (Lab 3).</p>;
  }
  if (error) {
    // Most common cause: CORS. Open the browser console (F12) for details.
    return <p className="counter error">Counter error: {error}. Check the browser console (F12).</p>;
  }
  if (count === null) {
    return <p className="counter muted">Counting visitors…</p>;
  }
  return (
    <p className="counter">
      You are visitor number <strong>{count}</strong>
    </p>
  );
}
