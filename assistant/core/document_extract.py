"""Extractores locales. Los documentos solo se interpretan como datos."""
import csv
import io
import json
import os
import re
import shutil
import stat
import sys
import time
import subprocess
import tempfile
import tomllib
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

MIB = 1024 * 1024
MAX_EXPANDED = 48 * MIB
MAX_TEXT = 4 * MIB
MAX_PAGES = 500
OFFICE = {'docx', 'xlsx', 'pptx', 'odt', 'ods', 'odp'}
TEXT = set('txt md markdown rtf csv tsv json xml yaml yml toml ini log conf cfg config env properties '
           'desktop service socket timer rules list rc py pyw js jsx ts tsx mjs cjs html htm css scss less '
           'c h cpp cc cxx hpp cs java kt kts go rs rb php swift lua sh bash zsh fish ps1 bat cmd '
           'sql r dart vue svelte scala pl pm make cmake gradle diff patch tex rst nix hs lisp el vim '
           'dockerfile makefile justfile gitignore editorconfig gitattributes'.split())
ODF = {'odt': 'text', 'ods': 'spreadsheet', 'odp': 'presentation'}


def extension(name):
    name = Path(name.lower()).name
    return Path(name).suffix.lstrip('.') or name.lstrip('.')


def local(tag):
    return tag.rsplit('}', 1)[-1]


def attr(node, key, default=''):
    return next((v for k, v in node.attrib.items() if local(k) == key), default)


def elements(node, key):
    return (e for e in node.iter() if local(e.tag) == key)


def xml(data):
    value = decode(data)
    if re.search(r'<!\s*(DOCTYPE|ENTITY)\b', value, re.I):
        raise ValueError('XML con DTD o entidades no permitido')
    return ET.fromstring(value)


def decode(data):
    enc = 'utf-16' if data.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig'
    try:
        value = data.decode(enc)
    except UnicodeDecodeError:
        value = data.decode('cp1252')
    if re.search(r'[\x00-\x08\x0b\x0e-\x1a\x1c-\x1f\x7f-\x9f]', value):
        raise ValueError('Contenido binario o codificación no compatible')
    return value


def zip_reader(z):
    entries = z.infolist()
    names = {i.filename for i in entries}
    if len(entries) > 4096 or len(entries) != len(names) or sum(i.file_size for i in entries) > MAX_EXPANDED:
        raise ValueError('Paquete fuera de los límites de descompresión')
    for i in entries:
        if i.flag_bits & 1:
            raise ValueError('Documento protegido por contraseña')
        if ('\\' in i.filename or i.filename.startswith('/') or '..' in i.filename.split('/')
                or i.file_size > 16 * MIB or i.file_size > 400 * max(i.compress_size, 1)
                or stat.S_ISLNK(i.external_attr >> 16)
                or i.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)):
            raise ValueError('Entrada comprimida fuera de los límites')
        if re.search(r'vbaproject|(?:^|/)(?:macros|basic|scripts)/', i.filename, re.I):
            raise ValueError('Documento con macros o scripts incrustados')
    if z.testzip() is not None:
        raise ValueError('Paquete dañado')

    def read(name):
        with z.open(name) as part:
            return xml(part.read(16 * MIB + 1))

    return names, read


def paragraphs(node, key='p'):
    for p in elements(node, key):
        text = ''.join(e.text or '' for e in elements(p, 't')) if next(elements(p, 't'), None) is not None else ''.join(p.itertext())
        if text.strip():
            yield text


def workbook(read, names):
    shared = [''.join(paragraphs(si, 'si')) for si in elements(read('xl/sharedStrings.xml'), 'si')] \
        if 'xl/sharedStrings.xml' in names else []
    rel = {a.get('Id'): a.get('Target', '') for a in read('xl/_rels/workbook.xml.rels')
           if a.get('TargetMode') != 'External'}
    for i, sheet in enumerate(elements(read('xl/workbook.xml'), 'sheet'), 1):
        target = rel.get(attr(sheet, 'id'), '')
        target = target.lstrip('/') if target.startswith('/') else 'xl/' + target
        if not re.fullmatch(r'xl/worksheets/[^/]+\.xml', target):
            raise ValueError('Hoja XLSX sin una referencia local válida')
        label = f'Hoja {i} ({sheet.get("name", "")})'
        yield label, 'Inicio de hoja'
        for j, row in enumerate(elements(read(target), 'row'), 1):
            cells = []
            for c in elements(row, 'c'):
                value = next((v.text or '' for v in elements(c, 'v')), '')
                formula = next((v.text or '' for v in elements(c, 'f')), '')
                if c.get('t') == 's':
                    index = int(value)
                    if not 0 <= index < len(shared):
                        raise ValueError('Índice de celda inválido')
                    value = shared[index]
                elif c.get('t') == 'inlineStr':
                    value = ''.join(t.text or '' for t in elements(c, 't'))
                if value or formula:
                    cells.append(f'{c.get("r", "")}={value}' + (f' [fórmula: {formula}]' if formula else ''))
            if cells:
                yield f'{label}, fila {row.get("r", j)}', ' | '.join(cells)


