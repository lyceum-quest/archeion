import RawJson

# How hard each passage and work is to read, from its CoNLL-U and canonical passages (units). The formula is named
# `formula`; its weights and settings are the first definitions below, so a refit changes them and the version here.
#
# Running words are rows whose UPOS is not `u` (punctuation) and that are not OGA placeholder rows (MISC `e_N`).
# Metrics, for a passage (its words) and for a work (all its words):
#   rare_share           share of words whose lemma is not among the `frequent_lemmas` most frequent lemmas of all
#                        the works measured together
#   dependency_distance  mean |HEAD - ID| over words with HEAD > 0
#   crossing_share       share of those dependency arcs that cross another such arc of the same sentence (hyperbaton)
#   sentence_length      words per sentence: for a passage, the mean length of the sentences it has words in; for a
#                        work, its words over its sentences
#   hard_forms           per word: optatives (Mood=o) + perfects and pluperfects (Tense=r, l) + 0.5 × participles
#                        (Mood=p)
#   need95, need98       (works) how many distinct lemmas, most frequent in the work first, a learner who knows none
#                        needs to know 95% / 98% of its words; names count as known
# A passage's score: each metric as a z-score over every passage of every work measured, weighted by `weights`, then
# as a percentile (0 the easiest passage, 100 the hardest). A work's score is the word-weighted mean of its passages'.
#
# Names: OGA lowercases every lemma, so a lemma is a name if it starts with a capital or if most of its occurrences
# that do not open a sentence or follow punctuation are capitalised.
Difficulty :: [].{

	formula : Str
	formula = "difficulty-v1"

	# Weights of the passage z-scores in the composite; they sum to 1.
	Weights : { rare_share : F64, dependency_distance : F64, crossing_share : F64, sentence_length : F64, hard_forms : F64 }

	weights : Weights
	weights = { rare_share: 0.50, dependency_distance: 0.15, crossing_share: 0.10, sentence_length: 0.10, hard_forms: 0.15 }

	frequent_lemmas : U64
	frequent_lemmas = 500

	# A work: its id, its CoNLL-U, and its canonical passages (each a ref and the `t_N` ids of its tokens, as in
	# units.jsonl).
	Work : { id : Str, conllu : Str, units : List({ ref : Str, tokens : List(Str) }) }

	# The difficulty of `works`, measured together, as JSON.
	report : List(Work) -> Str
	report = |works| {
		parsed = List.map(works, |work| { work, parsed: parse(work.conllu) })
		all_tokens = List.join(List.map(parsed, |p| p.parsed.tokens))
		frequent = frequent_set(all_tokens)
		names = name_set(all_tokens)

		var $passages = []
		var $work_rows = []
		for p in parsed {
			for unit in p.work.units {
				tokens = List.keep_oks(
					unit.tokens,
					|key| match Dict.get(p.parsed.index, key) {
						Ok(i) => List.get(p.parsed.tokens, i)
						Err(_) => Err(OutOfBounds)
					},
				)
				words = List.keep_if(tokens, |t| t.word)
				touched = distinct(List.map(words, |t| t.sentence))
				length = mean(List.map(touched, |s| U64.to_f64(List.get(p.parsed.sentence_words, s) ?? 0)))
				$passages = List.append($passages, { work: p.work.id, ref: unit.ref, metrics: measure(words, frequent, length) })
			}
			words = List.keep_if(p.parsed.tokens, |t| t.word)
			sentences = List.count_if(p.parsed.sentence_words, |n| n > 0)
			length = if sentences == 0 0.0 else U64.to_f64(List.len(words)) / U64.to_f64(sentences)
			$work_rows = List.append(
				$work_rows,
				{
					work: p.work.id,
					passages: List.len(p.work.units),
					metrics: measure(words, frequent, length),
					need95: need(words, names, 0.95),
					need98: need(words, names, 0.98),
				},
			)
		}

		norms = {
			rare_share: norm(List.map($passages, |r| r.metrics.rare_share)),
			dependency_distance: norm(List.map($passages, |r| r.metrics.dependency_distance)),
			crossing_share: norm(List.map($passages, |r| r.metrics.crossing_share)),
			sentence_length: norm(List.map($passages, |r| r.metrics.sentence_length)),
			hard_forms: norm(List.map($passages, |r| r.metrics.hard_forms)),
		}
		composites = List.map($passages, |r| composite(r.metrics, norms))
		scores = percentiles(composites)

		passage_json = List.map_with_index(
			$passages,
			|r, i| {
				fields = List.concat(
					[("work", RawJson.string(r.work)), ("ref", RawJson.string(r.ref))],
					List.concat(metric_fields(r.metrics), [("composite", RawJson.number(List.get(composites, i) ?? 0.0, 4)), ("score", RawJson.number(List.get(scores, i) ?? 0.0, 2))]),
				)
				RawJson.object(fields)
			},
		)
		work_json = List.map(
			$work_rows,
			|w| {
				var $weighted = 0.0
				var $weight = 0.0
				for (r, score) in List.map_with_index($passages, |r, i| (r, List.get(scores, i) ?? 0.0)) {
					if r.work == w.work {
						$weighted = $weighted + U64.to_f64(r.metrics.words) * score
						$weight = $weight + U64.to_f64(r.metrics.words)
					}
				}
				score = if $weight == 0.0 0.0 else $weighted / $weight
				fields = List.concat(
					[("work", RawJson.string(w.work)), ("passages", w.passages.to_str())],
					List.concat(metric_fields(w.metrics), [("need95", w.need95.to_str()), ("need98", w.need98.to_str()), ("score", RawJson.number(score, 2))]),
				)
				RawJson.object(fields)
			},
		)
		settings = RawJson.object([
			("rare_share", RawJson.number(weights.rare_share, 4)),
			("dependency_distance", RawJson.number(weights.dependency_distance, 4)),
			("crossing_share", RawJson.number(weights.crossing_share, 4)),
			("sentence_length", RawJson.number(weights.sentence_length, 4)),
			("hard_forms", RawJson.number(weights.hard_forms, 4)),
		])
		norm_json = |n| RawJson.object([("mean", RawJson.number(n.mean, 6)), ("sd", RawJson.number(n.sd, 6))])
		norms_json = RawJson.object([
			("rare_share", norm_json(norms.rare_share)),
			("dependency_distance", norm_json(norms.dependency_distance)),
			("crossing_share", norm_json(norms.crossing_share)),
			("sentence_length", norm_json(norms.sentence_length)),
			("hard_forms", norm_json(norms.hard_forms)),
		])
		top = RawJson.object([
			("formula", RawJson.string(formula)),
			("weights", settings),
			("frequent_lemmas", frequent_lemmas.to_str()),
			("norms", norms_json),
			("works", "[\n${Str.join_with(work_json, ",\n")}\n]"),
			("passages", "[\n${Str.join_with(passage_json, ",\n")}\n]"),
		])
		"${top}\n"
	}
}

