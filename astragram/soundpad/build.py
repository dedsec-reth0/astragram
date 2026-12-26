#!/usr/bin/env python3
"""Makes the soundpad's built-in sounds out of the recordings in originals/ (all CC0, see sources.tsv).

    python3 astragram/soundpad/build.py

Needs ffmpeg. Writes astra_sound_*.mp3 to Telegram/Telegram-iOS/Resources and prints their durations, which
AstraSoundpad.swift repeats.
"""
import array
import math
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'Telegram', 'Telegram-iOS', 'Resources')
RATE = 48000

# name: (recordings, the ffmpeg graph from them to [out])
SOUNDS = {
    'fart': (['465486'], '[0]atrim=0.05:1.6,afade=out:st=1.4:d=0.15[out]'),
    'laugh': (['138112'], '[0]highpass=f=120,atrim=0.15:3.9,afade=out:st=2.9:d=0.85[out]'),
    'applause': (['277021'], '[0]highpass=f=150,atrim=0.5:5.3,afade=in:d=0.15,afade=out:st=3.4:d=1.35[out]'),
    # A party popper, then the cheer.
    'party': (['458398', '182572'], '[1]highpass=f=120,atrim=0:4.2,afade=in:d=0.15,afade=out:st=2.6:d=1.6,volume=0.8,adelay=180[cheer];'
                                    '[0]apad=whole_dur=4.4[pop];[pop][cheer]amix=inputs=2:normalize=0[out]'),
    'trombone': (['175409'], '[0]atrim=0.1:4.95,afade=out:st=4.6:d=0.2[out]'),
    # The third of the takes in the recording.
    'drums': (['271208'], '[0]atrim=4.42:7.3,afade=out:st=1.7:d=1.15[out]'),
    'horn': (['528807'], '[0]anull[out]'),
    'crickets': (['853550'], '[0]highpass=f=2500,highpass=f=2500,atrim=0:3.7,afade=in:d=0.05,afade=out:st=3.2:d=0.5[out]'),
    'bell': (['221515'], '[0]highpass=f=200,atrim=0.2:3.2,afade=out:st=1.6:d=1.4[out]'),
}


def pcm(arguments):
    result = subprocess.run(['ffmpeg', '-v', 'error'] + arguments + ['-ac', '1', '-ar', str(RATE), '-f', 's16le', '-'], check=True, capture_output=True)
    return array.array('h', result.stdout)


def level(samples):
    """The mean level while it sounds, as AstraSoundpad.decode measures it."""
    loud = [x * x for x in samples if abs(x) > 500]
    return math.sqrt(sum(loud) / max(1, len(loud)))


def main():
    for name, (recordings, graph) in SOUNDS.items():
        inputs = [a for r in recordings for a in ('-i', os.path.join(HERE, 'originals', r + '.mp3'))]
        # Every input as mono first: the graphs trim and filter one channel. Their timestamps start at 0 after each trim.
        prepared = ''.join(f'[{i}:a]aformat=channel_layouts=mono:sample_rates={RATE}[{i}m];' for i in range(len(recordings)))
        for i in range(len(recordings)):
            graph = graph.replace(f'[{i}]', f'[{i}m]')
        graph = graph.replace(',afade=in', ',asetpts=PTS-STARTPTS,afade=in', 1) if ',afade=in' in graph else graph.replace(',afade=out', ',asetpts=PTS-STARTPTS,afade=out', 1)
        samples = pcm(inputs + ['-filter_complex', prepared + graph, '-map', '[out]'])
        # As loud as each other: the average brought to 5000, peaks rounded off above -4 dBFS.
        gain = 1.0
        for _ in range(6):
            loud = array.array('h', (round(math.tanh(x * gain / 24000.0) * 24000.0) for x in samples))
            gain *= min(4.0, 5000.0 / max(1.0, level(loud)))
        first = next(i for i, x in enumerate(loud) if abs(x) > 500)
        loud = loud[max(0, first - RATE // 50):]
        path = os.path.join(OUT, f'astra_sound_{name}.mp3')
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 's16le', '-ar', str(RATE), '-ac', '1', '-i', '-', '-map_metadata', '-1', '-fflags', '+bitexact',
                        '-c:a', 'libmp3lame', '-b:a', '96k', path], input=loud.tobytes(), check=True)
        check = pcm(['-i', path])
        print(f'{name}: {len(loud) / RATE:.2f} s, level {level(check):.0f}, peak {max(map(abs, check))}, gain {gain:.1f}, {os.path.getsize(path) // 1024} KB')


if __name__ == '__main__':
    main()