def presentations(read):
    main = read('ppt/presentation.xml')
    rel = {a.get('Id'): a.get('Target', '') for a in read('ppt/_rels/presentation.xml.rels')
           if a.get('TargetMode') != 'External'}
    for i, slide in enumerate(elements(main, 'sldId'), 1):
        rid = next((v for k, v in slide.attrib.items() if k.endswith('}id')), '')
        target = rel.get(rid, '')
        target = target.lstrip('/') if target.startswith('/') else 'ppt/' + target
        if not re.fullmatch(r'ppt/slides/[^/]+\.xml', target):
            raise ValueError('Diapositiva sin referencia local válida')
        yield f'Diapositiva {i}', '\n'.join(paragraphs(read(target))) or '(sin texto)'


def office(data, fmt, info):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        names, read = zip_reader(z)
        if any(re.search(r'(?:^|/)(?:media|pictures|embeddings|charts|notesslides)/', n, re.I) for n in names):
            info['warnings'].append('Puede haber gráficos, imágenes, notas u objetos incrustados sin extraer')
        if fmt in ODF:
            mime = z.read('mimetype')
            if mime != ('application/vnd.oasis.opendocument.' + ODF[fmt]).encode():
                raise ValueError('El formato ODF no coincide con la extensión')
            if next(elements(read('META-INF/manifest.xml'), 'encryption-data'), None) is not None:
                raise ValueError('Documento protegido por contraseña')
            root = read('content.xml')
            body = next(elements(root, 'body'))
            content = next(iter(body))
            if local(content.tag) != ODF[fmt]:
                raise ValueError('Contenido ODF inválido')
            if fmt == 'odt':
                for i, p in enumerate((n for n in content.iter() if local(n.tag) in ('p', 'h')), 1):
                    yield f'Párrafo {i}', ''.join(p.itertext())
            elif fmt == 'odp':
                slides = list(elements(content, 'page'))
                info.update(units=len(slides), unit='diapositivas')
                for i, slide in enumerate(slides, 1):
                    yield f'Diapositiva {i}', '\n'.join(paragraphs(slide)) or '(sin texto)'
            else:
                sheets = [n for n in content if local(n.tag) == 'table']
                info.update(units=len(sheets), unit='hojas')
                for i, sheet in enumerate(sheets, 1):
                    label = f'Hoja {i} ({attr(sheet, "name")})'
                    yield label, 'Inicio de hoja'
                    row_number = 1
                    for row in elements(sheet, 'table-row'):
                        repeat = int(attr(row, 'number-rows-repeated', '1'))
                        col = 1
                        cells = []
                        for c in row:
                            if local(c.tag) not in ('table-cell', 'covered-table-cell'):
                                continue
                            width = int(attr(c, 'number-columns-repeated', '1'))
                            value = ' '.join(paragraphs(c)) or attr(c, 'value') or attr(c, 'date-value')
                            formula = attr(c, 'formula')
                            if value or formula:
                                cells.append(f'C{col}' + (f'–C{col + width - 1}' if width > 1 else '') +
                                             f'={value}' + (f' [fórmula: {formula}]' if formula else ''))
                            col += width
                        if cells:
                            end = f'–{row_number + repeat - 1}' if repeat > 1 else ''
                            yield f'{label}, fila {row_number}{end}', ' | '.join(cells)
                        row_number += repeat
            return
        expected = {'docx': ('word/document.xml', 'wordprocessingml.document.main'),
                    'xlsx': ('xl/workbook.xml', 'spreadsheetml.sheet.main'),
                    'pptx': ('ppt/presentation.xml', 'presentationml.presentation.main')}
        part, mime = expected[fmt]
        if not any(n.get('PartName') == '/' + part and
                   n.get('ContentType') == f'application/vnd.openxmlformats-officedocument.{mime}+xml'
                   for n in read('[Content_Types].xml')):
            raise ValueError('El formato Office no coincide con la extensión')
        if fmt == 'docx':
            main = read(part)
            for i, p in enumerate(elements(main, 'p'), 1):
                text = ''.join(t.text or '' for t in elements(p, 't'))
                style = next(elements(p, 'pStyle'), None)
                label = f'Párrafo {i}'
                if style is not None:
                    label += ' · ' + attr(style, 'val')[:75]
                if text.strip():
                    yield label, text
            extra = [n for n in sorted(names) if re.fullmatch(r'word/(?:header\d+|footer\d+|footnotes|endnotes)\.xml', n)]
            for name in extra:
                for i, p in enumerate(paragraphs(read(name)), 1):
                    yield f'{Path(name).stem}, párrafo {i}', p
        elif fmt == 'xlsx':
            info.update(units=sum(1 for _ in elements(read(part), 'sheet')), unit='hojas')
            yield from workbook(read, names)
        else:
            info.update(units=sum(1 for _ in elements(read(part), 'sldId')), unit='diapositivas')
            yield from presentations(read)


