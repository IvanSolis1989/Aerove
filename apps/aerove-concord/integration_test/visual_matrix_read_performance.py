"""Check the saved Flutter timing evidence against its raw raster-finish timestamps."""

import json
import sys
from pathlib import Path


def verify(path: Path) -> None:
    report = json.loads(path.read_text(encoding='utf-8'))
    phases = report['phases']
    assert set(phases) == {'scroll', 'settled', 'androidPaused'}
    assert phases['scroll']['frameCount'] > 0
    assert phases['scroll']['absoluteScrollTravelDp'] > 0

    end = 0
    for name in ('scroll', 'settled', 'androidPaused'):
        phase = phases[name]
        start, next_end = phase['wallStartUnixUs'], phase['wallEndExclusiveUnixUs']
        assert end <= start < next_end, name
        end = next_end
        assert phase['elapsedUs'] > 0, name
        frames = phase['frames']
        assert phase['frameCount'] == len(frames), name
        assert all(start <= frame['rasterFinishUnixUs'] < end for frame in frames), name
        assert len({frame['frameNumber'] for frame in frames}) == len(frames), name
        for kind in ('buildUs', 'rasterUs'):
            values = sorted(frame[kind] for frame in frames)
            expected = {
                f'p{rank}': values[(len(values) * rank - 1) // 100] if values else None
                for rank in (50, 90, 99)
            }
            assert phase[kind] == expected, (name, kind)

    background = phases['androidPaused']
    assert any(
        event['state'] == 'paused' and event['unixMicros'] <= background['wallStartUnixUs']
        for event in report['lifecycle']
    )
    assert any(
        event['state'] == 'resumed' and event['unixMicros'] >= background['wallEndExclusiveUnixUs']
        for event in report['lifecycle']
    )
    print('Frame windows, raw samples, percentiles and Android lifecycle timestamps verified')


if __name__ == '__main__':
    verify(Path(sys.argv[1]))
