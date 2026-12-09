# Whether a canonical passage's translation covers the sentences it has tokens in: apo's Steps.check_coverage
# (lyceum-quest/apo e45d869), which scripts/generate/loop.roc applies to passage replies and check-passages.roc to
# every generated work. A passage of whole sentences needs no translation of its own: it is theirs, joined.
Coverage :: [].{

	Sentence : { tokens : List(Str), prose : Str, literal : Str }

	# A sentence a passage has tokens in, and how many of the sentence's tokens the passage holds.
	Part : { index : U64, sentence : Sentence, inside : U64, total : U64 }

	Translation : { prose : Str, literal : Str }

	# A CoNLL-U sentence block: its token IDs (the first MISC field, `t_N`; OGA's placeholder rows `e_N` are not
	# tokens) and its translations.
	sentence : Str -> Sentence
	sentence = |block| {
		var $tokens = []
		for line in Str.split_on(block, "\n") {
			if !Str.starts_with(line, "#") {
				token = row_token(line)
				if Str.starts_with(token, "t_") {
					$tokens = List.append($tokens, token)
				}
			}
		}
		{ tokens: $tokens, prose: comment(block, "prose_translation"), literal: comment(block, "literal_translation") }
	}

	row_token : Str -> Str
	row_token = |line| match Str.split_on(line, "\t") {
		[_, _, _, _, _, _, _, _, _, misc] => List.first(Str.split_on(misc, "|")) ?? ""
		_ => ""
	}

	comment : Str, Str -> Str
	comment = |block, key| {
		prefix = "# ${key} = "
		match List.keep_if(Str.split_on(block, "\n"), |line| Str.starts_with(line, prefix)) {
			[line, ..] => Str.trim(Str.drop_prefix(line, prefix))
			[] => ""
		}
	}

	# Each token's sentence, by position.
	owners : List(Sentence) -> Dict(Str, U64)
	owners = |sentences| {
		var $found = Dict.empty()
		var $i = 0
		for s in sentences {
			for t in s.tokens {
				$found = Dict.insert($found, t, $i)
			}
			$i = $i + 1
		}
		$found
	}

	# The sentences a passage has tokens in, in order.
	parts : List(Sentence), Dict(Str, U64), List(Str) -> List(Part)
	parts = |sentences, owner, tokens| {
		var $inside = Dict.empty()
		var $order = []
		for t in tokens {
			match Dict.get(owner, t) {
				Ok(i) => {
					count = Dict.get($inside, i) ?? 0
					if count == 0 {
						$order = List.append($order, i)
					}
					$inside = Dict.insert($inside, i, count + 1)
				}
				Err(_) => {}
			}
		}
		List.keep_oks(List.sort_with($order, |a, b| if a < b Before else if a > b After else Same), |i| List.get(sentences, i).map_ok(|s| { index: i, sentence: s, inside: Dict.get($inside, i) ?? 0, total: List.len(s.tokens) }))
	}

	whole : Part -> Bool
	whole = |p| p.inside == p.total

	# A passage made of whole sentences, translated by joining their translations (the literal one only when every
	# sentence has one). NotWhole when it holds part of a sentence, Untranslated when one of its sentences has no prose
	# translation.
	joined : List(Part) -> Try(Translation, [NotWhole, Untranslated])
	joined = |ps| {
		prose = List.map(ps, |p| p.sentence.prose)
		literal = List.map(ps, |p| p.sentence.literal)
		if List.is_empty(ps) or !List.all(ps, whole) {
			Err(NotWhole)
		} else if List.contains(prose, "") {
			Err(Untranslated)
		} else {
			Ok({ prose: join(prose), literal: if List.contains(literal, "") "" else join(literal) })
		}
	}

	# Translations joined with spaces, without one that the next repeats at its start: a speaker's name in a dialogue
	# whose speaker labels are sentences of their own (OGA's Crito: `ΣΩ .`, then `Socrates: …`).
	join : List(Str) -> Str
	join = |texts| {
		var $out = []
		var $i = 0
		for t in texts {
			next = List.get(texts, $i + 1) ?? ""
			if !Str.starts_with(next, t) or next == t {
				$out = List.append($out, t)
			}
			$i = $i + 1
		}
		Str.join_with($out, " ")
	}

	# Rejects a passage translation that leaves out a sentence: one the passage holds whole, with at least three content
	# words, of which under a third appear in it; or a translation under 0.6 of the expected length, each sentence's
	# translation length times the share of its tokens the passage holds. The literal translation is checked the same
	# way when every sentence has one, unless it is empty: a passage with no literal translation (apo 0.1.0 wrote none).
	check : List(Part), Translation -> Try({}, Str)
	check = |ps, t| {
		covers("prose translation", |s| s.prose, t.prose, ps)?
		if t.literal != "" and List.all(ps, |p| p.sentence.literal != "") {
			covers("literal translation", |s| s.literal, t.literal, ps)
		} else {
			Ok({})
		}
	}

	covers : Str, (Sentence -> Str), Str, List(Part) -> Try({}, Str)
	covers = |what, own_of, text, ps| {
		found = content_words(text)
		# Thousandths of a byte, so short partial sentences still count.
		var $expected = 0
		for p in ps {
			own = own_of(p.sentence)
			$expected = $expected + List.len(Str.to_utf8(own)) * p.inside * 1000 // p.total
			words = content_words(own)
			kept = List.len(List.keep_if(words, |w| List.contains(found, w)))
			if whole(p) and List.len(words) >= 3 and kept * 3 < List.len(words) {
				return Err("the ${what} leaves out sentence ${U64.to_str(p.index + 1)} (${U64.to_str(kept)} of its ${U64.to_str(List.len(words))} content words): ${own}")
			}
		}
		length = List.len(Str.to_utf8(text)) * 1000
		if length * 10 < $expected * 6 {
			Err("the ${what} is ${U64.to_str(length * 100 // $expected)}% of the length its sentences' translations lead to expect; a sentence may be missing")
		} else {
			Ok({})
		}
	}

	stop_words = ["that", "this", "with", "they", "them", "their", "there", "were", "have", "from", "into", "will", "what", "when", "which", "then", "said", "your", "unto", "also", "been", "being", "upon", "those", "these", "shall", "would", "should", "could", "about"]

	# Lowercased ASCII words of more than three letters, except common function words. Other characters separate words.
	content_words : Str -> List(Str)
	content_words = |text| {
		var $out = []
		var $word = []
		for b in List.append(Str.to_utf8(text), ' ') {
			if (b >= 'a' and b <= 'z') or (b >= 'A' and b <= 'Z') {
				$word = List.append($word, if b <= 'Z' b + 32 else b)
			} else {
				word = Str.from_utf8($word) ?? ""
				if List.len($word) > 3 and !List.contains(stop_words, word) {
					$out = List.append($out, word)
				}
				$word = []
			}
		}
		$out
	}
}
