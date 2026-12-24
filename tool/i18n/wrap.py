"""Envuelve los textos de pantalla en tr() / trf() y quita los `const` que lo impiden.

Uso: python3 tool/i18n/wrap.py lib/screens lib/widgets
Escribe tool/i18n/keys.json con todos los textos encontrados (para el diccionario).
Solo toca literales en contextos claros de interfaz (Text(...), labelText:, title:, …).
Los que no entiende (interpolaciones con comillas dentro) se quedan en español.
"""
import json
import os
import re
import sys

LIBERAL = '--liberal' in sys.argv
if LIBERAL:
    sys.argv.remove('--liberal')

LABELS = {'labelText', 'hintText', 'helperText', 'title', 'message', 'confirm', 'cancel', 'tooltip',
          'text', 'subtitle', 'semanticLabel', 'label', 'emptyText', 'help', 'content', 'body',
          'placeholder', 'errorText', 'counterText', 'prefixText', 'suffixText', 'submitLabel'}
FUNCS = {'Text', 'SectionTitle', 'showSnack', 'Tooltip', 'SelectableText', 'Tab', 'TextSpan'}


def scan_strings(src):
    """Devuelve (inicio, fin, contenido, entre_comillas) de cada literal simple, sin comentarios."""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            i = src.find('\n', i)
            i = n if i < 0 else i
            continue
        if src.startswith('/*', i):
            j = src.find('*/', i + 2)
            i = n if j < 0 else j + 2
            continue
        if c in '\'"':
            raw = i > 0 and src[i - 1] == 'r' and (i < 2 or not (src[i - 2].isalnum() or src[i - 2] == '_'))
            if src.startswith(c * 3, i):  # triple: saltar
                j = src.find(c * 3, i + 3)
                i = n if j < 0 else j + 3
                continue
            j, depth = i + 1, 0
            while j < n:
                if src[j] == '\\' and not raw:
                    j += 2
                    continue
                if not raw and src.startswith('${', j):
                    # saltar la interpolación (puede tener comillas dentro)
                    k, d = j + 2, 1
                    while k < n and d:
                        if src[k] == '{':
                            d += 1
                        elif src[k] == '}':
                            d -= 1
                        k += 1
                    j = k
                    continue
                if src[j] == c or src[j] == '\n':
                    break
                j += 1
            if not raw:
                out.append((i, j + 1, src[i + 1:j], c))
            i = j + 1
            continue
        i += 1
    return out


def context(src, start):
    """(etiqueta del argumento, nombre de la función) del literal en start."""
    depth, k = 0, start - 1
    arg_start = None
    while k >= 0:
        ch = src[k]
        if ch in ')]}':
            depth += 1
        elif ch in '([{':
            if depth == 0:
                opener = ch
                break
            depth -= 1
        elif ch == ',' and depth == 0 and arg_start is None:
            arg_start = k + 1
        elif ch == ';' and depth == 0:
            return None, None
        k -= 1
    else:
        return None, None
    if opener != '(':
        return None, None
    seg = src[(arg_start if arg_start is not None else k + 1):start]
    m = re.match(r'\s*([A-Za-z_]\w*)\s*:(?!:)', seg)
    label = m.group(1) if m else None
    fm = re.search(r'([A-Za-z_][\w.]*)\s*(<[^()]*>)?\s*$', src[max(0, k - 80):k])
    func = fm.group(1).split('.')[-1] if fm else None
    # Solo vale si lo que hay antes del literal en el argumento es "etiqueta:" y/o una condición ternaria.
    rest = seg[m.end():] if m else seg
    if re.search(r'[\'"]', rest.replace("'", '"')) and not re.search(r'[?:]\s*$', rest):
        pass
    return label, func


def is_ui(text):
    t = re.sub(r'\$\{[^}]*\}|\$\w+', '', text)
    if not re.search(r'[A-Za-zÁÉÍÓÚáéíóúñÑ¿¡]', t):
        return False
    if re.match(r'^(https?:|package:|dart:|assets/|[a-z_]+:[\w-]+$)', text):
        return False
    if re.fullmatch(r'[a-z0-9_.-]+', t):  # ids y claves
        return False
    return True


def to_template(text):
    """'Hola ${a.b}, tienes $n' -> ('Hola {0}, tienes {1}', ['a.b', 'n']) o None si es complejo."""
    args, out, i = [], [], 0
    while i < len(text):
        if text.startswith('${', i):
            k, d = i + 2, 1
            while k < len(text) and d:
                d += {'{': 1, '}': -1}.get(text[k], 0)
                k += 1
            expr = text[i + 2:k - 1]
            if re.search(r'[\'"]', expr):
                return None
            out.append('{%d}' % len(args))
            args.append(expr)
            i = k
            continue
        if text[i] == '$' and i + 1 < len(text) and (text[i + 1].isalpha() or text[i + 1] == '_'):
            m = re.match(r'[A-Za-z_]\w*', text[i + 1:])
            out.append('{%d}' % len(args))
            args.append(m.group(0))
            i += 1 + len(m.group(0))
            continue
        out.append(text[i])
        i += 1
    return ''.join(out), args


def dart_unescape(s):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), s)


