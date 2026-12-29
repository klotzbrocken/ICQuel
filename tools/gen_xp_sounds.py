#!/usr/bin/env python3
"""Synthesize ICQuel's three XP sound effects. No samples or MIDI files.
Run python3 tools/gen_xp_sounds.py with NumPy installed.
"""
from pathlib import Path
import math
import wave
import numpy as np

OUT = Path(__file__).resolve().parents[1] / 'assets-own' / 'sounds'
RATE = 22050
TAU = 2 * math.pi


def clock(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def chime(hz, seconds):
    """A glassy strike, with a warmer, slightly detuned body."""
    t = clock(seconds)
    p = TAU * hz * (t + .00019 * (1 - np.exp(-95*t)))
    strike = .34 * np.exp(-38*t) * np.sin(2.01*p)
    tone = np.sin(p + strike) + .28*np.sin(.997*p)
    tone += np.exp(-22*t) * (.22*np.sin(2*p) + .12*np.sin(3.013*p))
    return tone * (1 - np.exp(-450*t)) * np.exp(-4.3*t/seconds)


def nudge():
    """Three pairs of hollow wooden taps followed by a short spring rattle."""
    rng = np.random.default_rng(625)
    t = clock(.18)
    hits = []
    for onset, hz, level in [(0, 248, .92), (.037, 355, .48), (.13, 276, .85),
                             (.171, 370, .40), (.241, 238, 1), (.289, 321, .44),
                             (.34, 262, .27), (.403, 308, .16)]:
        p = TAU * hz * (t + .004*(1 - np.exp(-85*t)))
        knock = np.sin(p) + .45*np.sin(1.59*p) + .24*np.sin(2.64*p)
        spring = np.sin(4.27*p + 2.8*np.sin(TAU*48*t))
        chatter = (.53 + .47*np.cos(TAU*49*t))**3
        clack = rng.standard_normal(len(t)) * chatter * np.exp(-31*t)
        hit = np.tanh(knock*np.exp(-51*t) + .34*spring*np.exp(-24*t) + .65*clack)
        hits.append((onset, level*(1 - np.exp(-1300*t))*hit))
    return hits


def render(name, parts, peak):
    """Mono 16-bit PCM, with two quiet reflections and a click-free tail."""
    events = [(round(RATE*time), part) for time, part in parts]
    dry = np.zeros(max(start + len(part) for start, part in events))
    for start, part in events:
        dry[start:start+len(part)] += part
    mix = np.pad(dry, (0, round(.082*RATE)))
    for delay, gain in [(.031, .105), (.082, .061)]:
        offset = round(delay * RATE)
        mix[offset:offset+len(dry)] += gain*dry
    n = round(.012 * RATE)
    mix[-n:] *= np.linspace(1, 0, n)
    mix *= 10**(peak/20) / np.max(np.abs(mix))
    pcm = np.rint(mix * 32767).astype('<i2')
    with wave.open(str(OUT / ('xp_' + name + '.wav')), 'wb') as w:
        w.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
        w.writeframes(pcm.tobytes())


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    render('nudge', nudge(), -4.5)
    render('message', [(0, .85*chime(987.77, .24)), (.124, chime(783.99, .42))], -6)
    render('startup', [(0, chime(329.63, .63)), (.112, .86*chime(415.30, .58)),
                       (.21, .94*chime(493.88, .61)), (.326, chime(659.25, .71))], -5)