Token : { key : Str, sentence : U64, lemma : Str, word : Bool, initial : Bool, capital : Bool, hard : F64, arc : Bool, distance : F64, crossing : Bool }

Metrics : { words : U64, rare_share : F64, dependency_distance : F64, crossing_share : F64, sentence_length : F64, hard_forms : F64 }

Row : { id : U64, form : Str, lemma : Str, upos : Str, feats : Str, head : U64, key : Str }

# A work's tokens in text order, each `t_N` key's position among them, and each sentence's word count.
parse : Str -> { tokens : List(Token), index : Dict(Str, U64), sentence_words : List(U64) }
parse = |conllu| {
	var $tokens = []
	var $sentence_words = []
	var $rows = []
	for line in List.append(Str.split_on(Str.replace_each(conllu, "\r\n", "\n"), "\n"), "") {
		if line == "" {
			if !List.is_empty($rows) {
				sentence = List.len($sentence_words)
				block = block_tokens($rows, sentence)
				$tokens = List.concat($tokens, block)
				$sentence_words = List.append($sentence_words, List.count_if(block, |t| t.word))
				$rows = []
			}
		} else if !Str.starts_with(line, "#") {
			match Str.split_on(line, "\t") {
				[id, form, lemma, upos, _, feats, head, _, _, misc] =>
					match (U64.from_str(id), U64.from_str(head)) {
						(Ok(n), Ok(h)) => {
							$rows = List.append($rows, { id: n, form, lemma, upos, feats, head: h, key: List.first(Str.split_on(misc, "|")) ?? "" })
						}
						_ => {}
					}
				_ => {}
			}
		}
	}
	var $index = Dict.empty()
	var $i = 0
	for t in $tokens {
		$index = Dict.insert($index, t.key, $i)
		$i = $i + 1
	}
	{ tokens: $tokens, index: $index, sentence_words: $sentence_words }
}

