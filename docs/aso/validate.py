"""カタログ、ストア入力値、撮影用の見出しと任意の出力 PNG をオフライン検査する。"""
import json
from pathlib import Path
import re
import struct
import sys
import unicodedata


HERE = Path(__file__).resolve().parent
SHOTS = HERE / "screenshots"
RESOURCES = HERE.parents[1] / "Pulse" / "Resources"
LANGUAGES = ("ja", "en-US", "zh-Hant", "ko", "es-MX", "pt-BR")
BUNDLE = {"en" if lang == "en-US" else lang for lang in LANGUAGES}
FIELDS = {"App名": 30, "サブタイトル": 30, "キーワード": 100, "プロモーションテキスト": 170, "概要": 4000}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def placeholders(text):
    return re.findall(r"%(?:lld|@)", text)


def check_catalog(name):
    catalog = load(RESOURCES / f"{name}.xcstrings")
    require(catalog["sourceLanguage"] == "ja", name)
    for key, item in catalog["strings"].items():
        if item.get("shouldTranslate") is False:
            require(key in {"Pulse", "/Applications/Pulse.app", "Copyright © 2026 Pulse Project", "↑ %@", "↓ %@"}, key)
            continue
        require(set(item["localizations"]) == BUNDLE, f"{key} の言語が不足")
        for lang, loc in item["localizations"].items():
            unit = loc["stringUnit"]
            require(unit["state"] == "translated" and unit["value"].strip(), f"{key} {lang}")
            require(placeholders(unit["value"]) == placeholders(key), f"{key} {lang} の引数不一致")
    print(f"{name} {len(catalog['strings'])} keys")


def check_metadata(lang):
    content = (HERE / "metadata" / f"{lang}.md").read_text(encoding="utf-8")
    parts = re.split(r"^## (.+)$", content, flags=re.M)
    require(parts[1::2] == list(FIELDS), f"{lang} 見出し不一致")
    data = dict(zip(parts[1::2], (s.strip() for s in parts[2::2])))
    for field, limit in FIELDS.items():
        require(0 < len(data[field]) <= limit, f"{lang} {field} 文字数")
    keywords = data["キーワード"]
    require(len(keywords.encode("utf-8")) <= 100 and not re.search(r"\s", keywords), f"{lang} キーワード")
    terms = unicodedata.normalize("NFKC", keywords).casefold().split(",")
    title = unicodedata.normalize("NFKC", data["App名"] + " " + data["サブタイトル"]).casefold()
    require(len(terms) == len(set(terms)) and all(terms), f"{lang} キーワード重複または空欄")
    for term in terms:
        require(term not in title, f"{lang} 重複 {term}")
    intro = data["概要"].split("\n\n")[0].splitlines()
    require(len(intro) == 3, f"{lang} 冒頭の行数")
    print(lang, *(len(data[key]) for key in FIELDS), f"{len(keywords.encode('utf-8'))} B")


def check_image(path):
    header = path.read_bytes()[:26]
    require(header[:8] == b"\x89PNG\r\n\x1a\n", str(path))
    require(struct.unpack(">IIBB", header[16:26]) == (2880, 1800, 8, 2), f"RGB 2880×1800 ではありません {path}")


if __name__ == "__main__":
    check_catalog("Localizable")
    check_catalog("InfoPlist")
    scenes = load(SHOTS / "scenes.json")
    copy = load(SHOTS / "copy.json")
    require(len(scenes) == len({scene["id"] for scene in scenes}) == 6, "画面数")
    require(set(copy) == set(LANGUAGES), "文案の言語")
    print("locale name subtitle keywords promo description keyword_bytes")
    for language in LANGUAGES:
        check_metadata(language)
        require(len(copy[language]) == len(scenes), f"{language} 文案数")
        for scene, (headline, subtitle) in zip(scenes, copy[language]):
            require(len(headline.splitlines()) == 2 and subtitle.strip(), f"{language} {scene['id']}")
            if len(sys.argv) == 2:
                check_image(Path(sys.argv[1]) / language / (scene["id"] + ".png"))
    countries = re.findall(r"\(([A-Z]{2})\)", (HERE / "release-regions.md").read_text().split("追加除外")[0])
    require(len(countries) == len(set(countries)) == 27 and "CN" not in countries, "EU 加盟国数")
