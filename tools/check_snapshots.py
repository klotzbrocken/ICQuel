import os
from pathlib import Path
import subprocess
import sys
from PIL import Image, ImageStat

def expected(theme, mode):
    incoming, send = ("sess*", "sess*") if theme in ("modern", "xp") else ("in*", "send*")
    yield "main-main"
    yield "incoming-" + incoming
    if mode == "previews":
        return
    yield from ("live-main", "setup-wizard", "conn-connect", "edit-edit*", "hidedemo-main",
                "im-in-" + incoming, "im-send-" + send, "send-" + send, "about-about",
                "add-add", "archive-archive", "find-find", "active-active", "gif-gif")
    yield from (f"p{i}-prefs" for i in range(9))
    yield from ("offline-" + send, "reopened-" + send, "retry-archive", "retry-" + send,
                "background-main", "background-sess*", "long-sess*", "verified-main")
    if theme == "xp":
        yield from ("presence-main", "signin-signin", "games-xpGames", "draw-sess*")
    if theme in ("classic", "platinum", "aqua"):
        yield "away-delx"


def verify(folder, theme, mode="all"):
    errors = []
    for window in expected(theme, mode):
        matches = list(folder.glob(window + ".png"))
        if len(matches) != 1:
            errors.append(f"expected one {window}.png, found {len(matches)}")
    files = list(folder.glob("*.png"))
    for file in files:
        try:
            with Image.open(file) as image:
                if image.format != "PNG" or min(image.size) < 40:
                    raise ValueError("invalid format or dimensions")
                rgba = image.convert("RGBA")
                alpha = rgba.getchannel("A")
                if not alpha.getbbox() or max(ImageStat.Stat(rgba.convert("RGB"), alpha).stddev) < 2:
                    raise ValueError("blank snapshot")
        except (OSError, ValueError) as error:
            errors.append(f"{file.name}: {error}")
    return len(files), errors


if __name__ == "__main__":
    binary, root, mode, selected = sys.argv[1:]
    env = {k: v for k, v in os.environ.items() if not k.startswith("ICQ_")}
    if mode == "previews":
        env.update(ICQ_ONLY="main,incoming", ICQ_SCALE="1.05")

    failed = False
    for theme in ("classic", "modern", "aqua", "platinum", "xp"):
        if selected not in ("all", theme):
            continue
        folder = Path(root) / theme
        folder.mkdir()
        options = dict(env, ICQ_THEME=theme, ICQ_SNAPSHOT=str(folder))
        if mode == "all":
            options["ICQ_SCALE"] = os.environ.get("ICQ_QA_SCALE", "1.05")
            if theme == "modern":
                options["ICQ_DARK" if os.environ.get("ICQ_QA_DARK") == "1" else "ICQ_LIGHT"] = "1"
        if mode == "previews" and theme == "modern":
            options["ICQ_LIGHT"] = "1"
        try:
            subprocess.run([binary], env=options, check=True, timeout=120)
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as error:
            print(f"{theme} failed: {error}", file=sys.stderr)
            failed = True
            continue

        count, errors = verify(folder, theme, mode)
        print(f"{theme}: {count} snapshots, {len(errors)} errors")
        for error in errors:
            print(f"  {error}", file=sys.stderr)
        failed |= bool(errors)
    sys.exit(int(failed))