block_tokens : List(Row), U64 -> List(Token)
block_tokens = |rows, sentence| {
	is_word = |row| row.upos != "u" and !Str.starts_with(row.key, "e_")
	arcs = List.keep_oks(rows, |row| if is_word(row) and row.head > 0 Ok({ lo: U64.min(row.id, row.head), hi: U64.max(row.id, row.head) }) else Err(NoArc))
	crosses = |lo, hi| List.any(arcs, |b| (lo < b.lo and b.lo < hi and hi < b.hi) or (b.lo < lo and lo < b.hi and b.hi < hi))
	var $previous_mark = Bool.True
	var $found = []
	for row in rows {
		word = is_word(row)
		arc = word and row.head > 0
		lo = U64.min(row.id, row.head)
		hi = U64.max(row.id, row.head)
		$found = List.append(
			$found,
			{
				key: row.key,
				sentence,
				lemma: row.lemma,
				word,
				initial: $previous_mark,
				capital: capitalised(row.form),
				hard: hardness(row.feats),
				arc,
				distance: if arc U64.to_f64(hi - lo) else 0.0,
				crossing: arc and crosses(lo, hi),
			},
		)
		if !Str.starts_with(row.key, "e_") {
			$previous_mark = !word
		}
	}
	$found
}

hardness : Str -> F64
hardness = |feats| {
	fields = Str.split_on(feats, "|")
	optative = if List.contains(fields, "Mood=o") 1.0 else 0.0
	perfect = if List.contains(fields, "Tense=r") or List.contains(fields, "Tense=l") 1.0 else 0.0
	participle = if List.contains(fields, "Mood=p") 0.5 else 0.0
	optative + perfect + participle
}

measure : List(Token), Dict(Str, {}), F64 -> Metrics
measure = |words, frequent, sentence_length| {
	count = List.len(words)
	arcs = List.keep_if(words, |t| t.arc)
	{
		words: count,
		rare_share: share(List.count_if(words, |t| !Dict.contains(frequent, t.lemma)), count),
		dependency_distance: mean(List.map(arcs, |t| t.distance)),
		crossing_share: share(List.count_if(arcs, |t| t.crossing), List.len(arcs)),
		sentence_length,
		hard_forms: if count == 0 0.0 else List.sum(List.map(words, |t| t.hard)) / U64.to_f64(count),
	}
}

metric_fields : Metrics -> List((Str, Str))
metric_fields = |m| [
	("words", m.words.to_str()),
	("rare_share", RawJson.number(m.rare_share, 4)),
	("dependency_distance", RawJson.number(m.dependency_distance, 4)),
	("crossing_share", RawJson.number(m.crossing_share, 4)),
	("sentence_length", RawJson.number(m.sentence_length, 2)),
	("hard_forms", RawJson.number(m.hard_forms, 4)),
]

# The `frequent_lemmas` most frequent lemmas of `tokens`' words (ties by lemma, so the set is reproducible).
frequent_set : List(Token) -> Dict(Str, {})
frequent_set = |tokens| {
	ranked = List.sort_with(Dict.to_list(lemma_counts(List.keep_if(tokens, |t| t.word))), by_count)
	Dict.from_list(List.map(List.take_first(ranked, Difficulty.frequent_lemmas), |(lemma, _)| (lemma, {})))
}

lemma_counts : List(Token) -> Dict(Str, U64)
lemma_counts = |words| {
	var $counts = Dict.empty()
	for t in words {
		$counts = Dict.insert($counts, t.lemma, (Dict.get($counts, t.lemma) ?? 0) + 1)
	}
	$counts
}

by_count : (Str, U64), (Str, U64) -> [Before, Same, After]
by_count = |(a, m), (b, n)| if m > n Before else if m < n After else compare_str(a, b)

# Lemmas that are names: capitalised themselves, or capitalised in most occurrences that are not sentence- or
# clause-initial.
name_set : List(Token) -> Dict(Str, {})
name_set = |tokens| {
	var $seen = Dict.empty()
	for t in tokens {
		if t.word and !t.initial {
			(capitals, total) = Dict.get($seen, t.lemma) ?? (0, 0)
			$seen = Dict.insert($seen, t.lemma, (if t.capital capitals + 1 else capitals, total + 1))
		}
	}
	var $names = Dict.empty()
	for t in tokens {
		(capitals, total) = Dict.get($seen, t.lemma) ?? (0, 0)
		if t.word and (capitalised(t.lemma) or capitals * 2 > total) {
			$names = Dict.insert($names, t.lemma, {})
		}
	}
	$names
}

