# QuickTodo Windows 图标生成脚本
# 从 macOS 端同一张 1024px 母版（apps/macos/Assets/QuickTodo-1024.png）生成多尺寸 .ico，
# 保证 Windows 客户端与 mac 客户端图标一致。
# 说明：Pillow 自带的 ICO 编码器只会保留单一尺寸，这里手工拼标准 ICO 容器
# （ICONDIR + ICONDIRENTRY + PNG 压缩条目，Windows Vista 及以上全支持）。
import struct
from io import BytesIO
from pathlib import Path
from PIL import Image

REPO = Path(__file__).resolve().parents[3]
SRC = REPO / "apps" / "macos" / "Assets" / "QuickTodo-1024.png"
OUT = REPO / "apps" / "windows" / "src" / "QuickTodo.Windows" / "Resources" / "AppIcon.ico"
SIZES = [16, 24, 32, 48, 64, 128, 256]

def main() -> None:
    im = Image.open(SRC).convert("RGBA")
    entries = []
    blobs = []
    for n in SIZES:
        buf = BytesIO()
        im.resize((n, n), Image.Resampling.LANCZOS).save(buf, format="PNG")
        blobs.append(buf.getvalue())
    header = struct.pack("<HHH", 0, 1, len(SIZES))
    offset = 6 + 16 * len(SIZES)
    body = b""
    for n, blob in zip(SIZES, blobs):
        entries.append(struct.pack("<BBBBHHII",
                                   n % 256, n % 256, 0, 0, 1, 32, len(blob), offset))
        offset += len(blob)
        body += blob
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(header + b"".join(entries) + body)
    print("wrote", OUT, OUT.stat().st_size, "bytes, sizes:", SIZES)

if __name__ == "__main__":
    main()
