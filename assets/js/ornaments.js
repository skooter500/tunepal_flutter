// Plays ornaments the way Irish traditional players do. abc2svg's player leaves
// out rolls, trills and the like, and makes grace notes very long.
//
// Times are in seconds at normal speed, and in 1/1536ths of a whole note (units).

// Works out where in its bar and beat each note comes, before playback changes
// the times. voices are the tune's, for the meter it starts in.
function markBeats(first, voices) {
  var C = abc2svg.C, bars = [], bar = null, meter = voices[0].meter, i, s, length, offset;
  for (s = first; s; s = s.ts_next) {
    if (s.type == C.METER) meter = s;
    // Repeat signs can come in the middle of a bar, so these can be parts of bars
    if (!bar || s.type == C.BAR && s.time > bar.start) {
      if (bar) bar.end = s.time;
      bars.push(bar = { start: s.time, end: s.time, notes: [] });
    }
    bar.meter = meter;
    if (s.type == C.NOTE) {
      bar.notes.push(s);
      bar.end = Math.max(bar.end, s.time + s.dur);
    }
  }
  bars = bars.filter(function (bar) { return bar.notes.length });
  for (i = 0; i < bars.length; i++) {
    bar = bars[i];
    meter = bar.meter && bar.meter.wmeasure > 1 ? bar.meter : null;
    if (!meter) continue;
    length = bar.end - bar.start;
    // A part of a bar is a pickup if it starts the tune or completes the one before
    offset = 0;
    if (length < meter.wmeasure && (i == 0 || bars[i - 1].left == length)) offset = meter.wmeasure - length;
    bar.left = offset ? 0 : meter.wmeasure - length;
    bar.notes.forEach(function (s) {
      s.beat = { at: s.time - bar.start + offset, length: beatOf(meter), bar: meter.wmeasure };
    });
  }

  // Three quavers in jigs, and otherwise a crotchet
  function beatOf(meter) {
    var part = meter.a_meter && meter.a_meter[0], top = part && Number(part.top);
    return part && Number(part.bot) == 8 && top % 3 == 0 ? 576 : 384;
  }
}

