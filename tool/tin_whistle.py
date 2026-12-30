"""Makes the samples for a tin whistle in D.

General MIDI's whistle is a person whistling, and there's no freely licensed set
of tin whistle samples. This builds one from what recordings of real D whistles
have in common: a weak second harmonic and a strong third, which fade in the upper
octave, breath noise throughout, and notes that slide up to pitch as they start.
"""
import numpy as np

RATE = 44100
# Harmonics 2 to 7, in dB below the first, by the pitch that sounds (MIDI)
HARMONICS = {
    72: [-20, -8, -27, -30, -37, -37],
    74: [-20, -9, -28, -30, -37, -37],
    76: [-24, -10, -27, -34, -38, -41],
    78: [-25, -11, -38, -32, -32, -43],
    79: [-19, -14, -35, -29, -35, -46],
    81: [-21, -14, -32, -28, -41, -38],
    83: [-22, -17, -33, -31, -36, -37],
    85: [-30, -26, -34, -34, -42, -44],
    86: [-36, -25, -45, -37, -47, -51],
    90: [-32, -28, -46, -44, -52, -58],
    98: [-32, -36, -52, -56, -65, -70],
}
START, LOOP = 0.3, 1.5  # seconds before the loop, and in it
WRITTEN = range(55, 91, 2)  # the notes there are samples for, as in the music


def periodic(rng, count, shape):
    """Noise that joins up with itself. shape gives its strength by frequency."""
    frequency = np.fft.rfftfreq(count, 1 / RATE)
    spectrum = rng.normal(size=len(frequency)) + 1j * rng.normal(size=len(frequency))
    noise = np.fft.irfft(spectrum * shape(frequency), count)
    return noise / np.sqrt(np.mean(noise ** 2))


def wander(rng, count, slowest, fastest):
    return periodic(rng, count, lambda f: (f >= slowest) * (f <= fastest) / np.maximum(f, 0.5))


def note(sounding):
    """One pitch, as samples from -1 to 1 with where its loop starts and ends."""
    rng = np.random.default_rng(sounding)
    pitch = 440 * 2 ** ((sounding - 69) / 12)
    # A whole number of cycles in the loop
    loop = round(LOOP * RATE)
    pitch = round(pitch * loop / RATE) * RATE / loop
    start = round(START * RATE)
    count = start + loop
    time = np.arange(count) / RATE

    def looped(values):
        """Lines a loop's worth of values up so that the join can't be heard."""
        return np.concatenate([values[-start:], values])

    # Breath pushes pitch and loudness about together
    breath = looped(wander(rng, loop, 0.4, 7))
    cents = 3.5 * breath
    cents -= np.mean(cents[start:])
    scoop = -65 * np.exp(-time / 0.011)
    phase = 2 * np.pi * np.cumsum(pitch * 2 ** ((cents + scoop) / 1200)) / RATE
    # Exactly the same phase at both ends of the loop
    cycles = (phase[-1] + 2 * np.pi * pitch / RATE - phase[start]) / (2 * np.pi)
    phase -= 2 * np.pi * (cycles - round(cycles)) * np.maximum(0, np.arange(count) - start) / loop

    pitches = sorted(HARMONICS)
    levels = [0] + [
        np.interp(sounding, pitches, [HARMONICS[p][k] for p in pitches]) for k in range(6)]
    tone = np.zeros(count)
    for k, level in enumerate(levels, 1):
        if k * pitch > 18000:
            break
        # The higher harmonics speak a little sooner, and follow the breath more
        rise = 1 - np.exp(-(time / (0.011 if k == 1 else 0.008)) ** 1.6)
        swell = 10 ** ((0.35 if k == 1 else 0.9) * breath / 20)
        tone += 10 ** (level / 20) * rise * swell * np.sin(k * phase + rng.uniform(0, 2 * np.pi) * (k > 1))

    # Air: a broad hiss, and more of it around the notes the tube favours
    def air(f):
        hiss = (f / 1500) / (1 + (f / 2300) ** 2.8)
        tube = sum(np.exp(-((f - k * pitch) / (0.05 * pitch + 60)) ** 2) * 10 ** (-k / 4) for k in range(1, 7))
        return (hiss + 2.6 * tube) * (f > 250)

    hiss = looped(periodic(rng, loop, air)) / np.sqrt(2)
    low = np.interp(sounding, [74, 86], [-25, -30])
    breathy = 10 ** (low / 20) * (1 - np.exp(-time / 0.004))
    # The puff that starts a note
    chiff = 10 ** (-15 / 20) * np.exp(-((time - 0.009) / 0.011) ** 2)
    sound = tone + hiss * (breathy + chiff)
    # Low notes are softer, though not by as much as on a real one
    sound *= 10 ** (np.interp(sounding, [72, 79, 98], [-3.5, 0, 0]) / 20)
    return sound * 0.5, start, count
