"""Set or verify Finder presentation in an isolated mounted disk image."""
from pathlib import Path
import sys
from ds_store import DSStore
from mac_alias import Alias, Bookmark
from mac_alias.bookmark import kBookmarkVolumePath, kBookmarkVolumeURL, URL

root = Path(sys.argv[1])
store = str(root / ".DS_Store")
positions = {"Phinder.app": (140, 194), "Applications": (520, 194)}
background = root / ".background/background-multi.tiff"
if sys.argv[2] == "write":
    alias = Alias.for_file(str(background))
    # Avoid embedding the packager's home or build directory in the image.
    alias.volume.posix_path = b"/Volumes/" + alias.volume.name
    bookmark = Bookmark.for_file(str(background))
    volume = alias.volume.posix_path.decode()
    bookmark[kBookmarkVolumePath] = volume
    bookmark[kBookmarkVolumeURL] = URL(Path(volume).as_uri())
    with DSStore.open(store, "w+") as ds:
        ds["."]["pBBk"] = bookmark
        ds["."]["vSrn"] = ("long", 1)
        ds["."]["icvl"] = ("type", b"icnv")
        ds["."]["bwsp"] = dict(ShowStatusBar=False, ShowPathbar=False, ShowSidebar=False,
                               ShowToolbar=False, ShowTabView=False, ContainerShowSidebar=False,
                               WindowBounds="{{110, 100}, {660, 356}}")
        ds["."]["icvp"] = dict(viewOptionsVersion=1, arrangeBy="none", iconSize=96.0,
                               textSize=15.0, gridSpacing=100.0, showItemInfo=False,
                               labelOnBottom=True, showIconPreview=True, backgroundType=2,
                               backgroundColorRed=1.0, backgroundColorGreen=1.0, backgroundColorBlue=1.0,
                               gridOffsetX=0.0, gridOffsetY=0.0, scrollPositionX=0.0, scrollPositionY=0.0,
                               backgroundImageAlias=alias.to_bytes())
        for name, point in positions.items():
            ds[name]["Iloc"] = point

with DSStore.open(store, "r") as ds:
    assert {p.name for p in root.iterdir() if not p.name.startswith(".")} == set(positions)
    for name, point in positions.items():
        assert (root / name).exists() and ds[name]["Iloc"] == point
    assert ds["."]["bwsp"]["ShowToolbar"] is False
    image = Alias.from_bytes(ds["."]["icvp"]["backgroundImageAlias"])
    assert image.target.cnid == background.stat().st_ino
    assert b"/Users/" not in Path(store).read_bytes()
print("PASS installer layout, icon positions and background")