// first is the tune's first symbol. notes gets [start, duration, pitch, quick],
// with quick for grace notes and the like, and onsets gets [time, place in the
// bar, beat, bar, units a second] for each note as written. marks gets [time, number
// when drawn, voice] for following the score.
function ornamentPlayer(first, notes, onsets, marks) {
  var CUT = .045, GRACE = .055, WRITTEN_ROLL = .07, TRILL = .075, QUAVER = 192,
      SCALE = [0, 2, 4, 5, 7, 9, 11],
      C = abc2svg.C, waiting = {}, played = {}, last = {}, s, g;

  // Grace notes don't say which group they are in
  for (s = first; s; s = s.ts_next) {
    if (s.type == C.GRACE) for (g = s.extra; g; g = g.next) g.group = s;
  }

  function add(start, duration, pitch, quick) {
    notes.push([start, duration, pitch, quick ? 1 : 0]);
  }

  // The next note up or down the scale of the tune's key
  function neighbour(s, note, direction) {
    var key = s.p_v.key, pit = note.pit + direction, step = (pit + 19) % 7, k, pitch, interval;
    for (k = s; k; k = k.prev) {
      if (k.type == C.KEY) { key = k; break }
    }
    // Middle C is 16, and MIDI's 60
    pitch = 60 + 12 * Math.floor((pit - 16) / 7) + SCALE[step] + (key && key.k_map && key.k_map[step] || 0);
    interval = (pitch - note.midi) * direction;
    // An accidental on the note can bring the two together, or too far apart
    return interval >= 1 && interval <= 3 ? pitch : note.midi + 2 * direction;
  }

  // A flick of another note, on the beat, and then the note
  function cut(start, duration, pitch, by) {
    var short = Math.min(CUT, duration * .35);
    add(start, short, by, true);
    add(start + short, duration - short, pitch);
  }

  function evenly(start, duration, pitches, quick) {
    pitches.forEach(function (pitch, i) {
      add(start + duration * i / pitches.length, duration / pitches.length, pitch, quick);
    });
  }

  // Quick notes that end on a long one
  function thenHold(start, duration, pitches, each) {
    var n = pitches.length - 1;
    each = Math.min(each, duration * .6 / n);
    evenly(start, each * n, pitches.slice(0, n), true);
    add(start + each * n, duration - each * n, pitches[n]);
  }

  function roll(start, duration, units, pitch, above, below) {
    var beat, hold;
    if (units <= QUAVER * 1.1) return cut(start, duration, pitch, above);
    // A crotchet has a short roll: cut, tap. Anything longer starts with the note
    beat = Math.abs(units - 2 * QUAVER) < QUAVER / 2 ? duration / 2 : duration * Math.min(1 / 3, QUAVER / units);
    hold = duration - 2 * beat;
    if (hold > .01) add(start, hold, pitch);
    cut(start + hold, beat, pitch, above);
    cut(start + hold + beat, beat, pitch, below);
  }

  function trill(start, duration, pitch, above) {
    var n = Math.max(3, Math.floor(duration / TRILL)), pitches = [], i;
    // Odd, to end on the note
    if (n % 2 == 0) n--;
    for (i = 0; i < n; i++) pitches.push(i % 2 ? above : pitch);
    evenly(start, duration, pitches);
  }

  function ornament(s, note, start, duration, units) {
    var pitch = note.midi, names = (s.a_dd || []).map(function (d) { return d.name }), i,
        above = neighbour(s, note, 1), below = neighbour(s, note, -1);
    for (i = 0; i < names.length; i++) {
      switch (names[i]) {
        case "gmark": case "roll":
          return roll(start, duration, units, pitch, above, below);
        case "trill": case "trill(":
          return trill(start, duration, pitch, above);
        case "uppermordent": case "pralltriller":
          return thenHold(start, duration, [pitch, above, pitch], GRACE);
        case "lowermordent": case "mordent":
          return thenHold(start, duration, [pitch, below, pitch], GRACE);
        case "turn": case "turnx":
          return thenHold(start, duration, [above, pitch, below, pitch], GRACE);
        case "invertedturn": case "invertedturnx":
          return thenHold(start, duration, [below, pitch, above, pitch], GRACE);
        case "slide":
          return thenHold(start, duration, [pitch - 1, pitch], GRACE);
        case "dot": case "wedge":
          return add(start, duration * .5, pitch);
      }
    }
    add(start, duration, pitch);
  }

  function mark(s, start) {
    var last = marks[marks.length - 1];
    // Some macros write one note, and play several hidden ones in its place
    if (!s.drawn) while (s && !(s.drawn && s.noplay)) s = s.ts_prev;
    // Once for a chord
    if (s && !(last && last[1] == s.drawn && last[0] == start)) marks.push([start, s.drawn, s.v]);
  }

  // How long each of a group of grace notes lasts, in the time there is
  function graceLength(n, room) {
    return Math.min(n == 1 ? CUT : n < 4 ? GRACE : WRITTEN_ROLL, room * (n < 4 ? .4 : .75) / n);
  }

  // Plays grace notes from start. Returns when they end.
  function playGraces(graces, start, each) {
    graces.forEach(function (chord, i) {
      chord.forEach(function (pitch) { add(start + each * i, each, pitch, true) });
    });
    return start + each * graces.length;
  }

  // Grace notes with no note after them in the bar, which end the note before
  function playBefore(w, voice) {
    var before = last[voice], n = w.graces.length, room, each;
    // The player already shortened the note before to make room
    room = before && before[0] < w.end ? w.end - before[0] : w.end - w.start;
    each = graceLength(n, room);
    if (before && before[0] < w.end) before[1] = room - each * n;
    playGraces(w.graces, w.end - each * n, each);
  }

  function grace(g, pitch, start, duration) {
    var group = g.group, w = waiting[g.v];
    if (!w || w.group != group || w.main) {
      w = waiting[g.v] = { group: group, start: start, graces: [] };
    }
    if (w.last != g) w.graces.push([]);
    w.last = g;
    w.graces[w.graces.length - 1].push(pitch);
    w.end = start + duration;
    if (g.next || w.graces[w.graces.length - 1].length <= g.nhd) return;
    played[g.v] = group;
    if (!group.next || group.next.type != C.NOTE) {
      playBefore(w, g.v);
      waiting[g.v] = null;
    }
  }

  // As play_next's note_run
  return function (s, pitch, start, duration) {
    var end, w, units, note, before = s.prev, g;
    // The player loses track of some ties, and now and then of a note
    if (!(duration >= 0)) duration = s.pdur;
    if (!isFinite(start) || !isFinite(duration)) return;
    end = start + duration;
    if (s.group) return grace(s, pitch, start, duration);
    w = waiting[s.v];
    // A repeat goes straight to its first note, past any grace notes
    if (before && before.type == C.GRACE && played[s.v] != before) {
      for (g = before.extra; g; g = g.next) {
        g.notes.forEach(function (n) { grace(g, n.midi, start + g.ptim - s.ptim, g.pdur) });
      }
      w = waiting[s.v];
    }
    if (w && !w.main) {
      // On the beat, in the time that the player took from this note
      w.main = s;
      w.mainStart = start;
      if (w.group.sappo) {
        // The player put these before the beat, and may have shortened the note before
        before = last[s.v];
        if (before && Math.abs(before[0] + before[1] - w.start) < .002) before[1] = start - before[0];
        w.start = start;
      }
      w.newStart = playGraces(w.graces, w.start, graceLength(w.graces.length, end - w.start));
    }
    // All of a chord waits for the grace notes
    if (w && w.main == s && w.mainStart == start) start = w.newStart;
    else waiting[s.v] = null;
    duration = end - start;
    mark(s, start);
    if (s.beat && s.pdur > 0) onsets.push([start, s.beat.at, s.beat.length, s.beat.bar, s.dur / s.pdur]);
    units = s.dur * duration / s.pdur;
    // Only the top of a chord is ornamented
    note = s.notes[s.nhd];
    if (note.midi == pitch) ornament(s, note, start, duration, Math.round(units));
    else add(start, duration, pitch);
    last[s.v] = notes[notes.length - 1];
    // The top of a chord comes last
    if (note.midi == pitch) played[s.v] = null;
  };
}
