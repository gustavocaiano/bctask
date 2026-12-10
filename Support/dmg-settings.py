from pathlib import Path

app = Path(defines["app"])
format = "UDZO"
files = [str(app)]
symlinks = {"Applications": "/Applications"}
icon = str(app / "Contents" / "Resources" / "BCTask.icns")

background = "builtin-arrow"
window_rect = ((100, 100), (640, 280))
icon_locations = {app.name: (140, 120), "Applications": (500, 120)}
icon_size = 128
text_size = 14
