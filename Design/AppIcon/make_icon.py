"""App 图标：每种皮肤一款，各有浅色、深色、着色三版，1024 × 1024，不带透明。橘子是默认那款，别的在设置里换。
画在 `Packages/BiteKit/Sources/SkinStudio/Icons.swift`；这里转出着色版，摆进 Assets.xcassets，再给挑图标那一页各存一张小图。
用法：在仓库根目录跑 python3 Design/AppIcon/make_icon.py [皮肤…]（需要 Pillow），不写皮肤就全部重画。巧克力、草莓、钞票、猪猪储蓄罐是现拍的，一共要几分钟，别的几秒。
"""
import io, json, os, struct, subprocess, sys, tempfile
from PIL import Image, ImageCms, ImageFilter, ImageOps

ASSETS = "App/Resources/Assets.xcassets"
# 着色版：系统要灰度图，越亮染得越浓，所以主角最亮，底下全黑。
# 白的瓤、白的膜直接转灰会比瓣、比籽还亮，这样的几款按「有多橙」「有多红」来定亮暗。
# 每款：红、绿、蓝各乘多少；最暗、最亮的百分之几压成全黑、全白；中间调亮（比 1 小）还是调暗。
TINTS = {
    "orange": ((1, 0, -1), (1, 1), 1),
    "koi": ((0.65, 0.45, -0.1), (45, 1), 0.9),
    "flower": ((0.3, 0.6, 0.1), (0, 1), 1),
    "balloon": ((0.4, 0.5, 0.1), (0, 1), 0.85),
    "chocolate": ((0.4, 0.5, 0.1), (1, 1), 0.8),
    "capybara": ((0.7, 0.5, -0.35), (1, 1), 0.8),
    "strawberry": ((0.7, 0.4, -0.1), (1, 1), 0.9),
    "sheep": ((0.3, 0.6, 0.1), (0, 1), 1),
    "blueberry": ((-0.6, 0.2, 1.3), (1, 1), 0.9),
    "crab": ((0.5, 0.45, 0.05), (0, 1), 0.85),
    "cash": ((0.3, 0.6, 0.1), (0, 1), 1),
    "penguin": ((0.3, 0.6, 0.1), (0, 1), 0.8),
    "pomegranate": ((1, -0.6, -0.4), (1, 1), 1),
    "jellyfish": ((0.5, 0.2, 0.3), (0, 0.5), 0.8),
    "piggy": ((0.4, 0.5, 0.1), (1, 1), 1.5),
    "hedgehog": ((0.35, 0.55, 0.1), (0, 1), 1),
}
SRGB = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB"))
# 描述文件的第 24 到 35 个字节是生成它的时刻，定死：不然图没变，每次重画出来的文件也都不一样。
ICC = SRGB.tobytes()
ICC = ICC[:24] + struct.pack(">6H", 2026, 1, 1, 0, 0, 0) + ICC[36:]
INFO = {"author": "xcode", "version": 1}


def tinted(picture, weights, cutoff, gamma):
    gray = ImageOps.autocontrast(picture.convert("L", matrix=(*weights, 0)), cutoff=cutoff)
    return gray.point([round(255 * (level / 255) ** gamma) for level in range(256)]).convert("RGB")


def srgb(picture):
    """换成 sRGB：广色域的图系统会另存一份 16 位的，大一倍多。颜色不艳的，画出来就是 sRGB，没带色彩描述文件。"""
    if "icc_profile" not in picture.info:
        return picture
    profile = ImageCms.ImageCmsProfile(io.BytesIO(picture.info["icc_profile"]))
    return ImageCms.profileToProfile(picture, profile, SRGB, outputMode="RGB")


def lean(picture):
    """默认以外的都装在 App 里，图标只能无损存，1024 的一张要 1 到 2 MB。
    主屏上最大两百来个像素：缩到 256，再一格放成四格，看不出差别，只占十分之一。"""
    small = picture.resize((256, 256), Image.LANCZOS).filter(ImageFilter.UnsharpMask(0.7, 60, 0)).resize(picture.size, Image.NEAREST)
    # 色彩描述文件存的时候另给。着色版是灰的，不给：带着原来那张广色域的，又会多存一份。
    small.info.pop("icc_profile", None)
    return small


def write(folder, images):
    """`images`：文件名对外观，外观没有的是 None。"""
    listed = []
    for name, look in images.items():
        entry = {"filename": name, "idiom": "universal"}
        if folder.endswith(".appiconset"):
            entry |= {"platform": "ios", "size": "1024x1024"}
        else:
            entry |= {"scale": "3x"}
        if look:
            entry["appearances"] = [{"appearance": "luminosity", "value": look}]
        listed.append(entry)
    with open(f"{folder}/Contents.json", "w") as file:
        json.dump({"images": listed, "info": INFO}, file, indent=2, sort_keys=True, separators=(",", " : "))
        file.write("\n")


skins = sys.argv[1:] or list(TINTS)
if unknown := [skin for skin in skins if skin not in TINTS]:
    sys.exit(f"没有这种皮肤：{' '.join(unknown)}")
with tempfile.TemporaryDirectory() as folder:
    subprocess.run(["swift", "run", "-c", "release", "--package-path", "Packages/BiteKit", "SkinStudio", "--icons", "--out", folder, *skins], check=True)
    for skin in skins:
        light, dark, alone = (Image.open(f"{folder}/{skin}{look}.png").convert("RGB") for look in ("", "-Dark", "-Alone"))
        name = "AppIcon" if skin == "orange" else f"AppIcon-{skin}"
        out = f"{ASSETS}/{name}.appiconset"
        os.makedirs(out, exist_ok=True)
        # 橘子的着色版照深色那张转，别的照只有东西的那张。
        gray = tinted(dark if skin == "orange" else alone, *TINTS[skin])
        # 默认那款 App Store 也用，照原样存。
        fine, keep = (lambda p: p, {}) if skin == "orange" else (lambda p: lean(srgb(p)), {"icc_profile": ICC, "optimize": True})
        fine(light).save(f"{out}/{name}.png", **keep)
        fine(dark).save(f"{out}/{name}-Dark.png", **keep)
        (gray if skin == "orange" else lean(gray)).save(f"{out}/{name}-Tinted.png", optimize=skin != "orange")
        write(out, {f"{name}.png": None, f"{name}-Dark.png": "dark", f"{name}-Tinted.png": "tinted"})
        # 挑图标那一页上的小图，最大 100 点，3 倍：App 自己读不到图标那几张。
        # 只有浅色的：桌面默认的样式，系统开着深色模式也照样是浅色那版，App 又问不到桌面用的是哪种样式。
        out = f"{ASSETS}/Icons/{skin}.imageset"
        os.makedirs(out, exist_ok=True)
        srgb(light).resize((300, 300), Image.LANCZOS).save(f"{out}/{skin}.jpg", quality=92, subsampling=0, optimize=True, icc_profile=ICC)
        write(out, {f"{skin}.jpg": None})
with open(f"{ASSETS}/Icons/Contents.json", "w") as file:
    json.dump({"info": INFO, "properties": {"provides-namespace": True}}, file, indent=2, sort_keys=True, separators=(",", " : "))
    file.write("\n")
