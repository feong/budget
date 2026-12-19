"""App 图标：照片的橘子切成 8 瓣、吃掉一瓣，浅色、深色、着色三版，1024 × 1024，不带透明。
橘子是 `swift run SkinSheet icon` 用 App 里同一块板子画的（12-19 换掉原来这里用 Pillow 画的平面橘子）。
用法：在仓库根目录跑 python3 Design/AppIcon/make_icon.py App/Resources/Assets.xcassets/AppIcon.appiconset（需要 Pillow）
"""
import subprocess, sys, tempfile
from PIL import Image, ImageChops, ImageOps

out = sys.argv[1]
with tempfile.TemporaryDirectory() as folder:
    subprocess.run(["swift", "run", "--package-path", "Packages/BiteKit", "SkinSheet", "icon", folder], check=True)
    light = Image.open(f"{folder}/AppIcon.png").convert("RGB")
    dark = Image.open(f"{folder}/AppIcon-Dark.png").convert("RGB")
light.save(f"{out}/AppIcon.png")
dark.save(f"{out}/AppIcon-Dark.png")
# 着色版：系统要灰度图，越亮染得越浓。瓣是主角，所以瓣最亮，瓤和吃掉的那一瓣压暗，放在黑底上。
# 照片里白的瓤直接转灰会比瓣还亮，所以按「有多橙」（红减蓝）来定亮暗。
r, g, b = dark.split()
tinted = ImageOps.autocontrast(ImageChops.subtract(r, b), cutoff=1)
tinted.convert("RGB").save(f"{out}/AppIcon-Tinted.png")