# Distinct lemmas, most frequent first, a learner needs to know `fraction` of `words`, names known from the start.
need : List(Token), Dict(Str, {}), F64 -> U64
need = |words, names, fraction| {
	target = fraction * U64.to_f64(List.len(words))
	var $known = U64.to_f64(List.count_if(words, |t| Dict.contains(names, t.lemma)))
	var $needed = 0
	for (_, n) in List.sort_with(Dict.to_list(lemma_counts(List.keep_if(words, |t| !Dict.contains(names, t.lemma)))), by_count) {
		if $known < target {
			$known = $known + U64.to_f64(n)
			$needed = $needed + 1
		}
	}
	$needed
}

norm : List(F64) -> { mean : F64, sd : F64 }
norm = |values| {
	m = mean(values)
	variance = mean(List.map(values, |v| (v - m) * (v - m)))
	{ mean: m, sd: F64.sqrt(variance) }
}

z : F64, { mean : F64, sd : F64 } -> F64
z = |value, n| if n.sd == 0.0 0.0 else (value - n.mean) / n.sd

composite = |m, norms| {
	w = Difficulty.weights
	rare = w.rare_share * z(m.rare_share, norms.rare_share)
	distance = w.dependency_distance * z(m.dependency_distance, norms.dependency_distance)
	crossing = w.crossing_share * z(m.crossing_share, norms.crossing_share)
	length = w.sentence_length * z(m.sentence_length, norms.sentence_length)
	forms = w.hard_forms * z(m.hard_forms, norms.hard_forms)
	rare + distance + crossing + length + forms
}

# Each value's percentile among `values`: 0 the lowest, 100 the highest, ties sharing their mean rank.
percentiles : List(F64) -> List(F64)
percentiles = |values| {
	n = List.len(values)
	ranked = List.sort_with(List.map_with_index(values, |v, i| (v, i)), |(a, _), (b, _)| if a < b Before else if a > b After else Same)
	var $result = List.repeat(50.0, n)
	var $start = 0
	while $start < n {
		(value, _) = List.get(ranked, $start) ?? (0.0, 0)
		var $end = $start
		while List.get(ranked, $end).map_ok(|(v, _)| v == value) == Ok(Bool.True) {
			$end = $end + 1
		}
		# Ranks $start .. $end - 1 (0-based) share their mean.
		rank = U64.to_f64($start + $end - 1) / 2.0
		pct = if n > 1 100.0 * rank / U64.to_f64(n - 1) else 50.0
		for (_, i) in List.sublist(ranked, { start: $start, len: $end - $start }) {
			$result = List.set($result, i, pct) ?? $result
		}
		$start = $end
	}
	$result
}

mean : List(F64) -> F64
mean = |values| if List.is_empty(values) 0.0 else List.sum(values) / U64.to_f64(List.len(values))

share : U64, U64 -> F64
share = |part, whole| if whole == 0 0.0 else U64.to_f64(part) / U64.to_f64(whole)

distinct : List(U64) -> List(U64)
distinct = |items| {
	var $found = []
	for item in items {
		if !List.contains($found, item) {
			$found = List.append($found, item)
		}
	}
	$found
}

compare_str : Str, Str -> [Before, Same, After]
compare_str = |a, b| {
	x = Str.to_utf8(a)
	y = Str.to_utf8(b)
	var $i = 0
	while Bool.True {
		match (List.get(x, $i), List.get(y, $i)) {
			(Err(_), Err(_)) => return Same
			(Err(_), Ok(_)) => return Before
			(Ok(_), Err(_)) => return After
			(Ok(p), Ok(q)) =>
				if p < q {
					return Before
				} else if p > q {
					return After
				} else {
					$i = $i + 1
				}
			}
	}
	Same
}

# Whether `text` starts with a capital: Latin A-Z, or a Greek capital (Greek and Coptic, or Greek Extended).
capitalised : Str -> Bool
capitalised = |text| {
	bytes = Str.to_utf8(text)
	b = |i| U8.to_u64(List.get(bytes, i) ?? 0)
	first = b(0)
	if first >= 65 and first <= 90 {
		Bool.True
	} else if first == 0xCE or first == 0xCF {
		code = (first - 0xC0) * 64 + (b(1) - 0x80)
		code >= 0x386 and code <= 0x3AB and code != 0x387
	} else if first == 0xE1 and b(1) >= 0xBC {
		code = (first - 0xE0) * 4096 + (b(1) - 0x80) * 64 + (b(2) - 0x80)
		low = code % 16
		if code < 0x1F70 or (code >= 0x1F80 and code < 0x1FB0) {
			low >= 8
		} else if code >= 0x1FB0 {
			low >= 8 and low <= 12
		} else {
			Bool.False
		}
	} else {
		Bool.False
	}
}
