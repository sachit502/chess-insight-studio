import { createFileRoute } from "@tanstack/react-router";

// stockfish.online sends no CORS headers, so the web build asks for engine
// evaluations through this same-origin proxy. Only fen and depth pass through.
export const Route = createFileRoute("/api/public/engine")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const params = new URL(request.url).searchParams;
        const fen = params.get("fen") ?? "";
        const depth = Math.min(Math.max(Number(params.get("depth")) || 12, 1), 15);
        if (!/^[1-8pnbrqkPNBRQK/]+ [wb] [KQkq-]+ [a-h1-8-]+ \d+ \d+$/.test(fen)) {
          return new Response("Invalid position", { status: 400 });
        }
        try {
          const upstream = await fetch(
            `https://stockfish.online/api/s/v2.php?fen=${encodeURIComponent(fen)}&depth=${depth}`,
            { signal: AbortSignal.timeout(20000) },
          );
          return new Response(await upstream.text(), {
            status: upstream.status === 200 ? 200 : 502,
            headers: { "Content-Type": "application/json" },
          });
        } catch {
          return new Response("Engine unavailable", { status: 502 });
        }
      },
    },
  },
});