def run(args, folder, limit=MAX_TEXT, timeout=12):
    # Límite aplicado antes de ejecutar Poppler o Tesseract, sin shell ni acceso al archivo original.
    if not shutil.which('prlimit') or not shutil.which(args[0]):
        raise ValueError(f'No está disponible el extractor local {args[0]} (o prlimit)')
    with tempfile.TemporaryFile(dir=folder) as output:
        proc = subprocess.run(['prlimit', '--as=402653184', f'--fsize={max(limit, 8 * MIB)}',
                               '--cpu=12', '--', *args], cwd=folder, stdout=output,
                              stderr=subprocess.DEVNULL, timeout=timeout, check=False,
                              env={**os.environ, 'LC_ALL': 'C', 'OMP_THREAD_LIMIT': '1'})
        output.seek(0)
        return proc.returncode, output.read(limit + 1)


def page_has_marks(folder, number):
    rc, bitmap = run(['pdftoppm', '-gray', '-scale-to', '400', '-singlefile',
                      '-f', str(number), '-l', str(number), 'input.pdf'], folder, 170000, timeout=4)
    header = re.match(rb'P5\s+(\d+)\s+(\d+)\s+255\n', bitmap)
    if rc or not header:
        return None
    pixels = bitmap[header.end():]
    if not pixels or len(pixels) != int(header[1]) * int(header[2]):
        return None
    # Solo clasificamos como vacía una superficie clara uniforme. Las páginas ruidosas quedan como candidatas a OCR.
    return min(pixels) < 250 or min(pixels) != max(pixels)


def summarize_pages(numbers):
    ranges = []
    for number in numbers:
        if ranges and ranges[-1][1] == number - 1:
            ranges[-1][1] = number
        else:
            ranges.append([number, number])
    return ', '.join(str(a) if a == b else f'{a}–{b}' for a, b in ranges)


def pdf(data, info):
    if not data.startswith(b'%PDF-'):
        raise ValueError('Firma PDF inválida')
    with tempfile.TemporaryDirectory(prefix='rory-doc-') as folder:
        Path(folder, 'input.pdf').write_bytes(data)
        code, header = run(['pdfinfo', 'input.pdf'], folder, 65536)
        if re.search(rb'^Encrypted:\s+yes', header, re.M):
            raise ValueError('PDF protegido por contraseña o permisos')
        pages = re.search(rb'^Pages:\s+(\d+)', header, re.M)
        if code or not pages:
            raise ValueError('PDF dañado o protegido por contraseña')
        count = int(pages[1])
        info.update(units=count, unit='páginas', pdf_revision=2)
        status = info['pdf_pages'] = {}
        started = time.monotonic()
        langs = []
        if shutil.which('tesseract'):
            _, languages = run(['tesseract', '--list-langs'], folder, 65536)
            langs = [x for x in ('spa', 'eng') if x.encode() in languages.splitlines()]
        info['ocr_languages'] = langs
        attempts = 0
        for first in range(1, min(count, MAX_PAGES) + 1, 20):
            if time.monotonic() - started > 26:
                break
            last = min(first + 19, count, MAX_PAGES)
            code, output = run(['pdftotext', '-layout', '-f', str(first), '-l', str(last),
                                'input.pdf', '-'], folder)
            values = output.decode('utf-8', 'replace').split('\f')
            if code or len(output) > MAX_TEXT or len(values) != last - first + 2:
                break
            for number, value in enumerate(values[:-1], first):
                if time.monotonic() - started > 26:
                    break
                label = f'Página {number}'
                if value.strip():
                    status[number] = 'texto'
                    yield label, value.strip()
                    continue
                marks = None
                if shutil.which('pdftoppm'):
                    try:
                        marks = page_has_marks(folder, number)
                    except subprocess.TimeoutExpired:
                        pass
                if marks is None:
                    status[number] = 'sin verificar'
                    continue
                if not marks:
                    status[number] = 'en blanco'
                    continue
                status[number] = 'OCR pendiente' if not langs else 'OCR sin resultado'
                if not langs or attempts >= 12 or time.monotonic() - started > 22:
                    continue
                attempts += 1
                try:
                    rc, _ = run(['pdftoppm', '-scale-to', '1800', '-png', '-singlefile',
                                 '-f', str(number), '-l', str(number), 'input.pdf', 'page'], folder, timeout=5)
                    if not rc:
                        rc, result = run(['tesseract', 'page.png', 'stdout', '-l', '+'.join(langs)], folder, timeout=6)
                        if not rc and len(result) <= MAX_TEXT:
                            value = result.decode('utf-8', 'replace').strip()
                except subprocess.TimeoutExpired:
                    pass
                if value:
                    status[number] = 'OCR'
                    yield label + ' (OCR)', value


