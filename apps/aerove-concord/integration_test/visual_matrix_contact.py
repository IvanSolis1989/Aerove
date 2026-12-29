"""Validate the captured Android frames and assemble the review contact sheet."""

import hashlib
import json
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw


def read_frame(evidence: Path, path: Path, size: list, seen: set) -> tuple:
    with Image.open(path) as source:
        if source.format != 'PNG' or source.size != tuple(size):
            raise ValueError(f'Unexpected screenshot size or format: {path.name}')
        image = source.convert('RGB')
    if ImageChops.difference(image, Image.new('RGB', image.size, image.getpixel((0, 0)))).getbbox() is None:
        raise ValueError(f'Uniform screenshot: {path.name}')
    pixel_hash = hashlib.sha256(image.tobytes()).hexdigest()
    if pixel_hash in seen:
        raise ValueError(f'Duplicate screenshot pixels: {path.name}')
    seen.add(pixel_hash)
    checksum = f'{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(evidence).as_posix()}'
    return image, checksum


def compose(evidence: Path) -> None:
    columns = (('none', 'Solid'), ('standard', 'Frosted'), ('ultra', 'Clear'))
    rows = (
        ('plain-light', 'Light / Classic'),
        ('aurora-light', 'Light / Aurora'),
        ('plain-dark', 'Dark / Classic'),
        ('aurora-dark', 'Dark / Aurora'),
    )
    directory = evidence / 'screenshots'
    expected = {f'{column}-{row}' for column, _ in columns for row, _ in rows}
    frames = json.loads((evidence / 'frames.json').read_text(encoding='utf-8'))
    if set(frames) != expected or {path.stem for path in directory.glob('*.png')} != expected:
        raise ValueError('Expected one screenshot and one frame record for every dashboard variant')

    first = frames['none-plain-light']
    reference = (first['physicalSize'], first['devicePixelRatio'], first['auroraSeed'], first['trafficKiB'])
    width = 360
    height = round(width * reference[0][1] / reference[0][0])
    gap = 12
    title = 28
    left = 115
    sheet = Image.new('RGB', (left + 3 * (width + gap), title + 4 * (height + gap)), '#20252c')
    captions = ImageDraw.Draw(sheet)
    for index, (_, label) in enumerate(columns):
        captions.text((left + index * (width + gap), 8), label, fill='#ffffff')

    checksums = []
    pixel_hashes = set()
    for row_index, (row, label) in enumerate(rows):
        y = title + row_index * (height + gap)
        captions.text((8, y + 10), label, fill='#ffffff')
        for column_index, (column, _) in enumerate(columns):
            variant = f'{column}-{row}'
            frame = frames[variant]
            inputs = (frame['physicalSize'], frame['devicePixelRatio'], frame['auroraSeed'], frame['trafficKiB'])
            if inputs != reference:
                raise ValueError(f'Frame used different geometry or sample data: {variant}')
            path = directory / f'{variant}.png'
            image, checksum = read_frame(evidence, path, frame['physicalSize'], pixel_hashes)
            sheet.paste(image.resize((width, height), Image.Resampling.LANCZOS), (left + column_index * (width + gap), y))
            checksums.append(checksum)

    sheet.save(evidence / 'visual-matrix.png')
    (evidence / 'PNG-SHA256SUMS.txt').write_text('\n'.join(checksums) + '\n', encoding='ascii')


def validate_pages(evidence: Path) -> None:
    directory = evidence / 'supplementary'
    expected = {
        f'{page}-{material}-aurora-dark': page
        for page in ('proxies', 'tools', 'profiles')
        for material in ('standard', 'ultra')
    }
    frames = json.loads((evidence / 'page-frames.json').read_text(encoding='utf-8'))
    if set(frames) != set(expected) or {path.stem for path in directory.glob('*.png')} != set(expected):
        raise ValueError('Expected six supplementary frames covering Proxies, Tools and Profiles')
    checksums = []
    seen = set()
    for name, page in expected.items():
        frame = frames[name]
        if frame['page'] != page:
            raise ValueError(f'Unexpected supplementary page: {name}')
        _, checksum = read_frame(evidence, directory / f'{name}.png', frame['physicalSize'], seen)
        checksums.append(checksum)
    (evidence / 'SUPPLEMENTARY-SHA256SUMS.txt').write_text('\n'.join(checksums) + '\n', encoding='ascii')


if __name__ == '__main__':
    root = Path(sys.argv[1])
    compose(root)
    validate_pages(root)
