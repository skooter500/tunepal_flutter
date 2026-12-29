// Transcription and search.
#include "tunepal_core.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "pitchspeller.h"
#include "transcriber.h"

// Read by PitchSpeller
int g_fundamental = 3;

static std::mutex transcribe_mutex;

static char *copy_string(const std::string &s)
{
	char *out = (char *) malloc(s.size() + 1);
	if (out) memcpy(out, s.c_str(), s.size() + 1);
	return out;
}

void tp_free(void *p) { free(p); }

char *tp_transcribe(const float *samples, int32_t count, int32_t fundamental)
{
	std::lock_guard<std::mutex> lock(transcribe_mutex);
	const bool valid = fundamental >= 0 && fundamental < PitchSpeller::FUNDAMENTALS;
	g_fundamental = valid ? fundamental : 3;
	float progress = 0;
	bool interrupted = false;
	Transcriber transcriber;
	// transcribe() only reads the signal
	transcriber.setSignal(const_cast<float *>(samples), count);
	return copy_string(transcriber.transcribe(&progress, &interrupted, false));
}

// Returns the level of the loud parts, so that callers can tell if it's all quiet
static float find_music(const float *samples, int32_t count, int32_t *start, int32_t *end)
{
	static const int BLOCK = 1102;      // 50 ms
	static const int WINDOW = 6;        // music lasts, a knock doesn't
	static const float QUIET = 0.12f;   // of the loud parts' level
	static const float NOISY = 0.25f;   // the same, in a room with a background

	*start = 0;
	*end = count;
	const int blocks = count / BLOCK;
	if (blocks < WINDOW) return 0;
	std::vector<float> level(blocks);
	for (int b = 0; b < blocks; b++)
	{
		float energy = 0;
		for (int i = 0; i < BLOCK; i++)
		{
			const float sample = samples[b * BLOCK + i];
			energy += sample * sample;
		}
		level[b] = std::sqrt(energy / BLOCK);
	}
	std::vector<float> sorted(level);
	std::sort(sorted.begin(), sorted.end());
	const float loud_level = sorted[blocks * 9 / 10];
	const float background = sorted[blocks / 10];
	const float threshold = std::max(QUIET * loud_level, std::min(2.5f * background, NOISY * loud_level));

	auto lasts = [&](int first) {
		int loud = 0;
		for (int b = first; b < first + WINDOW; b++) loud += level[b] > threshold;
		return loud >= WINDOW - 1;
	};
	int first = 0;
	while (first + WINDOW <= blocks && !(level[first] > threshold && lasts(first))) first++;
	if (first + WINDOW > blocks) return loud_level;
	int last = blocks;
	while (last - WINDOW > first && !(level[last - 1] > threshold && lasts(last - WINDOW))) last--;
	// A block either side keeps the attack and release
	*start = std::max(0, first - 1) * BLOCK;
	if (last < blocks) *end = std::min(count, (last + 1) * BLOCK);
	return loud_level;
}

void tp_music_range(const float *samples, int32_t count, int32_t *start, int32_t *end)
{
	find_music(samples, count, start, end);
}

int32_t tp_music_heard(const float *samples, int32_t count)
{
	static const float ROOM = 150; // -47 dBFS: louder than a quiet room
	int32_t start, end;
	return find_music(samples, count, &start, &end) < ROOM ? 0 : count - start;
}

// ---------------------------------------------------------------------------
// Port of EditDistance.java / OfflineSearch.java: Myers' bit-parallel
// semi-global edit distance, where 'Z' in the query matches any note.

static const int MAX_LENGTH = 200;
static const int MAX_BLOCKS = (MAX_LENGTH + 63) / 64;

struct tp_index
{
	std::vector<uint8_t> keys;
	std::vector<int32_t> offsets;
	std::vector<int32_t> sources;
	std::vector<uint8_t> meters;
};

struct Pattern
{
	uint64_t eq[128][MAX_BLOCKS];
	int length;
	int blocks;