def describe_pdf(info):
    status = info.get('pdf_pages')
    if status is None:
        return
    labels = {'OCR pendiente': 'Páginas con marcas sin capa de texto (faltan datos OCR spa/eng)',
              'OCR sin resultado': 'Páginas con marcas sin texto reconocido por OCR o fuera de su límite',
              'sin verificar': 'Páginas cuya imagen no pudo verificarse',
              'texto parcial': 'Páginas con texto extraído parcialmente'}
    for state, label in labels.items():
        pages = [number for number, value in status.items() if value == state]
        if pages:
            info['warnings'].append(f'{label}: {summarize_pages(pages)}')
    last = max(status, default=0)
    if last < info['units']:
        info['warnings'].append(f'Páginas sin procesar por límites o fallo del extractor: {last + 1}–{info["units"]}')
    if 'OCR' in status.values():
        info['warnings'].append('El OCR puede contener errores de transcripción')


def rtf(value):
    if not re.match(r'^\{\\rtf[1-9]', value):
        raise ValueError('Firma RTF inválida')
    ignored = {'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'object', 'objdata', 'fldinst', 'filetbl',
               'header', 'footer', 'listtable', 'listoverridetable', 'generator', '*'}
    stack = []
    hidden, uc, skip = False, 1, 0
    out = []
    token = re.compile(r"\\(?:'([0-9a-fA-F]{2})|([a-zA-Z]+)(-?\d{1,9})? ?|([^\r\n]))|([{}])|([^\\{}\r\n])")
    for m in token.finditer(value):
        hexbyte, word, number, symbol, brace, char = m.groups()
        if brace == '{':
            stack.append((hidden, uc))
            if len(stack) > 256:
                raise ValueError('RTF demasiado anidado')
        elif brace == '}':
            if not stack:
                raise ValueError('Grupos RTF inválidos')
            hidden, uc = stack.pop()
            skip = 0
        elif word == 'bin':
            raise ValueError('RTF con datos binarios incrustados')
        elif word in ignored or symbol == '*':
            hidden = True
        elif hidden:
            continue
        elif word == 'uc' and number:
            uc = max(0, min(10, int(number)))
        elif word == 'u' and number:
            out.append(chr(int(number) & 65535))
            skip = uc
        elif word in ('par', 'line', 'tab', 'cell', 'row'):
            out.append('\t' if word in ('tab', 'cell') else '\n')
        elif char or hexbyte or symbol in ('{', '}', '\\', '~'):
            if skip:
                skip -= 1
            else:
                out.append(char or (bytes.fromhex(hexbyte).decode('cp1252', 'replace') if hexbyte
                                    else (' ' if symbol == '~' else symbol)))
    if stack:
        raise ValueError('RTF incompleto')
    return ''.join(out).encode('utf-16', 'surrogatepass').decode('utf-16', 'replace')


