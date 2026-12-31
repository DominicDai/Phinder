"""Set or verify Finder presentation in an isolated mounted disk image."""
from pathlib import Path
import sys
import subprocess
from ds_store import DSStore
from mac_alias import Alias, Bookmark


root = Path(sys.argv[1])
store = str(root / ".DS_Store")
positions = {"Phinder.app": (140, 194), "Applications": (520, 194)}
background = root / ".background/background-multi.tiff"
if sys.argv[2] == "write":
    alias = Alias.for_file(str(background))
    # Keep only the background file and volume metadata. Native bookmarks can
    # also include a second record pointing to the packager's local DMG.
    raw = subprocess.check_output(["swift", "Scripts/InstallerBackground.swift", str(background), "write"])
    bookmark = Bookmark.from_bytes(raw)
    bookmark.tocs = bookmark.tocs[:1]
    fields = bookmark.tocs[0][1]
    for key in list(fields):
        if key not in {0x1004, 0x1005, 0x1010, 0x1040, 0x2000, 0x2002, 0x2005,
                       0x2010, 0x2011, 0x2012, 0x2013, 0x2020, 0xd010}:
            del fields[key]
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
    data = Path(store).read_bytes().lower()
    assert all(key not in data for key in (b"/users/", b".dmg", b"app-sandbox", b"phinder_macos"))
    subprocess.run(["swift", "Scripts/InstallerBackground.swift", str(background), "verify"],
                   input=ds["."]["pBBk"].to_bytes(), check=True)
print("PASS installer layout, icon positions and background")
