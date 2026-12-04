import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "ChessLens — Play, Review & Puzzles" },
      { name: "description", content: "Play computer opponents, save your games and PGNs, and review every move with Stockfish in ChessLens." },
      { property: "og:title", content: "ChessLens — Play, Review & Puzzles" },
      { property: "og:description", content: "Computer opponents, saved games, chess analysis and puzzle training." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary_large_image" },
    ],
  }),
  component: Index,
});

function Index() {
  return (
    <iframe
      src="/chess/index.html"
      title="ChessLens game review and puzzles"
      className="block h-dvh w-full border-0 bg-background"
      allow="autoplay; fullscreen"
    />
  );
}
