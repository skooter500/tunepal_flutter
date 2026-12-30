/// Playback instruments, by General MIDI program. tool/subset_soundfont.py puts
/// these in the bundled SoundFont. The first is the default.
const instruments = {
  0: 'Piano',
  73: 'Flute',
  78: 'Whistle',
  40: 'Fiddle',
  21: 'Accordion',
  109: 'Pipes',
  105: 'Banjo',
  46: 'Harp',
  25: 'Guitar',
};

/// The keys a player's instrument can be pitched in, in PitchSpeller's order.
const fundamentals = ['B♭', 'B', 'C', 'D', 'E♭', 'F', 'G'];
