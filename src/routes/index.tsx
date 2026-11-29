import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "ChessLens — Game Review & Puzzles" },
      { name: "description", content: "Review chess games with Stockfish evaluations, move classifications, tactical ideas, and puzzles in ChessLens." },
      { property: "og:title", content: "ChessLens — Game Review & Puzzles" },
      { property: "og:description", content: "Chess game analysis, move-by-move review, and puzzle training." },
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