def text_units(data, fmt):
    value = decode(data)
    if fmt == 'rtf':
        value = rtf(value)
    elif fmt == 'json':
        json.loads(value)
    elif fmt == 'xml':
        xml(data)
    elif fmt == 'toml':
        tomllib.loads(value)
    elif fmt in ('csv', 'tsv'):
        delimiter = '\t' if fmt == 'tsv' else ','
        if fmt == 'csv':
            try:
                delimiter = csv.Sniffer().sniff(value[:8192], delimiters=',;').delimiter
            except csv.Error:
                pass
        reader = csv.reader(io.StringIO(value, newline=''), delimiter=delimiter, strict=True)
        for idx, row in enumerate(reader, 1):
            yield f'Fila {idx} (hasta línea {reader.line_num})', ' | '.join(row)
        return
    heading = ''
    lines = []
    for idx, line in enumerate(io.StringIO(value), 1):
        if fmt in ('md', 'markdown') and re.match(r'^#{1,6} ', line):
            if lines:
                yield f'Líneas {first}–{idx - 1}{heading}', ''.join(lines)
                lines = []
            heading = ' · ' + line.strip()[:90]
        if not lines:
            first = idx
        lines.append(line)
        if len(lines) >= 18 or sum(map(len, lines)) >= 700:
            yield f'Líneas {first}–{idx}{heading}', ''.join(lines)
            lines = []
    if lines:
        yield f'Líneas {first}–{idx}{heading}', ''.join(lines)


def extract(data, fmt):
    info = {'warnings': []}
    if data.startswith(bytes.fromhex('d0cf11e0a1b11ae1')) and fmt in OFFICE:
        raise ValueError('Documento Office cifrado o formato binario antiguo')
    units = pdf(data, info) if fmt == 'pdf' else office(data, fmt, info) if fmt in OFFICE else text_units(data, fmt)
    chunks, size = [], 0
    try:
        for label, text in units:
            text = text.strip()
            cursor, block = 0, 1
            while cursor < len(text):
                fragment = text[cursor:cursor + 800]
                byte_count = len(fragment.encode())
                if byte_count > 880:
                    # El límite en bytes también acota los fragmentos en alfabetos multibyte.
                    fragment = fragment.encode()[:880].decode('utf-8', 'ignore')
                    byte_count = len(fragment.encode())
                cursor += len(fragment)
                reference = label if cursor == len(text) and block == 1 else f'{label}, bloque {block}'
                block += 1
                size += byte_count + len(reference.encode()) + 24
                if size > MAX_TEXT or len(chunks) >= 10000:
                    info['warnings'].append('Extracción parcial: se alcanzó el límite de texto')
                    if fmt == 'pdf':
                        info['pdf_pages'][int(label.split()[1])] = 'texto parcial'
                        describe_pdf(info)
                    return info, chunks
                chunks.append([reference, fragment])
    except (KeyError, StopIteration, ET.ParseError, zipfile.BadZipFile, csv.Error,
            RuntimeError, NotImplementedError, RecursionError, OverflowError) as exc:
        raise ValueError('Documento dañado o estructura no compatible') from exc
    except subprocess.TimeoutExpired as exc:
        if not chunks:
            raise ValueError('Se agotó el tiempo de extracción local') from exc
        info['warnings'].append('Extracción parcial: se agotó el tiempo de procesamiento')
    if fmt == 'pdf':
        describe_pdf(info)
    if not chunks and not (info.get('pdf_pages') and set(info['pdf_pages'].values()) == {'en blanco'}):
        info['warnings'].append('No se obtuvo texto utilizable')
    return info, chunks


def isolated(data, fmt):
    """Ejecuta el analizador en un proceso temporal con límites, sin compartir memoria con el chat."""
    try:
        proc = subprocess.run([sys.executable, '-I', str(Path(__file__).resolve()), fmt],
                              input=data, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              timeout=54, check=False,
                              env={'PATH': os.defpath, 'LANG': 'C.UTF-8'})
        result = json.loads(proc.stdout) if proc.returncode == 0 else None
    except subprocess.TimeoutExpired as exc:
        raise ValueError('Se agotó el tiempo de extracción local') from exc
    except (OSError, ValueError):
        result = None
    if result is None:
        raise ValueError('La extracción no pudo completarse dentro de los límites de recursos')
    if 'error' in result:
        raise ValueError(result['error'])
    return result['info'], result['chunks']


if __name__ == '__main__':
    import resource

    resource.setrlimit(resource.RLIMIT_AS, (384 * MIB, 384 * MIB))
    resource.setrlimit(resource.RLIMIT_CPU, (18, 20))
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    try:
        fmt = sys.argv[1]
        data = sys.stdin.buffer.read(50 * MIB + 1)
        if len(data) > 50 * MIB:
            raise ValueError('Archivo demasiado grande')
        info, chunks = extract(data, fmt)
        output = {'info': info, 'chunks': chunks}
    except (UnicodeError, json.JSONDecodeError, tomllib.TOMLDecodeError):
        output = {'error': 'Sintaxis o codificación del documento inválida'}
    except (ValueError, OSError, MemoryError) as error:
        output = {'error': str(error)[:300] or 'Se alcanzó el límite de extracción local'}
    print(json.dumps(output, ensure_ascii=False))
