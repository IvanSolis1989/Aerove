"""Check saved Flutter timing evidence and its matching Android lifecycle run."""

import json
import sys
from pathlib import Path


ENGINE_COUNTS = {
    'glassCaptures',
    'displacedDraws',
    'refractionFallbackDraws',
    'standardBlurDraws',
    'inkFilterDraws',
}


def verify_lifecycle(report: dict, host_log: Path) -> None:
    pid = report['androidPid']
    assert isinstance(pid, int) and pid > 0
    cycles = ('synchronization', 'measurement')
    checkpoints = [
        f'lifecycle-checkpoint {cycle}-{state} pid={pid}'
        for cycle in cycles
        for state in ('home', 'paused', 'resumed')
    ]
    host = host_log.read_text(encoding='utf-8').splitlines()
    assert [line for line in host if line.startswith('lifecycle-checkpoint ')] == checkpoints
    assert host[-1] == 'native-lifecycle-completed'

    events = report['lifecycle']
    assert {event['cycle'] for event in events} == set(cycles)
    assert [cycles.index(event['cycle']) for event in events] == sorted(
        cycles.index(event['cycle']) for event in events
    )
    timestamps = [event['unixMicros'] for event in events]
    assert timestamps == sorted(timestamps)
    legal = {
        'detached': {'resumed'},
        'resumed': {'inactive'},
        'inactive': {'resumed', 'hidden'},
        'hidden': {'inactive', 'paused'},
        'paused': {'hidden', 'detached'},
    }
    assert all(event['state'] in legal for event in events)
    for previous, next_event in zip(events, events[1:]):
        assert next_event['state'] in legal[previous['state']], (previous, next_event)

    for cycle in cycles:
        cycle_events = [event for event in events if event['cycle'] == cycle]
        states = [event['state'] for event in cycle_events]
        assert states.count('paused') == 1 and states[-1] == 'resumed', cycle

    phases = report['phases']
    for name, state in (('scroll', 'resumed'), ('settled', 'resumed'), ('androidPaused', 'paused')):
        phase = phases[name]
        start = phase['wallStartUnixUs']
        end = phase['wallEndExclusiveUnixUs']
        before = [event for event in events if event['unixMicros'] <= start]
        assert before and before[-1]['state'] == state, name
        assert not any(start < event['unixMicros'] < end for event in events), name

    background = phases['androidPaused']
    measuring = [event for event in events if event['cycle'] == 'measurement']
    assert measuring[-1]['unixMicros'] >= background['wallEndExclusiveUnixUs']
    assert background['frameCount'] == 0
    assert background['elapsedUs'] >= 3_000_000
    assert background['absoluteScrollTravelDp'] == 0
    assert all(count == 0 for count in background['engineCounts'].values())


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
        counts = phase['engineCounts']
        assert set(counts) == ENGINE_COUNTS, name
        assert all(isinstance(count, int) and count >= 0 for count in counts.values()), name
        frames = phase['frames']
        assert phase['frameCount'] == len(frames), name
        assert all(start <= frame['rasterFinishUnixUs'] < end for frame in frames), name
        assert [frame['rasterFinishUnixUs'] for frame in frames] == sorted(
            frame['rasterFinishUnixUs'] for frame in frames
        ), name
        assert len({frame['frameNumber'] for frame in frames}) == len(frames), name
        for kind in ('buildUs', 'rasterUs'):
            values = sorted(frame[kind] for frame in frames)
            assert all(isinstance(value, int) and value >= 0 for value in values), (name, kind)
            expected = {
                f'p{rank}': values[(len(values) * rank - 1) // 100] if values else None
                for rank in (50, 90, 99)
            }
            assert phase[kind] == expected, (name, kind)
    verify_lifecycle(report, path.with_name('performance-lifecycle.txt'))
    print('Frame windows, raw samples, percentiles and same-PID Android lifecycle verified')


if __name__ == '__main__':
    verify(Path(sys.argv[1]))
