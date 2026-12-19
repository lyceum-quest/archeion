import Greek

# A generated work as pinax matches names in it: its passages (units.jsonl) and its tokens (output.conllu), and the
# names it uses, each a lemma written with a capital (not at the start of a sentence) with the passages it is at.
Work :: [].{

	Token : { tid : Str, form : Str, lemma : Str, feats : Str, initial : Bool }

	# A lemma the text writes as a name: where, and the forms it takes there (nominatives first).
	Name : { lemma : Str, refs : List(Str), forms : List(Str), count : U64, nominative : Bool }

	Text : { refs : List(Str), ref_of : Dict(Str, Str), prose : Dict(Str, Str), tokens : List(Token), names : List(Name) }

	# The work of `units` (units.jsonl) and `conllu` (output.conllu).
	read : Str, Str -> Text
	read = |units, conllu| {
		var $refs = []
		var $ref_of = Dict.empty()
		var $prose = Dict.empty()
		for line in Str.split_on(units, "\n") {
			if Str.trim(line) != "" {
				unit : Try({ ref : Str, prose : Str, tokens : List(Str) }, _)
				unit = Json.parse(line)
				match unit {
					Ok(u) => {
						$refs = List.append($refs, u.ref)
						$prose = Dict.insert($prose, u.ref, u.prose)
						for t in u.tokens {
							$ref_of = Dict.insert($ref_of, t, u.ref)
						}
					}
					Err(_) => {}
				}
			}
		}
		tokens = rows(conllu)
		{ refs: $refs, ref_of: $ref_of, prose: $prose, tokens, names: names(tokens, $ref_of, $refs) }
	}

	# The Greek of `ref` (its tokens' forms).
	greek_at : Text, Str -> Str
	greek_at = |text, ref| Str.join_with(List.keep_oks(text.tokens, |t| if Dict.get(text.ref_of, t.tid) == Ok(ref) Ok(t.form) else Err(Other)), " ")
}

rows : Str -> List(Work.Token)
rows = |conllu| {
	var $out = []
	var $first = Bool.True
	var $after_stop = Bool.False
	for line in Str.split_on(conllu, "\n") {
		if Str.trim(line) == "" {
			$first = Bool.True
		} else if !Str.starts_with(line, "#") {
			match Str.split_on(line, "\t") {
				[_, form, lemma, _, _, feats, _, _, _, misc, ..] => {
					tid = List.first(Str.split_on(misc, "|")) ?? ""
					initial = $first or $after_stop
					$out = List.append($out, { tid, form, lemma, feats, initial })
					$first = Bool.False
					$after_stop = List.contains([".", ";", "·", ";", "?", "!", ":", "\"", "“", "‘", "«", "—"], form)
				}
				_ => {}
			}
		}
	}
	$out
}

names : List(Work.Token), Dict(Str, Str), List(Str) -> List(Work.Name)
names = |tokens, ref_of, order| {
	var $found = Dict.empty()
	for t in tokens {
		if !t.initial and Greek.is_capital(t.form) and Greek.is_greek(t.lemma) {
			key = Greek.fold(t.lemma)
			match Dict.get(ref_of, t.tid) {
				Ok(ref) => {
					entry = Dict.get($found, key) ?? { lemma: t.lemma, refs: [], forms: [], count: 0, nominative: Bool.False }
					nominative = Str.contains(t.feats, "Case=n")
					forms = if nominative List.prepend(entry.forms, t.form) else List.append(entry.forms, t.form)
					refs = if List.contains(entry.refs, ref) entry.refs else List.append(entry.refs, ref)
					$found = Dict.insert($found, key, { lemma: entry.lemma, refs, forms, count: entry.count + 1, nominative: entry.nominative or nominative })
				}
				Err(_) => {}
			}
		}
	}
	rank = Dict.from_list(List.map_with_index(order, |r, i| (r, i)))
	List.map(
		Dict.values($found),
		|n| { lemma: n.lemma, refs: List.sort_with(n.refs, |a, b| cmp_u64(Dict.get(rank, a) ?? 0, Dict.get(rank, b) ?? 0)), forms: if n.nominative n.forms else List.prepend(n.forms, Greek.capital(n.lemma)), count: n.count, nominative: n.nominative },
	)
}

cmp_u64 : U64, U64 -> [Before, Same, After]
cmp_u64 = |a, b| if a < b Before else if a > b After else Same
