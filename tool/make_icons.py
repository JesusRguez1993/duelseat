"""Genera los iconos de DuelsEat ("Palillos al ataque") a partir del SVG fuente.

Uso: python3 tool/make_icons.py   (requiere: pip install cairosvg)
"""
import pathlib
import cairosvg

ROOT = pathlib.Path(__file__).resolve().parent.parent
MINT = "#6FD6B8"

# Dibujo sobre lienzo 200x200 (sin fondo).
ART = """
<ellipse cx="100" cy="168" rx="76" ry="7" fill="#45B596"/>
<line x1="54" y1="100" x2="140" y2="34" stroke="#2A1533" stroke-width="7" stroke-linecap="round"/>
<line x1="146" y1="100" x2="60" y2="34" stroke="#2A1533" stroke-width="7" stroke-linecap="round"/>
<circle cx="34" cy="78" r="12" fill="#FFF1EA"/>
<rect x="22" y="70" width="24" height="5" rx="2.5" fill="#5B2A6E"/>
<rect x="21" y="92" width="26" height="46" rx="12" fill="#FFB08A"/>
<path d="M42 102 L56 98" stroke="#FFB08A" stroke-width="8" stroke-linecap="round"/>
<path d="M28 136 L24 166 M40 136 L46 166" stroke="#2A1533" stroke-width="7" stroke-linecap="round"/>
<circle cx="166" cy="78" r="12" fill="#FFF1EA"/>
<rect x="154" y="70" width="24" height="5" rx="2.5" fill="#FFB08A"/>
<rect x="153" y="92" width="26" height="46" rx="12" fill="#5B2A6E"/>
<path d="M158 102 L144 98" stroke="#5B2A6E" stroke-width="8" stroke-linecap="round"/>
<path d="M172 136 L176 166 M160 136 L154 166" stroke="#2A1533" stroke-width="7" stroke-linecap="round"/>
<ellipse cx="100" cy="132" rx="44" ry="8" fill="#FFF1EA"/>
<path d="M62 131 C68 125 74 137 80 131 C86 125 92 137 98 131 C104 125 110 137 116 131 C122 125 128 137 134 131" fill="none" stroke="#FFB08A" stroke-width="3.5" stroke-linecap="round"/>
<circle cx="118" cy="128" r="6.5" fill="#FFFFFF"/>
<circle cx="118" cy="128" r="3.2" fill="#FFB08A"/>
<path d="M56 132 H144 C144 152 125 166 100 166 C75 166 56 152 56 132 Z" fill="#5B2A6E"/>
<path d="M56 132 H144 C144 136 143.5 139 143 141 H57 C56.5 139 56 136 56 132 Z" fill="#2A1533"/>
"""


def svg(background: str, scale: float = 1.0) -> str:
    """background: 'rounded' | 'square' | 'none'. scale<1 deja margen (zona segura)."""
    bg = {
        "rounded": f'<rect width="200" height="200" rx="46" fill="{MINT}"/>',
        "square": f'<rect width="200" height="200" fill="{MINT}"/>',
        "none": "",
    }[background]
    off = 100 * (1 - scale)
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200">'
        f'{bg}<g transform="translate({off} {off}) scale({scale})">{ART}</g></svg>'
    )


def png(source: str, path: pathlib.Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    cairosvg.svg2png(bytestring=source.encode(), write_to=str(path),
                     output_width=size, output_height=size)
    print("  ", path.relative_to(ROOT), size)


def main() -> None:
    brand = ROOT / "assets" / "brand"
    brand.mkdir(parents=True, exist_ok=True)
    (brand / "icon.svg").write_text(svg("rounded"))
    (brand / "icon_square.svg").write_text(svg("square"))
    (brand / "icon_foreground.svg").write_text(svg("none", 0.62))

    # Dentro de la app (login, cabeceras).
    png(svg("rounded"), brand / "logo.png", 512)
    # Para generar los iconos nativos de Android/iOS más adelante.
    png(svg("square"), brand / "icon_square_1024.png", 1024)
    png(svg("none", 0.62), brand / "icon_foreground_1024.png", 1024)

    # Web / PWA.
    web = ROOT / "web"
    png(svg("rounded"), web / "favicon.png", 64)
    png(svg("rounded"), web / "icons" / "Icon-192.png", 192)
    png(svg("rounded"), web / "icons" / "Icon-512.png", 512)
    png(svg("square", 0.8), web / "icons" / "Icon-maskable-192.png", 192)
    png(svg("square", 0.8), web / "icons" / "Icon-maskable-512.png", 512)
    png(svg("square"), web / "icons" / "apple-touch-icon.png", 180)


if __name__ == "__main__":
    main()
