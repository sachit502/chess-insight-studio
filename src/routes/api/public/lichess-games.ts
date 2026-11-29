import { createFileRoute } from "@tanstack/react-router";

// Lichess requires game-export requests to carry a User-Agent that identifies
// the application; browsers cannot set one, so the web build calls this
// same-origin proxy instead of lichess directly.
const AGENT =
  "ChessLens/1.0 (chess game review app; +https://id-preview--f027b269-9720-4a1e-b238-303d73961aff.lovable.app)";

export const Route = createFileRoute("/api/public/lichess-games")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const user = new URL(request.url).searchParams.get("user") ?? "";
        if (!/^[A-Za-z0-9_\-.]{1,30}$/.test(user)) {
          return new Response("Invalid username", { status: 400 });
        }

        const upstream = await fetch(
          `https://lichess.org/api/games/user/${encodeURIComponent(user)}?max=20&pgnInJson=true&opening=true`,
          {
            headers: {
              Accept: "application/x-ndjson",
              "User-Agent": AGENT,
            },
            signal: AbortSignal.timeout(25000),
          },
        );

        if (upstream.status !== 200) {
          return new Response(
            upstream.status === 404 ? "Player not found on Lichess" : "Lichess is unavailable",
            { status: upstream.status === 404 ? 404 : 502 },
          );
        }

        return new Response(await upstream.text(), {
          headers: {
            "Content-Type": "application/x-ndjson",
            "Access-Control-Allow-Origin": "*",
          },
        });
      },
    },
  },
});