	explicit Pattern(const char *query)
	{
		memset(eq, 0, sizeof(eq));
		length = std::min((int) strlen(query), MAX_LENGTH);
		blocks = (length + 63) / 64;
		for (int i = 0; i < length; i++)
		{
			const unsigned char c = (unsigned char) query[i];
			const uint64_t bit = 1ULL << (i % 64);
			if (c == 'Z')
			{
				for (int k = 0; k < 128; k++) eq[k][i / 64] |= bit;
			}
			else if (c < 128)
			{
				eq[c][i / 64] |= bit;
			}
		}
	}

	int distance(const uint8_t *text, int text_length) const
	{
		text_length = std::min(text_length, MAX_LENGTH);
		uint64_t vp[MAX_BLOCKS], vn[MAX_BLOCKS];
		for (int b = 0; b < blocks; b++)
		{
			vp[b] = ~0ULL;
			vn[b] = 0;
		}
		const uint64_t last_bit = 1ULL << ((length - 1) % 64);
		int score = length;
		int best = length;
		for (int j = 0; j < text_length; j++)
		{
			const uint64_t *row = eq[text[j] < 128 ? text[j] : 0];
			int hin = 0;
			for (int b = 0; b < blocks; b++)
			{
				uint64_t e = row[b];
				const uint64_t pv = vp[b], mv = vn[b];
				const uint64_t xv = e | mv;
				if (hin < 0) e |= 1;
				const uint64_t xh = (((e & pv) + pv) ^ pv) | e;
				uint64_t ph = mv | ~(xh | pv);
				uint64_t mh = pv & xh;
				const uint64_t out_bit = b == blocks - 1 ? last_bit : 1ULL << 63;
				const int hout = (ph & out_bit) ? 1 : (mh & out_bit) ? -1 : 0;
				ph <<= 1;
				mh <<= 1;
				if (hin < 0) mh |= 1;
				else if (hin > 0) ph |= 1;
				vp[b] = mh | ~(xv | ph);
				vn[b] = ph & xv;
				hin = hout;
			}
			score += hin;
			best = std::min(best, score);
		}
		return best;
	}
};

tp_index *tp_index_create(const uint8_t *keys, const int32_t *offsets,
                          const int32_t *sources, const uint8_t *meters, int32_t count)
{
	tp_index *index = new tp_index();
	index->keys.assign(keys, keys + offsets[count]);
	index->offsets.assign(offsets, offsets + count + 1);
	index->sources.assign(sources, sources + count);
	index->meters.assign(meters, meters + count);
	return index;
}

void tp_index_free(tp_index *index) { delete index; }

int32_t tp_index_search(const tp_index *index, const char *query,
                        const int32_t *sources, int32_t source_count, uint8_t meter,
                        int32_t limit, int32_t *out_keys, int32_t *out_distances)
{
	const Pattern pattern(query);
	const int count = (int) index->sources.size();
	if (pattern.length == 0 || count == 0 || limit <= 0) return 0;

	typedef std::pair<int32_t, int32_t> Match; // distance, key
	const int cores = (int) std::thread::hardware_concurrency();
	const int workers = count < 1000 ? 1 : std::max(1, std::min(cores, 8));
	const int chunk = (count + workers - 1) / workers;
	std::vector<std::vector<Match>> found(workers);
	std::vector<std::thread> threads;

	auto scan = [&](int w) {
		const int end = std::min(count, (w + 1) * chunk);
		for (int i = w * chunk; i < end; i++)
		{
			if (sources && std::find(sources, sources + source_count, index->sources[i]) == sources + source_count) continue;
			if (meter && index->meters[i] != meter) continue;
			const int length = index->offsets[i + 1] - index->offsets[i];
			if (length == 0) continue;
			found[w].push_back(Match(pattern.distance(&index->keys[index->offsets[i]], length), i));
		}
	};
	for (int w = 1; w < workers; w++) threads.emplace_back(scan, w);
	scan(0);
	for (std::thread &t : threads) t.join();

	std::vector<Match> all;
	for (const std::vector<Match> &f : found) all.insert(all.end(), f.begin(), f.end());
	const int results = std::min((int) all.size(), (int) limit);
	std::partial_sort(all.begin(), all.begin() + results, all.end());
	for (int i = 0; i < results; i++)
	{
		out_distances[i] = all[i].first;
		out_keys[i] = all[i].second;
	}
	return results;
}
