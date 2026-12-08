# dmgbuild 설정. Scripts/build-dmg.sh가 쓴다(-D app=<번들 경로> -D root=<저장소 경로>).
# 창 크기와 아이콘 자리는 Scripts/generate-dmg-background.swift와 같아야 한다.
import os.path

app = defines["app"]  # noqa: F821
root = defines["root"]  # noqa: F821
name = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(root, "Resources", "Dachsniff.icns")
background = os.path.join(root, "Resources", "dmg", "background.tiff")

# 창 높이는 제목줄·아래 막대를 포함하므로 배경(400)보다 그만큼 크게 잡는다.
window_rect = ((200, 120), (660, 460))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {name: (170, 190), "Applications": (490, 190)}
