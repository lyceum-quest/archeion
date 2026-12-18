# The pure half of the treebank tool (main.roc): a Perseus TEI book -> an unannotated CoNLL-U skeleton in OGA's
# tokenization, model replies (named features) -> OGA/AGDT CoNLL-U, the deterministic AuxC fix, the checks, and
# agreement with a gold treebank.
Treebank :: [].{

	Row : { id : U64, form : Str, lemma : Str, upos : Str, xpos : Str, feats : Str, head : U64, deprel : Str, misc : Str }
	Sentence : { sid : Str, rows : List(Row) }
	Problem : { kind : Str, sent : Str, detail : Str }
	Verse : { chapter : Str, verse : Str, text : Str }
	Token : { form : Str, ref : Str, id : Str }

	# ---------- Perseus TEI -> skeleton ----------

	# Every verse of the chapters asked for (all when `chapters` is empty), in text order, with its text. `<head>`s
	# (ΑΛΛΩΣ before the shorter ending, 16:20a) and `<gap/>`s are dropped; the rest of the markup is removed.
	verses : Str, List(Str) -> List(Verse)
	verses = |xml, chapters| {
		var $out = []
		for part in List.drop_first(Str.split_on(xml, "subtype=\"chapter\" n=\""), 1) {
			match Str.split_first(part, "\"") {
				Ok({ before: chapter, after: body }) =>
					if List.is_empty(chapters) or List.contains(chapters, chapter) {
						for vpart in List.drop_first(Str.split_on(body, "subtype=\"verse\" n=\""), 1) {
							match Str.split_first(vpart, "\"") {
								Ok({ before: verse, after: rest }) => {
									content = match Str.split_first(rest, ">") {
										Ok({ before: _, after }) => after
										Err(_) => rest
									}
									$out = List.append($out, { chapter, verse, text: strip_tags(drop_heads(content)) })
								}
								Err(_) => {}
							}
						}
					} else {
						{}
					}
				Err(_) => {}
			}
		}
		$out
	}

	drop_heads : Str -> Str
	drop_heads = |s|
		match Str.split_first(s, "<head>") {
			Ok({ before, after }) =>
				match Str.split_first(after, "</head>") {
					Ok({ before: _, after: rest }) => Str.concat(before, drop_heads(rest))
					Err(_) => before
				}
			Err(_) => s
		}

	strip_tags : Str -> Str
	strip_tags = |s| {
		var $out = []
		var $in_tag = False
		for b in Str.to_utf8(s) {
			if b == '<' {
				$out = List.append($out, ' ')
				$in_tag = True
			} else if b == '>' {
				$in_tag = False
			} else if !$in_tag {
				$out = List.append($out, b)
			}
		}
		Str.from_utf8($out) ?? ""
	}

	punctuation : List(Str)
	punctuation = [",", ".", "·", ";", "[", "]", "(", ")", "—", "⟦", "⟧", "†"]

	tokenize : Str -> List(Str)
	tokenize = |text| {
		var $spaced = Str.replace_each(Str.replace_each(text, "\n", " "), "\t", " ")
		for p in punctuation {
			$spaced = Str.replace_each($spaced, p, " ${p} ")
		}
		List.join(List.map(List.keep_if(Str.split_on($spaced, " "), |w| w != ""), oga_split))
	}

	# OGA splits οὐδέ/μηδέ and κ- crasis (κἀγώ -> κ + ἀγώ, κἂν -> κ + ἂν).
	oga_split : Str -> List(Str)
	oga_split = |w|
		if w == "οὐδὲ" or w == "οὐδέ" {
			["οὐ", Str.drop_prefix(w, "οὐ")]
		} else if w == "μηδὲ" or w == "μηδέ" {
			["μη", Str.drop_prefix(w, "μη")]
		} else if Str.starts_with(w, "κἀ") or Str.starts_with(w, "κἂ") or Str.starts_with(w, "κἄ") {
			["κ", Str.drop_prefix(w, "κ")]
		} else {
			[w]
		}

	# Tokens numbered t_1.. across the verses, each with its `chapter_verse` ref.
	tokens_of : List(Verse) -> List(Token)
	tokens_of = |vs| {
		var $tokens = []
		for v in vs {
			for form in tokenize(v.text) {
				n = List.len($tokens) + 1
				$tokens = List.append($tokens, { form, ref: "${v.chapter}_${v.verse}", id: "t_${n.to_str()}" })
			}
		}
		$tokens
	}

	# Sentences end at `.`, `;` and `·`, as OGA segments them. A closing bracket right after the end (`. ]`,
	# `. ⟧`) still belongs to the sentence it closes.
	split_sentences : List(Token) -> List(List(Token))
	split_sentences = |tokens| {
		var $done = []
		var $current = []
		for t in tokens {
			closing = t.form == "]" or t.form == "⟧" or t.form == ")"
			if closing and List.is_empty($current) and !List.is_empty($done) {
				last = List.last($done) ?? []
				$done = List.append(List.drop_last($done, 1), List.append(last, t))
			} else {
				$current = List.append($current, t)
				if t.form == "." or t.form == ";" or t.form == "·" {
					$done = List.append($done, $current)
					$current = []
				}
			}
		}
		if List.is_empty($current) $done else List.append($done, $current)
	}

	skeleton : List(List(Token)) -> Str
	skeleton = |sentences| {
		var $out = ""
		var $n = 0.U64
		for s in sentences {
			$n = $n + 1
			text = Str.join_with(List.map(s, |t| t.form), " ")
			var $rows = ""
			var $i = 0.U64
			for t in s {
				$i = $i + 1
				$rows = Str.concat($rows, "${$i.to_str()}\t${t.form}\t_\t_\t_\t_\t_\t_\t_\t${t.id}\n")
			}
			$out = Str.concat($out, "# sent_id = ${$n.to_str()}\n# text = ${text}\n${$rows}\n")
		}
		$out
	}

	refs_tsv : List(Token) -> Str
	refs_tsv = |tokens| Str.join_with(List.map(tokens, |t| "${t.id}\t${t.ref}\n"), "")

	# ---------- CoNLL-U ----------

	sentences : Str -> List(Sentence)
	sentences = |content| {
		var $out = []
		var $n = 0.U64
		for block in Str.split_on(Str.replace_each(content, "\r\n", "\n"), "\n\n") {
			var $rows = []
			var $sid = ""
			for line in Str.split_on(block, "\n") {
				if Str.starts_with(line, "# sent_id = ") {
					$sid = Str.trim(Str.drop_prefix(line, "# sent_id = "))
				} else if !Str.starts_with(line, "#") and line != "" {
					match parse_row(line) {
						Ok(r) => { $rows = List.append($rows, r) }
						Err(_) => {}
					}
				}
			}
			if !List.is_empty($rows) {
				$n = $n + 1
				sid = if $sid == "" $n.to_str() else $sid
				$out = List.append($out, { sid, rows: $rows })
			}
		}
		$out
	}

	parse_row : Str -> Try(Row, [Bad])
	parse_row = |line|
		match Str.split_on(line, "\t") {
			[id, form, lemma, upos, xpos, feats, head, deprel, _, misc] =>
				match (U64.from_str(id), if head == "_" Ok(0) else U64.from_str(head)) {
					(Ok(i), Ok(h)) => Ok({ id: i, form, lemma, upos, xpos, feats, head: h, deprel, misc })
					_ => Err(Bad)
				}
			_ => Err(Bad)
		}

	token_id : Row -> Str
	token_id = |r|
		match Str.split_first(r.misc, "|") {
			Ok({ before, after: _ }) => before
			Err(_) => r.misc
		}

	render_row : Row -> Str
	render_row = |r| "${r.id.to_str()}\t${r.form}\t${r.lemma}\t${r.upos}\t${r.xpos}\t${r.feats}\t${r.head.to_str()}\t${r.deprel}\t_\t${r.misc}\n"

	# The working format: `# sent_id` and `# text` before each sentence.
	render : List(Sentence) -> Str
	render = |sents| {
		var $out = ""
		for s in sents {
			text = Str.join_with(List.map(s.rows, |r| r.form), " ")
			$out = Str.concat($out, "# sent_id = ${s.sid}\n# text = ${text}\n${Str.join_with(List.map(s.rows, render_row), "")}\n")
		}
		$out
	}

	# OGA's own layout: no comment lines, a blank line after each sentence.
	render_oga : List(Sentence) -> Str
	render_oga = |sents| {
		var $out = ""
		for s in sents {
			$out = Str.concat($out, "${Str.join_with(List.map(s.rows, render_row), "")}\n")
		}
		$out
	}

	# ---------- replies -> CoNLL-U ----------

	# `# sent_id = N` then six-column rows (ID FORM LEMMA FEATURES HEAD RELATION), per sentence id.
	reply_rows : Str -> Dict(Str, List(List(Str)))
	reply_rows = |replies| {
		var $by_sid = Dict.empty()
		var $current = ""
		for line in Str.split_on(Str.replace_each(replies, "\r\n", "\n"), "\n") {
			t = Str.trim(line)
			if Str.starts_with(t, "# sent_id = ") {
				$current = Str.trim(Str.drop_prefix(t, "# sent_id = "))
				$by_sid = Dict.insert($by_sid, $current, [])
			} else if $current != "" {
				cols = List.map(Str.split_on(t, "\t"), Str.trim)
				if List.len(cols) == 6 {
					$by_sid = Dict.insert($by_sid, $current, List.append(Dict.get($by_sid, $current) ?? [], cols))
				}
			}
		}
		$by_sid
	}

	# One skeleton sentence annotated from its reply rows, with what went wrong (no problems: the reply fits exactly).
	annotate_sentence : Sentence, List(List(Str)) -> (Sentence, List(Str))
	annotate_sentence = |s, reply| {
		var $problems = []
		if List.len(reply) != List.len(s.rows) {
			$problems = List.append($problems, "sentence ${s.sid}: ${List.len(reply).to_str()} reply rows for ${List.len(s.rows).to_str()} tokens")
		}
		var $rows = []
		for r in s.rows {
			cols = List.get(reply, r.id - 1) ?? []
			row = match cols {
				[_, form, lemma, features, head, deprel] => {
					if form != r.form {
						$problems = List.append($problems, "sentence ${s.sid} token ${r.id.to_str()}: form ${form} for ${r.form}")
					}
					xpos = tag_of(features)
					h = U64.from_str(head) ?? 0
					{ ..r, lemma, upos: upos_of(xpos), xpos, feats: feats_of(xpos), head: h, deprel }
				}
				_ => {
					$problems = List.append($problems, "sentence ${s.sid} token ${r.id.to_str()}: no usable reply row")
					{ ..r, lemma: "_", upos: "_", xpos: "_________", feats: "_", head: 0, deprel: "_" }
				}
			}
			$rows = List.append($rows, row)
		}
		({ sid: s.sid, rows: $rows }, $problems)
	}

	upos_of : Str -> Str
	upos_of = |xpos|
		match Str.to_utf8(xpos) {
			[b, ..] => Str.from_utf8([b]) ?? "_"
			[] => "_"
		}

	# Named features (`pos=verb person=3 number=sg tense=aor mood=ind voice=act`; the AGDT letters are accepted too)
	# -> the 9-character AGDT tag, built position by position. An unknown value gives `?`, which the checks report.
	tag_of : Str -> Str
	tag_of = |features| {
		var $slots = ['-', '-', '-', '-', '-', '-', '-', '-', '-']
		for item in Str.split_on(Str.replace_each(Str.replace_each(features, "|", " "), ",", " "), " ") {
			match Str.split_first(Str.trim(item), "=") {
				Ok({ before: name, after: value }) =>
					match feature_slot(Str.trim(name)) {
						Ok(i) => {
							v = Str.trim(value)
							c = if v == "" or v == "-" '-' else value_letter(i, v)
							$slots = List.set($slots, i, c) ?? $slots
						}
						Err(_) => {}
					}
				Err(_) => {}
			}
		}
		Str.from_utf8($slots) ?? "?????????"
	}

	feature_slot : Str -> Try(U64, [Unknown])
	feature_slot = |name|
		match name {
			"pos" => Ok(0)
			"person" => Ok(1)
			"number" => Ok(2)
			"tense" => Ok(3)
			"mood" => Ok(4)
			"voice" => Ok(5)
			"gender" => Ok(6)
			"case" => Ok(7)
			"degree" => Ok(8)
			_ => Err(Unknown)
		}

	# (slot, accepted names, letter)
	value_names : List((U64, List(Str), U8))
	value_names = [
		(0, ["noun", "n"], 'n'),
		(0, ["verb", "v"], 'v'),
		(0, ["adj", "adjective", "a"], 'a'),
		(0, ["adv", "adverb", "d"], 'd'),
		(0, ["article", "art", "l"], 'l'),
		(0, ["pron", "pronoun", "p"], 'p'),
		(0, ["conj", "conjunction", "c"], 'c'),
		(0, ["prep", "preposition", "r"], 'r'),
		(0, ["num", "numeral", "m"], 'm'),
		(0, ["interj", "interjection", "i"], 'i'),
		(0, ["particle", "g"], 'g'),
		(0, ["punct", "punctuation", "u"], 'u'),
		(0, ["other", "x"], 'x'),
		(1, ["1", "first"], '1'),
		(1, ["2", "second"], '2'),
		(1, ["3", "third"], '3'),
		(2, ["sg", "singular", "s"], 's'),
		(2, ["pl", "plural", "p"], 'p'),
		(2, ["dual", "du", "d"], 'd'),
		(3, ["pres", "present", "p"], 'p'),
		(3, ["impf", "imperfect", "i"], 'i'),
		(3, ["perf", "perfect", "r"], 'r'),
		(3, ["plup", "pluperfect", "l"], 'l'),
		(3, ["futperf", "future perfect", "t"], 't'),
		(3, ["fut", "future", "f"], 'f'),
		(3, ["aor", "aorist", "a"], 'a'),
		(4, ["ind", "indicative", "i"], 'i'),
		(4, ["subj", "subjunctive", "s"], 's'),
		(4, ["opt", "optative", "o"], 'o'),
		(4, ["inf", "infinitive", "n"], 'n'),
		(4, ["imp", "imperative", "imper", "m"], 'm'),
		(4, ["part", "participle", "ptcp", "p"], 'p'),
		(5, ["act", "active", "a"], 'a'),
		(5, ["pass", "passive", "p"], 'p'),
		(5, ["mid", "middle", "m"], 'm'),
		(5, ["mp", "mediopassive", "medio-passive", "e"], 'e'),
		(6, ["masc", "masculine", "m"], 'm'),
		(6, ["fem", "feminine", "f"], 'f'),
		(6, ["neut", "neuter", "n"], 'n'),
		(6, ["common", "c"], 'c'),
		(7, ["nom", "nominative", "n"], 'n'),
		(7, ["gen", "genitive", "g"], 'g'),
		(7, ["dat", "dative", "d"], 'd'),
		(7, ["acc", "accusative", "a"], 'a'),
		(7, ["voc", "vocative", "v"], 'v'),
		(8, ["comp", "comparative", "c"], 'c'),
		(8, ["sup", "superlative", "s"], 's'),
	]

	value_letter : U64, Str -> U8
	value_letter = |i, value| {
		v = Str.from_utf8(List.map(Str.to_utf8(value), |c| if c >= 'A' and c <= 'Z' c + 32 else c)) ?? value
		match List.find_first(value_names, |(slot_i, names, _)| slot_i == i and List.contains(names, v)) {
			Ok((_, _, letter)) => letter
			Err(_) => '?'
		}
	}

	# An AGDT tag back as named features, as the prompt asks for them (to show the model its own annotation).
	features_of : Str -> Str
	features_of = |xpos| {
		var $out = []
		var $i = 0.U64
		for c in Str.to_utf8(xpos) {
			if c != '-' {
				name = List.get(slot_names, $i) ?? "?"
				value = match List.find_first(value_names, |(slot_i, _, letter)| slot_i == $i and letter == c) {
					Ok((_, names, _)) => List.first(names) ?? "?"
					Err(_) => byte_str(c)
				}
				$out = List.append($out, "${name}=${value}")
			}
			$i = $i + 1
		}
		Str.join_with($out, " ")
	}

	# FEATS from an AGDT postag, in OGA's (alphabetical) order.
	feats_of : Str -> Str
	feats_of = |xpos| {
		b = Str.to_utf8(xpos)
		at = |i|
			match List.get(b, i) {
				Ok(c) => if c == '-' or c == '_' or c == '?' "" else Str.from_utf8([c]) ?? ""
				Err(_) => ""
			}
		pairs = [("Case", at(7)), ("Degree", at(8)), ("Gender", at(6)), ("Mood", at(4)), ("Number", at(2)), ("Person", at(1)), ("Tense", at(3)), ("Voice", at(5))]
		kept = List.keep_if(pairs, |(_, v)| v != "")
		if List.is_empty(kept) "_" else Str.join_with(List.map(kept, |(k, v)| "${k}=${v}"), "|")
	}

	# The skeleton annotated from the batches' replies; a repair (if any) replaces its sentence when it fits the
	# tokens and has no more problems than the first annotation. Every sentence then gets the AuxC and preposition fixes.
	# Returns the sentences, the assembly problems, and how many repairs and fixes were applied.
	assemble : List(Sentence), Str, Dict(Str, Str) -> { sentences : List(Sentence), problems : List(Str), repaired : U64, auxc : U64, preps : U64 }
	assemble = |skel, replies, repairs| {
		by_sid = reply_rows(replies)
		var $out = []
		var $problems = []
		var $repaired = 0.U64
		var $auxc = 0.U64
		var $preps = 0.U64
		for s in skel {
			(first, first_problems) = annotate_sentence(s, Dict.get(by_sid, s.sid) ?? [])
			(first_fixed, first_n) = fix_auxc(first)
			chosen = match Dict.get(repairs, s.sid) {
				Ok(text) => {
					(second, second_problems) = annotate_sentence(s, Dict.get(reply_rows(text), s.sid) ?? [])
					(second_fixed, second_n) = fix_auxc(second)
					if List.is_empty(second_problems) and List.len(check([second_fixed])) <= List.len(check([first_fixed])) + List.len(first_problems) {
						$repaired = $repaired + 1
						(second_fixed, [], second_n)
					} else {
						(first_fixed, first_problems, first_n)
					}
				}
				Err(_) => (first_fixed, first_problems, first_n)
			}
			(chosen_sentence, problems, n) = chosen
			(sentence, p) = fix_prepositions(chosen_sentence)
			$auxc = $auxc + n
			$preps = $preps + p
			$problems = List.concat($problems, problems)
			$out = List.append($out, sentence)
		}
		{ sentences: $out, problems: $problems, repaired: $repaired, auxc: $auxc, preps: $preps }
	}

	# AGDT puts a subordinating conjunction above its verb; the model sometimes puts it below (as UD does).
	# Where an AuxC governs nothing and hangs from a verb that is not the root, the two swap places: the conjunction
	# takes the verb's head, and the verb, keeping its relation, hangs from the conjunction.
	fix_auxc : Sentence -> (Sentence, U64)
	fix_auxc = |s| {
		var $rows = s.rows
		var $fixed = 0.U64
		for r0 in s.rows {
			r = List.get($rows, r0.id - 1) ?? r0
			childless = !List.any($rows, |c| c.head == r.id and c.upos != "u")
			if r.deprel == "AuxC" and childless and r.head != 0 {
				match List.get($rows, r.head - 1) {
					Ok(v) =>
						if v.upos == "v" and v.head != 0 {
							$rows = List.set($rows, r.id - 1, { ..r, head: v.head }) ?? $rows
							$rows = List.set($rows, v.id - 1, { ..v, head: r.id }) ?? $rows
							$fixed = $fixed + 1
						} else {
							{}
						}
					Err(_) => {}
				}
			} else {
				{}
			}
		}
		({ sid: s.sid, rows: $rows }, $fixed)
	}

	# In AGDT a preposition that governs a phrase is AuxP, and its object carries the phrase's relation; the model
	# often labels the preposition itself with that relation (ADV, ATR, OBJ). Such a preposition becomes AuxP, and its
	# objects labelled ADV (the model's default) take the relation it had.
	fix_prepositions : Sentence -> (Sentence, U64)
	fix_prepositions = |s| {
		var $rows = s.rows
		var $fixed = 0.U64
		for r in s.rows {
			governs = List.any(s.rows, |c| c.head == r.id and c.upos != "u")
			if r.upos == "r" and r.deprel != "AuxP" and governs {
				relation = r.deprel
				$rows = List.set($rows, r.id - 1, { ..r, deprel: "AuxP" }) ?? $rows
				for c in s.rows {
					if c.head == r.id and c.deprel == "ADV" and relation != "ADV" {
						$rows = List.set($rows, c.id - 1, { ..c, deprel: relation }) ?? $rows
					}
				}
				$fixed = $fixed + 1
			}
		}
		({ sid: s.sid, rows: $rows }, $fixed)
	}

	# ---------- checks ----------

	labels : List(Str)
	labels = ["PRED", "SBJ", "OBJ", "ATR", "ADV", "ATV", "AtvV", "PNOM", "OCOMP", "COORD", "APOS", "AuxP", "AuxC", "AuxY", "AuxZ", "AuxX", "AuxG", "AuxK", "ExD"]

	slot_values : List(Str)
	slot_values = ["nvadlpcrmigux", "123-", "spd-", "pirltfa-", "isonmp-", "apme-", "mfnc-", "ngdav-", "cs-"]

	slot_names : List(Str)
	slot_names = ["pos", "person", "number", "tense", "mood", "voice", "gender", "case", "degree"]

	byte_str : U8 -> Str
	byte_str = |c| Str.from_utf8([c]) ?? "?"

	slot : Str, U64 -> U8
	slot = |xpos, i| List.get(Str.to_utf8(xpos), i) ?? '?'

	# Tree shape (one root, heads in range, no cycles), labels, tags, agreement of attributes, relation/POS
	# consistency, and lemma plausibility. Each problem names its sentence; a check can be a false alarm.
	check : List(Sentence) -> List(Problem)
	check = |sents| {
		var $out = []
		for s in sents {
			p = |kind, detail| { kind, sent: s.sid, detail }
			n = List.len(s.rows)
			roots = List.keep_if(s.rows, |r| r.head == 0)
			if List.len(roots) != 1 {
				$out = List.append($out, p("tree:roots", "${List.len(roots).to_str()} roots"))
			}
			for r in s.rows {
				tok = "${r.id.to_str()} ${r.form}"
				if r.head > n or r.head == r.id {
					$out = List.append($out, p("tree:head-range", "${tok} head ${r.head.to_str()}"))
				} else if r.head != 0 and in_cycle(s.rows, r.id) {
					$out = List.append($out, p("tree:cycle", tok))
				}
				if !List.contains(labels, r.deprel) {
					$out = List.append($out, p("scheme:label", "${tok} ${r.deprel}"))
				}
				for problem in postag_problems(r) {
					$out = List.append($out, p("scheme:postag", "${tok} ${r.xpos} ${problem}"))
				}
				for problem in lemma_problems(r) {
					$out = List.append($out, p("lemma", "${tok} ${r.lemma} ${problem}"))
				}
				# agreement: article/adjective/attributive participle with its head nominal
				if r.deprel == "ATR" and (r.upos == "l" or r.upos == "a" or (r.upos == "v" and slot(r.xpos, 4) == 'p')) {
					match List.get(s.rows, r.head - 1) {
						Ok(h) =>
							if r.head != 0 and (h.upos == "n" or h.upos == "a" or h.upos == "p" or (h.upos == "v" and slot(h.xpos, 4) == 'p')) {
								for (i, name) in [(2.U64, "number"), (6.U64, "gender"), (7.U64, "case")] {
									a = slot(r.xpos, i)
									b = slot(h.xpos, i)
									compatible = a == b or a == '-' or b == '-' or a == 'c' or b == 'c'
									genitive_attribute = r.upos != "l" and slot(r.xpos, 7) == 'g' and slot(h.xpos, 7) != 'g'
									if !compatible and !genitive_attribute {
										$out = List.append($out, p("agreement:${name}", "${tok} ${r.xpos} vs head ${h.id.to_str()} ${h.form} ${h.xpos}"))
									}
								}
							} else {
								{}
							}
						Err(_) => {}
					}
				}
				# relation/POS consistency
				if r.deprel == "AuxP" and r.upos != "r" {
					$out = List.append($out, p("consistency:AuxP-not-r", "${tok} ${r.xpos}"))
				}
				if r.upos == "r" and r.deprel != "AuxP" and List.any(s.rows, |c| c.head == r.id and c.upos != "u") {
					$out = List.append($out, p("consistency:r-not-AuxP", "${tok} ${r.deprel}"))
				}
				if r.upos == "u" and !List.contains(["AuxX", "AuxK", "AuxG", "COORD"], r.deprel) {
					$out = List.append($out, p("consistency:punct-label", "${tok} ${r.deprel}"))
				}
				if r.deprel == "AuxK" and r.head != 0 and !List.any(roots, |root| root.id == r.head) {
					$out = List.append($out, p("consistency:AuxK-not-on-root", tok))
				}
				if r.deprel == "SBJ" and List.contains(["n", "a", "p", "l"], r.upos) and slot(r.xpos, 7) != 'n' and slot(r.xpos, 7) != 'a' and slot(r.xpos, 7) != 'g' {
					$out = List.append($out, p("consistency:SBJ-case", "${tok} ${r.xpos}"))
				}
			}
			# a preposition, subordinating or coordinating conjunction must govern something
			for r in s.rows {
				if (r.deprel == "AuxP" or r.deprel == "AuxC" or r.deprel == "COORD") and !List.any(s.rows, |c| c.head == r.id and c.upos != "u") {
					$out = List.append($out, p("consistency:${r.deprel}-childless", "${r.id.to_str()} ${r.form}"))
				}
			}
		}
		$out
	}

	in_cycle : List(Row), U64 -> Bool
	in_cycle = |rows, start| {
		var $cur = start
		var $steps = 0.U64
		var $cycle = False
		var $done = False
		n = List.len(rows)
		while !$done {
			match List.get(rows, $cur - 1) {
				Ok(r) => {
					if r.head == 0 {
						$done = True
					} else {
						$cur = r.head
						$steps = $steps + 1
						if $cur == start or $steps > n {
							$cycle = True
							$done = True
						}
					}
				}
				Err(_) => { $done = True }
			}
		}
		$cycle
	}

	postag_problems : Row -> List(Str)
	postag_problems = |r| {
		b = Str.to_utf8(r.xpos)
		if List.len(b) != 9 {
			["length ${List.len(b).to_str()}"]
		} else {
			var $out = []
			var $i = 0.U64
			for c in b {
				allowed = Str.to_utf8(List.get(slot_values, $i) ?? "")
				if !List.contains(allowed, c) {
					$out = List.append($out, "${List.get(slot_names, $i) ?? "?"}=${byte_str(c)}")
				}
				$i = $i + 1
			}
			pos = slot(r.xpos, 0)
			mood = slot(r.xpos, 4)
			filled = |i| slot(r.xpos, i) != '-'
			need = |idxs| List.keep_if(List.map(idxs, |i| if filled(i) "" else "missing ${List.get(slot_names, i) ?? "?"}"), |x| x != "")
			forbid = |idxs| List.keep_if(List.map(idxs, |i| if filled(i) "unexpected ${List.get(slot_names, i) ?? "?"}" else ""), |x| x != "")
			extra =
				if pos == 'v' and (mood == 'i' or mood == 's' or mood == 'o' or mood == 'm') {
					List.concat(need([1, 2, 3, 5]), forbid([6, 7]))
				} else if pos == 'v' and mood == 'n' {
					List.concat(need([3, 5]), forbid([1, 2, 6, 7]))
				} else if pos == 'v' and mood == 'p' {
					List.concat(need([2, 3, 5, 6, 7]), forbid([1]))
				} else if pos == 'v' {
					["verb without mood"]
				} else if pos == 'n' or pos == 'a' or pos == 'l' {
					List.concat(need([2, 6, 7]), forbid([1, 3, 4, 5]))
				} else if pos == 'p' {
					List.concat(need([2, 7]), forbid([3, 4, 5]))
				} else if pos == 'd' or pos == 'c' or pos == 'r' or pos == 'g' or pos == 'u' or pos == 'i' {
					forbid([1, 2, 3, 4, 5, 6, 7])
				} else {
					[]
				}
			if r.upos != byte_str(pos) {
				List.concat($out, List.append(extra, "UPOS ${r.upos} != postag"))
			} else {
				List.concat($out, extra)
			}
		}
	}

	lemma_problems : Row -> List(Str)
	lemma_problems = |r| {
		l = r.lemma
		lb = Str.to_utf8(l)
		pos = slot(r.xpos, 0)
		var $out = []
		if l == "" or l == "_" {
			$out = List.append($out, "empty")
		}
		if List.any(lb, |c| c >= '0' and c <= '9') {
			$out = List.append($out, "digit")
		}
		if fold_case(l) != l {
			$out = List.append($out, "not lowercase")
		}
		if pos == 'u' and l != r.form {
			$out = List.append($out, "punctuation lemma differs")
		}
		if pos == 'l' and l != "ὁ" {
			$out = List.append($out, "article lemma not ὁ")
		}
		if pos == 'v' and !List.contains(["οἶδα", "δεῖ", "ἔξεστι", "χρή", "ἔοικα"], l) and !(Str.ends_with(base(l), "ω") or Str.ends_with(base(l), "μι") or Str.ends_with(base(l), "μαι") or Str.ends_with(base(l), "ον")) {
			$out = List.append($out, "verb lemma not a 1sg present")
		}
		# nouns and adjectives keep their stem's first two letters (allowing names and crasis)
		if (pos == 'n' or pos == 'a') and List.len(Str.to_utf8(r.form)) > 4 {
			fp = List.take_first(code_points(base(r.form)), 2)
			lp = List.take_first(code_points(base(l)), 2)
			if fp != lp {
				$out = List.append($out, "form/lemma stems differ")
			}
		}
		$out
	}

	count_kinds : List(Problem) -> List((Str, U64))
	count_kinds = |problems| {
		var $d = Dict.empty()
		for p in problems {
			$d = Dict.insert($d, p.kind, (Dict.get($d, p.kind) ?? 0) + 1)
		}
		Dict.to_list($d)
	}

	# ---------- Greek normalization (UTF-8 by hand) ----------

	code_points : Str -> List(U32)
	code_points = |s| {
		b = Str.to_utf8(s)
		var $out = []
		var $i = 0.U64
		n = List.len(b)
		while $i < n {
			c0 = (List.get(b, $i) ?? 0).to_u32()
			if c0 < 0x80 {
				$out = List.append($out, c0)
				$i = $i + 1
			} else if c0 < 0xE0 {
				c1 = (List.get(b, $i + 1) ?? 0).to_u32()
				$out = List.append($out, ((c0 - 0xC0) * 64) + (c1 - 0x80))
				$i = $i + 2
			} else {
				c1 = (List.get(b, $i + 1) ?? 0).to_u32()
				c2 = (List.get(b, $i + 2) ?? 0).to_u32()
				$out = List.append($out, ((c0 - 0xE0) * 4096) + ((c1 - 0x80) * 64) + (c2 - 0x80))
				$i = $i + 3
			}
		}
		$out
	}

	from_code_points : List(U32) -> Str
	from_code_points = |cps| {
		var $b = []
		for c in cps {
			if c < 0x80 {
				$b = List.append($b, c.to_u8_wrap())
			} else if c < 0x800 {
				$b = List.concat($b, [(0xC0 + (c // 64)).to_u8_wrap(), (0x80 + (c % 64)).to_u8_wrap()])
			} else {
				$b = List.concat($b, [(0xE0 + (c // 4096)).to_u8_wrap(), (0x80 + ((c // 64) % 64)).to_u8_wrap(), (0x80 + (c % 64)).to_u8_wrap()])
			}
		}
		Str.from_utf8($b) ?? ""
	}

	lower_cp : U32 -> U32
	lower_cp = |c|
		if c >= 0x391 and c <= 0x3A9 {
			c + 0x20
		} else if c >= 0x1F08 and c <= 0x1F6F and (c % 16) >= 8 {
			c - 8
		} else if c >= 0x1F88 and c <= 0x1FAF and (c % 16) >= 8 {
			c - 8
		} else if c == 0x386 {
			0x3AC
		} else if c == 0x388 or c == 0x389 or c == 0x38A {
			c + 0x25
		} else if c == 0x38C {
			0x3CC
		} else if c == 0x38E or c == 0x38F {
			c + 0x3F
		} else {
			c
		}

	fold_case : Str -> Str
	fold_case = |s| from_code_points(List.map(code_points(s), lower_cp))

	# Lowercase, unaccented, final sigma as σ.
	base_cp : U32 -> U32
	base_cp = |c0| {
		c = lower_cp(c0)
		if c >= 0x1F00 and c <= 0x1F6F {
			group = (c - 0x1F00) // 16
			List.get([0x3B1, 0x3B5, 0x3B7, 0x3B9, 0x3BF, 0x3C5, 0x3C9], group.to_u64()) ?? c
		} else if c >= 0x1F70 and c <= 0x1F7D {
			List.get([0x3B1, 0x3B1, 0x3B5, 0x3B5, 0x3B7, 0x3B7, 0x3B9, 0x3B9, 0x3BF, 0x3BF, 0x3C5, 0x3C5, 0x3C9, 0x3C9], (c - 0x1F70).to_u64()) ?? c
		} else if c >= 0x1F80 and c <= 0x1FAF {
			List.get([0x3B1, 0x3B7, 0x3C9], ((c - 0x1F80) // 16).to_u64()) ?? c
		} else if c >= 0x1FB0 and c <= 0x1FFF {
			group = (c - 0x1FB0) // 16
			if c == 0x1FE4 or c == 0x1FE5 or c == 0x1FEC 0x3C1 else List.get([0x3B1, 0x3B7, 0x3B9, 0x3C5, 0x3C9], group.to_u64()) ?? c
		} else if c == 0x3AC {
			0x3B1
		} else if c == 0x3AD {
			0x3B5
		} else if c == 0x3AE {
			0x3B7
		} else if c == 0x3AF or c == 0x390 or c == 0x3CA {
			0x3B9
		} else if c == 0x3CC {
			0x3BF
		} else if c == 0x3CD or c == 0x3B0 or c == 0x3CB {
			0x3C5
		} else if c == 0x3CE {
			0x3C9
		} else if c == 0x3C2 {
			0x3C3
		} else {
			c
		}
	}

	base : Str -> Str
	base = |s| from_code_points(List.keep_if(List.map(code_points(s), base_cp), |c| c != 0x2BC and c != 0x2019))

	# ---------- agreement with a gold treebank ----------

	strip_digits : Str -> Str
	strip_digits = |s| Str.from_utf8(List.keep_if(Str.to_utf8(s), |c| c < '0' or c > '9')) ?? s

	pct : U64, U64 -> Str
	pct = |a, n|
		if n == 0 {
			"-"
		} else {
			tenths = (a * 1000 + n // 2) // n
			"${(tenths // 10).to_str()}.${(tenths % 10).to_str()}"
		}

	head_token : List(Row), Row -> Str
	head_token = |rows, r|
		if r.head == 0 {
			"root"
		} else {
			match List.get(rows, r.head - 1) {
				Ok(h) => token_id(h)
				Err(_) => "?"
			}
		}

	# Agreement by token ID (MISC t_N): a report (all tokens, and words without punctuation) and the disagreements
	# as TSV. Lemmas also compare case-folded without OGA's sense digits, and unaccented.
	score : List(Sentence), List(Sentence) -> (Str, Str)
	score = |gold, pred| {
		var $p = Dict.empty()
		for s in pred {
			for r in s.rows {
				$p = Dict.insert($p, token_id(r), (r, head_token(s.rows, r)))
			}
		}
		var $c = Dict.empty()
		inc = |d, k| Dict.insert(d, k, (Dict.get(d, k) ?? 0) + 1)
		var $dis = "sent\ttoken\tform\tfield\tgold\tprediction\n"
		for s in gold {
			for g in s.rows {
				tid = token_id(g)
				if Str.starts_with(tid, "t_") {
					match Dict.get($p, tid) {
						Ok((r, p_head)) => {
							g_head = head_token(s.rows, g)
							punct = g.upos == "u"
							groups = if punct ["all"] else ["all", "words"]
							for grp in groups {
								$c = inc($c, "${grp}:n")
								if g.upos == r.upos { $c = inc($c, "${grp}:upos") }
								if g.xpos == r.xpos { $c = inc($c, "${grp}:xpos") }
								if g.feats == r.feats { $c = inc($c, "${grp}:feats") }
								if g.lemma == r.lemma { $c = inc($c, "${grp}:lemma") }
								if fold_case(strip_digits(g.lemma)) == fold_case(r.lemma) { $c = inc($c, "${grp}:lemma-norm") }
								if base(strip_digits(g.lemma)) == base(r.lemma) { $c = inc($c, "${grp}:lemma-base") }
								if g_head == p_head { $c = inc($c, "${grp}:uas") }
								if g_head == p_head and g.deprel == r.deprel { $c = inc($c, "${grp}:las") }
								if g.deprel == r.deprel { $c = inc($c, "${grp}:label") }
							}
							loc = "${s.sid}\t${g.id.to_str()}\t${g.form}"
							if g.xpos != r.xpos { $dis = Str.concat($dis, "${loc}\txpos\t${g.xpos}\t${r.xpos}\n") }
							if fold_case(strip_digits(g.lemma)) != fold_case(r.lemma) { $dis = Str.concat($dis, "${loc}\tlemma\t${g.lemma}\t${r.lemma}\n") }
							if !punct and (g_head != p_head or g.deprel != r.deprel) {
								$dis = Str.concat($dis, "${loc}\tarc\t${g_head} ${g.deprel}\t${p_head} ${r.deprel}\n")
							}
						}
						Err(_) => { $c = inc($c, "missing") }
					}
				}
			}
		}
		line = |grp| {
			n = Dict.get($c, "${grp}:n") ?? 0
			get = |k| pct(Dict.get($c, "${grp}:${k}") ?? 0, n)
			"${grp} (n=${n.to_str()}): UPOS ${get("upos")}  XPOS ${get("xpos")}  FEATS ${get("feats")}  LEMMA ${get("lemma")} / norm ${get("lemma-norm")} / unaccented ${get("lemma-base")}  UAS ${get("uas")}  LAS ${get("las")}  LABEL ${get("label")}"
		}
		("${line("all")}\n${line("words")}\nmissing tokens: ${(Dict.get($c, "missing") ?? 0).to_str()}", $dis)
	}
}
