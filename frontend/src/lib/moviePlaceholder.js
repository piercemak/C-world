const revisions = { thegrey: "53e47519f8c3", clayface: "3b86fd0a6f3e" };

export function moviePlaceholder(id) {
  const revision = revisions[id];
  return `/images/${id}/placeholders/${id}_placeholder.png${revision ? "?v=" + revision : ""}`;
}
