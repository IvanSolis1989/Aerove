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
    reference = (first['physicalSize'], first['devicePixelRatio'], first['auroraSeed'], first['trafficKiB'], first['offlineOutbound'])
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
            inputs = (frame['physicalSize'], frame['devicePixelRatio'], frame['auroraSeed'], frame['trafficKiB'], frame['offlineOutbound'])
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


def validate_interactions(evidence: Path) -> None:
    directory = evidence / 'interactions'
    controls = evidence / 'interaction-controls'
    columns = (('none', 'Solid'), ('standard', 'Frosted'), ('ultra', 'Clear'))
    rows = (
        ('scroll-tools', 'Tools / scroll'),
        ('scroll-proxies', 'Proxies / scroll'),
        ('press-dashboard-edit', 'Edit / mouse held'),
    )
    expected = {f'{row}-{mode}-aurora-dark' for row, _ in rows for mode, _ in columns}
    frames = json.loads((evidence / 'interaction-frames.json').read_text(encoding='utf-8'))
    dashboard = json.loads((evidence / 'frames.json').read_text(encoding='utf-8'))
    if set(frames) != expected or {path.stem for path in directory.glob('*.png')} != expected:
        raise ValueError('Expected nine interaction screenshots and frame records')
    expected_controls = {f'idle-dashboard-edit-{mode}-aurora-dark' for mode, _ in columns}
    if {path.stem for path in controls.glob('*.png')} != expected_controls:
        raise ValueError('Expected three idle button controls at the same scroll offsets')
    first = frames['scroll-tools-none-aurora-dark']
    size, ratio = first['physicalSize'], first['devicePixelRatio']
    crop_height = round(160 * ratio)
    width = 360
    height = round(width * crop_height / size[0])
    sheet = Image.new('RGB', (120 + 3 * (width + 12), 28 + 3 * (height + 12)), '#20252c')
    captions = ImageDraw.Draw(sheet)
    checksums = []
    control_checksums = []
    seen = set()
    for column_index, (_, label) in enumerate(columns):
        captions.text((120 + column_index * (width + 12), 8), label, fill='#ffffff')
    for row_index, (row, label) in enumerate(rows):
        y = 28 + row_index * (height + 12)
        captions.text((8, y + 8), label, fill='#ffffff')
        for column_index, (mode, _) in enumerate(columns):
            name = f'{row}-{mode}-aurora-dark'
            frame = frames[name]
            if (frame['physicalSize'], frame['devicePixelRatio']) != (size, ratio):
                raise ValueError(f'Inconsistent viewport: {name}')
            path = directory / f'{name}.png'
            image, checksum = read_frame(evidence, path, size, seen)
            checksums.append(checksum)
            if row.startswith('press-'):
                if frame['captureInput'] != 'mouse held' or frame['touchPressedAndCancelled'] is not True:
                    raise ValueError(f'Missing touch result or precise capture input: {name}')
                if frame['offlineOutbound'] != dashboard[f'{mode}-aurora-dark']['offlineOutbound']:
                    raise ValueError(f'Pressed and dashboard captures used different outbound fixtures: {name}')
                idle_name = f'idle-dashboard-edit-{mode}-aurora-dark'
                if frame['idleReference'] != idle_name:
                    raise ValueError(f'Unexpected pressed/idle control identity: {name}')
                idle, idle_checksum = read_frame(evidence, controls / f'{idle_name}.png', size, seen)
                control_checksums.append(idle_checksum)
                bounds = tuple(round(value * ratio) for value in frame['buttonBoundsDp'])
                if ImageChops.difference(image.crop(bounds), idle.crop(bounds)).getbbox() is None:
                    raise ValueError(f'No pixel feedback within the held edit button: {name}')
            preview = image.crop((0, 0, image.width, crop_height))
            sheet.paste(preview.resize((width, height), Image.Resampling.LANCZOS), (120 + column_index * (width + 12), y))

    sheet.save(evidence / 'visual-interactions.png')
    (evidence / 'INTERACTION-SHA256SUMS.txt').write_text('\n'.join(checksums) + '\n', encoding='ascii')
    (evidence / 'INTERACTION-CONTROL-SHA256SUMS.txt').write_text('\n'.join(control_checksums) + '\n', encoding='ascii')


if __name__ == '__main__':
    root = Path(sys.argv[1])
    compose(root)
    validate_pages(root)
    validate_interactions(root)
