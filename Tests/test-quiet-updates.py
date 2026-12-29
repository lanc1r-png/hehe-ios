"""Regression guard for UI-only quiet updates. The release center must remain."""
from pathlib import Path
root = Path(__file__).resolve().parents[1]
app = (root / "Hehe/App.swift").read_text()
favorites = (root / "Hehe/FavoritesView.swift").read_text()
center = (root / "Hehe/NewInFavoritesView.swift").read_text()
card = app.split("struct FavCard: View", 1)[1].split("// MARK:", 1)[0]
assert "newCount" not in card, "Favorite covers must not mark new releases"
assert ".badge(" not in app.split("struct RootView: View", 1)[1].split("\nstruct ", 1)[0]
assert "meta.newCount(" not in favorites and "bell.badge" not in favorites
assert "showNew = true" in favorites and "NewInFavoritesView()" in favorites
assert "meta.newCount(" in center and "FavUpdater.refresh(" in center
assert "FavUpdater.refreshIfDue()" in app
print("Quiet updates: release center retained; no badges in Favorites or tab")
