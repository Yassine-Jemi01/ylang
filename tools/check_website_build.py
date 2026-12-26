#!/usr/bin/env python3
"""Validate the fully assembled YLang GitHub Pages website."""

from __future__ import annotations

from html.parser import HTMLParser
from pathlib import Path
import json
import re
import sys
from urllib.parse import quote, unquote, urlsplit
from xml.etree import ElementTree as ET

BASE_URL = "https://yassine-jemi01.github.io/ylang/"
PROJECT_PREFIX = "/ylang"
CSS_URL = re.compile(r"url\(\s*(['\"]?)(.*?)\1\s*\)", re.IGNORECASE)
MAP_ENTRY = re.compile(r"'([^']+)'\s*:\s*'([^']+)'")

APP_ROUTES = (
    "learn/index.html",
    "docs.html",
    "learn/reference/HTTP.html",
    "learn/reference/JSON.html",
    "learn/reference/DEBUGGER.html",
    "learn/reference/CLI.html",
    "learn/reference/CHANGELOG-2.3.0.html",
    "learn/reference/SECURITY.html",
    "learn/reference/PERFORMANCE.html",
    "learn/ylanglings.html",
)


class LinkParser(HTMLParser):
    """Collect local references, element IDs, and document language metadata."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.references: list[str] = []
        self.favicons: list[str] = []
        self.ids: list[str] = []
        self.language: str | None = None
        self.direction: str | None = None

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = dict(attrs)
        if tag == "html":
            self.language = values.get("lang")
            self.direction = values.get("dir")
        element_id = values.get("id")
        if element_id:
            self.ids.append(element_id)
        for attribute in ("href", "src", "poster"):
            value = values.get(attribute)
            if value:
                self.references.append(value)
        if tag == "link":
            rel_tokens = set((values.get("rel") or "").lower().split())
            icon_href = values.get("href")
            if "icon" in rel_tokens and icon_href:
                self.favicons.append(icon_href)
        srcset = values.get("srcset")
        if srcset:
            for candidate in srcset.split(","):
                parts = candidate.strip().split()
                if parts:
                    self.references.append(parts[0])


def fail(message: str) -> None:
    raise SystemExit(f"Website integrity check failed: {message}")


def json_ld_types(source: str, page_name: str) -> set[str]:
    """Parse JSON-LD blocks and return their declared schema types."""
    blocks = re.findall(
        r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>',
        source,
        re.IGNORECASE | re.DOTALL,
    )
    if not blocks:
        fail(f"{page_name} is missing structured JSON-LD data")
    types: set[str] = set()
    for block in blocks:
        try:
            payload = json.loads(block)
        except json.JSONDecodeError as error:
            fail(f"{page_name} contains invalid JSON-LD: {error}")
        entries = payload if isinstance(payload, list) else [payload]
        for entry in entries:
            if isinstance(entry, dict):
                schema_type = entry.get("@type")
                if isinstance(schema_type, str):
                    types.add(schema_type)
    return types


def public_url(relative: str) -> str:
    if relative == "index.html":
        return BASE_URL
    if relative.endswith("/index.html"):
        return BASE_URL + quote(relative[:-len("index.html")], safe="/-._~")
    return BASE_URL + quote(relative, safe="/-._~")


def parse_mapping(source: str, name: str) -> dict[str, str]:
    match = re.search(rf"const {name}\s*=\s*\{{(.*?)\n  \}};", source, re.DOTALL)
    if not match:
        fail(f"book navigation is missing its {name} route map")
    return dict(MAP_ENTRY.findall(match.group(1)))


def resolve_local_target(reference_path: str, page: Path, root: Path) -> Path:
    decoded = unquote(reference_path)
    if decoded.startswith("/"):
        if decoded == PROJECT_PREFIX:
            decoded = ""
        elif decoded.startswith(PROJECT_PREFIX + "/"):
            decoded = decoded[len(PROJECT_PREFIX) + 1:]
        else:
            fail(
                f"{page.relative_to(root)} uses root-relative path {reference_path!r}; "
                "GitHub project Pages requires relative paths or the /ylang/ prefix"
            )
        target = root / decoded
    else:
        target = page.parent / decoded

    resolved = target.resolve()
    try:
        resolved.relative_to(root)
    except ValueError:
        fail(f"{page.relative_to(root)} link escapes the published site: {reference_path}")
    if resolved.is_dir():
        resolved = resolved / "index.html"
    return resolved


def main() -> int:
    root_arg = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("site-dist")
    root = root_arg.resolve()
    if not root.is_dir():
        fail(f"site output directory does not exist: {root}")

    required = (
        "index.html",
        "blog/index.html",
        "blog/what-is-ylang/index.html",
        "blog/ownership-and-borrowing/index.html",
        "blog/native-compilation/index.html",
        "blog/blog.css",
        "blog/feed.xml",
        "ar/index.html",
        "docs.html",
        "docs-ar.html",
        "learn/index.html",
        "learn/ar/index.html",
        "learn/ar/start-here.html",
        "learn/ylanglings.html",
        "learn/process.html",
        "learn/ar/process.html",
        "learn/reference/PROCESS-MODULE.html",
        "ylang-mark.svg",
        "assets/ylang-mark.svg",
        "assets/favicon.svg",
        "assets/favicon-home.svg",
        "assets/site-theme.css",
        "robots.txt",
        "sitemap.xml",
        "learn/favicon.svg",
        "learn/ar/favicon.svg",
        "learn/theme/ylang-nav.js",
        "learn/ar/theme/ylang-nav.js",
        "learn/theme/ylang-book.css",
        "learn/ar/theme/ylang-book.css",
    )
    for relative in required:
        if not (root / relative).is_file():
            fail(f"required output is missing: {relative}")

    canonical_mark = (root / "ylang-mark.svg").read_bytes()
    for relative in (
        "assets/ylang-mark.svg",
        "assets/favicon.svg",
        "assets/favicon-home.svg",
        "learn/favicon.svg",
        "learn/ar/favicon.svg",
    ):
        if (root / relative).read_bytes() != canonical_mark:
            fail(f"favicon does not match the canonical YLang mark: {relative}")

    if (root / "progress" / "index.html").exists():
        fail("the retired YLang 3.0 progress page is still being published")

    html_pages = sorted(path for path in root.rglob("*.html") if path.is_file())
    if not html_pages:
        fail("no HTML pages were generated")
    parsed_pages: dict[Path, LinkParser] = {}
    for page in html_pages:
        try:
            content = page.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            fail(f"HTML is not UTF-8: {page.relative_to(root)}")
        parser = LinkParser()
        parser.feed(content)
        parsed_pages[page.resolve()] = parser

        relative = page.relative_to(root).as_posix()
        arabic = relative == "docs-ar.html" or relative == "ar/index.html" or relative.startswith("learn/ar/")
        expected_language, expected_direction = ("ar", "rtl") if arabic else ("en", "ltr")
        if parser.language != expected_language or parser.direction != expected_direction:
            fail(
                f"{relative} must declare lang={expected_language} "
                f"and dir={expected_direction}; got lang={parser.language!r}, dir={parser.direction!r}"
            )
        duplicates = sorted({value for value in parser.ids if parser.ids.count(value) > 1})
        if duplicates:
            fail(f"{relative} contains duplicate HTML IDs: {', '.join(duplicates)}")
        if not parser.favicons:
            fail(f"{relative} does not declare a favicon")
        for favicon in parser.favicons:
            parsed_icon = urlsplit(favicon)
            if parsed_icon.scheme or parsed_icon.netloc or not parsed_icon.path:
                fail(f"{relative} uses a non-local favicon: {favicon}")
            icon_path = resolve_local_target(parsed_icon.path, page, root)
            if not icon_path.is_file():
                fail(f"{relative} favicon file is missing: {favicon}")
            if icon_path.read_bytes() != canonical_mark:
                fail(f"{relative} uses a favicon that differs from the canonical YLang mark: {favicon}")

    homepage = (root / "index.html").read_text(encoding="utf-8")
    homepage_types = json_ld_types(homepage, "index.html")
    if "SoftwareApplication" not in homepage_types:
        fail("homepage JSON-LD must describe YLang as a SoftwareApplication")
    if "C17 backend" not in homepage or "GCC or Clang" not in homepage:
        fail("homepage metadata must describe the actual C17/GCC/Clang compilation model")

    blog_schema_pages = {
        "blog/index.html": "CollectionPage",
        "blog/what-is-ylang/index.html": "Article",
        "blog/ownership-and-borrowing/index.html": "Article",
        "blog/native-compilation/index.html": "Article",
    }
    for relative, expected_type in blog_schema_pages.items():
        source = (root / relative).read_text(encoding="utf-8")
        types = json_ld_types(source, relative)
        if expected_type not in types:
            fail(f"{relative} JSON-LD must include {expected_type}")
        if 'rel="canonical"' not in source or 'property="og:url"' not in source:
            fail(f"{relative} is missing canonical or Open Graph URL metadata")
        if 'name="twitter:card"' not in source:
            fail(f"{relative} is missing a Twitter summary card declaration")
    english_portal = (root / "docs.html").read_text(encoding="utf-8")
    arabic_portal = (root / "docs-ar.html").read_text(encoding="utf-8")
    if 'href="docs-ar.html"' not in english_portal:
        fail("English documentation portal does not link to the Arabic portal")
    if 'href="docs.html"' not in arabic_portal:
        fail("Arabic documentation portal does not link back to the English portal")
    if 'href="learn/ar/start-here.html"' not in arabic_portal:
        fail("Arabic documentation portal does not lead to the Arabic learning path")
    if 'href="ar/"' not in arabic_portal:
        fail("Arabic documentation portal does not link its Home navigation to the Arabic homepage")
    for page_name, source in (("docs.html", english_portal), ("docs-ar.html", arabic_portal)):
        for language in ('hreflang="en"', 'hreflang="ar"', 'hreflang="x-default"'):
            if language not in source:
                fail(f"{page_name} is missing its {language} alternate declaration")

    homepage_parser = parsed_pages[(root / "index.html").resolve()]
    homepage_scripts = [
        resolve_local_target(urlsplit(reference).path, root / "index.html", root)
        for reference in homepage_parser.references
        if urlsplit(reference).path.endswith(".js")
    ]
    if not homepage_scripts:
        fail("the built homepage does not reference its JavaScript application bundle")
    app_sources: list[str] = []
    for script_path in homepage_scripts:
        if not script_path.is_file():
            fail(f"homepage JavaScript bundle is missing: {script_path.relative_to(root)}")
        app_sources.append(script_path.read_text(encoding="utf-8"))
    app_bundle = "\n".join(app_sources)
    if "ar/" not in app_bundle:
        fail("homepage Arabic language selector does not link to the Arabic homepage")
    if "docs-ar.html" in app_bundle:
        fail("homepage Arabic language selector still routes to the documentation portal")
    if "learn/ar/index.html" in app_bundle:
        fail("homepage Arabic language selector still routes directly to the Arabic book index")
    for route in APP_ROUTES:
        if not (root / route).is_file():
            fail(f"homepage resource route has no generated page: {route}")
        if route not in app_bundle:
            fail(f"homepage resource route is missing from the production bundle: {route}")

    arabic_homepage_parser = parsed_pages[(root / "ar" / "index.html").resolve()]
    arabic_homepage_scripts = [
        resolve_local_target(urlsplit(reference).path, root / "ar" / "index.html", root)
        for reference in arabic_homepage_parser.references
        if urlsplit(reference).path.endswith(".js")
    ]
    if not arabic_homepage_scripts:
        fail("the built Arabic homepage does not reference its JavaScript application bundle")
    arabic_homepage_bundle = "\\n".join(
        script_path.read_text(encoding="utf-8")
        for script_path in arabic_homepage_scripts
        if script_path.is_file()
    )
    for reference in ("../docs-ar.html", "../learn/ar/start-here.html", "../index.html"):
        if reference not in arabic_homepage_bundle:
            fail(f"Arabic homepage bundle is missing a required navigation route: {reference}")
    for page_name, source in (("index.html", homepage), ("ar/index.html", (root / "ar" / "index.html").read_text(encoding="utf-8"))):
        for language in ('hreflang="en"', 'hreflang="ar"', 'hreflang="x-default"'):
            if language not in source:
                fail(f"{page_name} is missing its {language} homepage alternate declaration")

    check_book_print_assets(root)
    nav_source = (root / "learn" / "theme" / "ylang-nav.js").read_text(encoding="utf-8")
    if "const ARABIC_HOME_URL = HOME_URL + 'ar/';" not in nav_source:
        fail("Arabic book home link does not define the Arabic homepage")
    if "relativeBookPath().startsWith('ar/') ? ARABIC_HOME_URL : HOME_URL" not in nav_source:
        fail("Arabic book home link does not return to the Arabic homepage")
    ar_to_en = parse_mapping(nav_source, "AR_TO_EN")
    en_to_ar = parse_mapping(nav_source, "EN_TO_AR")
    for arabic_path, english_path in ar_to_en.items():
        if not (root / "learn" / "ar" / arabic_path).is_file():
            fail(f"Arabic-to-English switcher source page is missing: {arabic_path}")
        if not (root / "learn" / english_path).is_file():
            fail(f"Arabic-to-English switcher target page is missing: {english_path}")
        if arabic_path != "index.html" and en_to_ar.get(english_path) != arabic_path:
            fail(f"language switcher mapping does not round-trip: ar/{arabic_path} -> {english_path}")
    for english_path, arabic_path in en_to_ar.items():
        if not (root / "learn" / english_path).is_file():
            fail(f"English-to-Arabic switcher source page is missing: {english_path}")
        if not (root / "learn" / "ar" / arabic_path).is_file():
            fail(f"English-to-Arabic switcher target page is missing: {arabic_path}")

    if (root / "learn" / "ar" / "ylanglings.html").exists():
        fail("YLanglings must remain English-only and must not be copied into the Arabic book")
    english_book = (root / "learn" / "index.html").read_text(encoding="utf-8")
    arabic_book = (root / "learn" / "ar" / "index.html").read_text(encoding="utf-8")
    if "المسار العربي — تعلّم YLang" in english_book:
        fail("Arabic chapters leaked into the English book navigation")
    if "Part I — Start Here" in arabic_book:
        fail("English chapters leaked into the Arabic book navigation")
    book_css = (root / "learn" / "theme" / "ylang-book.css").read_text(encoding="utf-8")
    if "direction: rtl" not in book_css or ".ylang-ar #sidebar .chapter" not in book_css:
        fail("shared book stylesheet is missing RTL chapter-navigation rules")
    if "IBM Plex Sans Arabic" not in book_css:
        fail("Arabic book typography is missing the selected IBM Plex Sans Arabic font")
    if "padding-inline-start: 1.75rem" not in book_css or "margin-inline: 0" not in book_css:
        fail("Arabic book lists are missing direction-safe logical spacing rules")
    if "padding: 0;" not in book_css or "list-style-position: outside" not in book_css:
        fail("Arabic book list reset does not clear inherited physical padding")

    arabic_home_source = (Path(__file__).resolve().parents[1] / "website-app" / "src" / "ArabicHome.jsx").read_text(encoding="utf-8")
    if "function ScrollReveal" not in arabic_home_source or "prefers-reduced-motion" not in arabic_home_source:
        fail("Arabic homepage is missing scroll reveals or reduced-motion handling")
    if arabic_home_source.count("<ScrollReveal>") < 6:
        fail("Arabic homepage sections are not consistently wrapped for scroll reveals")

    docs_script = (root / "script.js").read_text(encoding="utf-8")
    if "setupScrollReveal" not in docs_script or "IntersectionObserver" not in docs_script:
        fail("English and Arabic documentation portals are missing scroll-reveal behavior")
    if ".docs-scroll-reveal" not in (root / "assets" / "site-theme.css").read_text(encoding="utf-8"):
        fail("shared documentation theme is missing scroll-reveal styles")

    book_script = (root / "learn" / "theme" / "ylang-nav.js").read_text(encoding="utf-8")
    if "setupBookScrollReveal" not in book_script or "IntersectionObserver" not in book_script:
        fail("English and Arabic book chapters are missing scroll-reveal behavior")
    if "ylang-scroll-ready" not in (root / "learn" / "theme" / "ylang-book.css").read_text(encoding="utf-8"):
        fail("shared book stylesheet is missing scroll-reveal styles")

    shared_theme_css = (root / "assets" / "site-theme.css").read_text(encoding="utf-8")
    required_rtl_list_rules = ('html[dir="rtl"] main ul', "padding-inline-start: 1.75rem", "unicode-bidi: isolate")
    if any(rule not in shared_theme_css for rule in required_rtl_list_rules):
        fail("shared theme is missing the cross-page RTL list baseline")

    docs_ar_css = (root / "docs-ar.css").read_text(encoding="utf-8")
    if 'html[dir="rtl"] main ul' not in docs_ar_css or "padding: 0;" not in docs_ar_css:
        fail("Arabic documentation portal is missing the physical-padding reset")

    rtl_language_menu = re.search(
        r'html\[dir="rtl"\]\s+\.nav-actions\s+\.language-switcher\s*>\s*\.language-menu\s*\{([^}]*)\}',
        docs_ar_css,
    )
    if rtl_language_menu is None:
        fail("Arabic documentation portal is missing its viewport-safe language-menu alignment")
    language_menu_rules = rtl_language_menu.group(1)
    if any(
        declaration not in language_menu_rules
        for declaration in (
            "inset-inline-start: 0;",
            "inset-inline-end: auto;",
            "left: 0;",
            "right: auto;",
        )
    ):
        fail("Arabic documentation language menu can still overflow beyond the left viewport edge")

    arabic_home_css_references = [
        reference for reference in arabic_homepage_parser.references
        if urlsplit(reference).path.endswith(".css")
    ]
    if not arabic_home_css_references:
        fail("Arabic homepage does not reference its generated CSS bundle")
    arabic_home_css_source = (Path(__file__).resolve().parents[1] / "website-app" / "src" / "arabic-home.css").read_text(encoding="utf-8")
    if "padding-inline-start: 1.75rem" not in arabic_home_css_source or "list-style-position: outside" not in arabic_home_css_source or "padding: 0;" not in arabic_home_css_source:
        fail("Arabic homepage source is missing the direction-aware list spacing rules")

    sitemap_root = ET.parse(root / "sitemap.xml").getroot()
    sitemap_urls = {
        item.text for item in sitemap_root.iter()
        if item.tag.endswith("}loc") and item.text
    }
    expected_urls = {
        public_url(page.relative_to(root).as_posix())
        for page in html_pages
        if page.name not in {"print.html", "404.html"} and "progress" not in page.relative_to(root).parts
    }
    missing_urls = sorted(expected_urls - sitemap_urls)
    extra_urls = sorted(sitemap_urls - expected_urls)
    if missing_urls:
        fail("sitemap is missing published pages: " + ", ".join(missing_urls[:10]))
    if extra_urls:
        fail("sitemap contains non-published pages: " + ", ".join(extra_urls[:10]))
    if any("/progress/" in url for url in sitemap_urls):
        fail("the retired progress page appears in the sitemap")
    if any(url.endswith("/404.html") for url in sitemap_urls):
        fail("generated 404 pages must not be indexed in the sitemap")
    robots = (root / "robots.txt").read_text(encoding="utf-8")
    if "Sitemap: " + BASE_URL + "sitemap.xml" not in robots:
        fail("robots.txt does not advertise the generated sitemap")

    broken: list[str] = []
    for page in html_pages:
        parser = parsed_pages[page.resolve()]
        for reference in parser.references:
            parsed = urlsplit(reference)
            if parsed.scheme or parsed.netloc:
                continue
            target = page if not parsed.path else resolve_local_target(parsed.path, page, root)
            if not target.is_file():
                broken.append(f"{page.relative_to(root)} -> {reference}")
                if len(broken) >= 50:
                    break
                continue
            if parsed.fragment and target.suffix.lower() == ".html":
                target_parser = parsed_pages.get(target.resolve())
                if target_parser is None:
                    target_parser = LinkParser()
                    target_parser.feed(target.read_text(encoding="utf-8"))
                    parsed_pages[target.resolve()] = target_parser
                fragment = unquote(parsed.fragment)
                if fragment not in target_parser.ids:
                    broken.append(
                        f"{page.relative_to(root)} -> missing #{fragment} in {target.relative_to(root)}"
                    )
                    if len(broken) >= 50:
                        break
        if len(broken) >= 50:
            break
    if broken:
        fail("broken local HTML links or fragments detected:\n  " + "\n  ".join(broken))

    css_broken: list[str] = []
    for css_path in root.rglob("*.css"):
        source = css_path.read_text(encoding="utf-8")
        for match in CSS_URL.finditer(source):
            value = match.group(2).strip()
            parsed = urlsplit(value)
            if parsed.scheme or parsed.netloc or not parsed.path:
                continue
            target = resolve_local_target(parsed.path, css_path, root)
            if not target.is_file():
                css_broken.append(f"{css_path.relative_to(root)} -> {value}")
                if len(css_broken) >= 30:
                    break
        if len(css_broken) >= 30:
            break
    if css_broken:
        fail("broken local CSS resources detected:\n  " + "\n  ".join(css_broken))

    print(
        "Website integrity passed: bilingual builds, language routes, switcher mappings, "
        "RTL/LTR, favicons, sitemap, local HTML/CSS assets, and fragments."
    )
    return 0


# Print regression: viewport reveal must never hide unvisited book content.
def check_book_print_assets(root: Path) -> None:
    css = (root / "learn/theme/ylang-book.css").read_text(encoding="utf-8")
    js = (root / "learn/theme/ylang-nav.js").read_text(encoding="utf-8")
    if "@media print" not in css or "opacity: 1 !important" not in css or "transform: none !important" not in css:
        fail("book print CSS must force all scroll-reveal content visible")
    if "beforeprint" not in js or "print\\.html" not in js:
        fail("book print script must bypass scroll reveal for print")

if __name__ == "__main__":
    raise SystemExit(main())