def const_spans(src):
    """Posiciones de 'const' de expresión con el final de su expresión."""
    res = []
    for m in re.finditer(r'\bconst\b\s*', src):
        p = m.end()
        before = src[max(0, m.start() - 8):m.start()]
        mm = re.match(r'(<[^;()]*?>\s*)?([\[{(])', src[p:])
        if mm:
            open_at = p + mm.end() - 1
        else:
            mm = re.match(r'([A-Za-z_][\w.]*)\s*(<[^;()]*?>)?\s*(\()', src[p:])
            if not mm:
                continue
            open_at = p + mm.start(3)
            if 'static' in before:
                continue
        close = match_bracket(src, open_at)
        if close:
            res.append((m.start(), m.end(), close))
    return res


def match_bracket(src, i):
    pairs = {'(': ')', '[': ']', '{': '}'}
    stack = [pairs[src[i]]]
    strings = {s for s, _, _, _ in scan_strings(src[i:i + 20000])}
    j = i + 1
    lits = scan_strings(src[i + 1:i + 20000])
    skip = {i + 1 + a: i + 1 + b for a, b, _, _ in lits}
    while j < len(src) and stack:
        if j in skip:
            j = skip[j]
            continue
        ch = src[j]
        if ch in pairs:
            stack.append(pairs[ch])
        elif ch in ')]}':
            if stack and ch == stack[-1]:
                stack.pop()
        j += 1
    return j if not stack else None


def strip_consts(src):
    # De dentro afuera: quitar todos los const cuyo cuerpo tenga tr( en una pasada (de atrás adelante).
    for _ in range(50):
        spans = [(s, e, c) for s, e, c in const_spans(src) if re.search(r'\btrf?\(', src[e:c])]
        if not spans:
            return src
        for s, e, _ in sorted(spans, reverse=True):
            src = src[:s] + src[e:]
    return src


def process(path, keys):
    src = open(path, encoding='utf-8').read()
    lits = scan_strings(src)
    edits = []
    idx = 0
    while idx < len(lits):
        a, b, text, q = lits[idx]
        # Unir literales adyacentes ('a' 'b')
        group = [lits[idx]]
        while idx + 1 < len(lits) and re.fullmatch(r'\s*', src[group[-1][1]:lits[idx + 1][0]]):
            group.append(lits[idx + 1])
            idx += 1
        idx += 1
        full = ''.join(g[2] for g in group)
        if not is_ui(full):
            continue
        label, func = context(src, a)
        prev = src[max(0, a - 6):a]
        if prev.rstrip().endswith(('tr(', 'trf(')):
            continue
        ok = (label in LABELS) or (label is None and func in FUNCS)
        if LIBERAL and not ok:
            # Segunda pasada: cualquier texto de pantalla dentro de una llamada, salvo usos técnicos.
            line = src[src.rfind('\n', 0, a) + 1:src.find('\n', a)]
            tech = re.search(r'Metrics\.|Ev\.|==|!=|case |switch|\.collection\(|\.doc\(|\.where\(|ValueKey|RegExp|Uri|launch|localGet|localSet|debugPrint|print\(|throw |assert|\.contains\(|startsWith|endsWith|split\(|replaceAll|jsonDecode|Notify\.send', line)
            ok = not tech and func not in (None, 'Icon', 'ValueKey', 'Key', 'RegExp', 'parse', 'tryParse')
        if func in ('Icon', 'ValueKey', 'Key', 'RegExp', 'parse', 'tryParse', 'log', 'pickPlace', 'launchUrl', 'Uri') :
            ok = False
        if not ok:
            continue
        gs, ge = group[0][0], group[-1][1]
        if '$' in full.replace('\\$', ''):
            t = to_template(full)
            if t is None:
                continue
            tpl, args = t
            new = "trf(%s, [%s])" % (q + tpl.replace(q, '\\' + q) + q, ', '.join(args))
            keys.add(dart_unescape(tpl))
        else:
            new = 'tr(%s)' % src[gs:ge]
            keys.add(dart_unescape(full))
        edits.append((gs, ge, new))
    if not edits:
        return False
    for s, e, new in sorted(edits, reverse=True):
        src = src[:s] + new + src[e:]
    # Quitar const que contengan tr( (varias pasadas: anidados)
    src = strip_consts(src)
    rel = os.path.relpath('lib/l10n/i18n.dart', os.path.dirname(path)).replace(os.sep, '/')
    imp = f"import '{rel}';\n"
    if imp not in src:
        last = list(re.finditer(r"^import [^\n]+;\n", src, re.M))
        pos = last[-1].end() if last else 0
        src = src[:pos] + imp + src[pos:]
    open(path, 'w', encoding='utf-8').write(src)
    return True


if __name__ == '__main__' and sys.argv[1:2] == ['--consts']:
    for root in sys.argv[2:]:
        for dp, _, fs in os.walk(root):
            for f in fs:
                if f.endswith('.dart'):
                    p = os.path.join(dp, f)
                    s0 = open(p, encoding='utf-8').read()
                    s1 = strip_consts(s0)
                    if s1 != s0:
                        open(p, 'w', encoding='utf-8').write(s1)
    sys.exit(0)

if __name__ == '__main__':
    keys = set()
    n = 0
    for root in sys.argv[1:]:
        for dp, _, fs in os.walk(root):
            for f in fs:
                if f.endswith('.dart') and process(os.path.join(dp, f), keys):
                    n += 1
    old = set(json.load(open('tool/i18n/keys.json'))) if os.path.exists('tool/i18n/keys.json') else set()
    json.dump(sorted(keys | old), open('tool/i18n/keys.json', 'w'), ensure_ascii=False, indent=0)
    print(f'{n} ficheros, {len(keys)} textos')
