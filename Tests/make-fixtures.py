"""Generate format-compatible offline fixtures. No controller or user files are required."""
import base64
import hashlib
import json
from pathlib import Path
import struct
import sys
import zipfile

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)


def title(data, name):
    data[770:786] = name.encode("utf-16-le").ljust(16, b"\0")


def stock(name):
    cfg = bytearray(840)
    cfg[0:3] = bytes([1, 3, 84])
    for key in range(32):
        cfg[13 + key * 3] = 255
    cfg[230:768] = bytes(6) + b"\xff" * 532
    title(cfg, name)
    light = bytearray(500)
    light[:9] = bytes([0, 2, 0, 0, 0, 4, 50, 5, 5])
    for i in range(5):
        light[20 + i * 30:23 + i * 30] = bytes([16 + i, 64, 82])
    return cfg, light


slots = [stock(n) for n in ["常规游戏配置", "枪战游戏配置", "格斗游戏配置", "日常"]]
game = bytearray(slots[2][0])
title(game, "丝之歌")
game[230:236] = bytes([2, 0, 7, 0, 0, 0])
for i, (trigger, horizontal) in enumerate([(18, 1), (19, 3)]):
    game[13 + trigger * 3] = 32
    steps = zip([0, 2, 4, 10, 11, 12], [horizontal, 2, 7, 7, 2, horizontal], [1, 1, 1, 0, 0, 0])
    record = bytes([trigger, 6, 0, 1]) + b"".join(struct.pack("<HBB", *s) for s in steps)
    offset = 236 + i * 28
    game[offset:offset + len(record)] = record

with zipfile.ZipFile(out / "legacy.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for i, (cfg, led) in enumerate(slots, 1):
        archive.writestr(f"原预设/pc-{i}-config.bin", cfg)
        archive.writestr(f"原预设/pc-{i}-led.bin", led)
    archive.writestr("丝之歌-3号预设.bin", game)

records = []
for i, (cfg, led) in enumerate(slots, 1):
    cfg = game if i == 3 else cfg
    image = {key: base64.b64encode(data).decode("ascii") for key, data in [("config", cfg), ("lighting", led)]}
    records.append(dict(slot=i, image=image, sha256=hashlib.sha256(cfg + led).hexdigest()))
(out / "demo.v4backup").write_text(json.dumps(dict(format="Vader4Pro.PC", version=1, date=0, records=records)), encoding="utf-8")
