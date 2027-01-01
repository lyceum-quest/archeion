app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.23.0/GNN5tt2gKdX4dhawg4915C4YB193woHFdcCkz31fhGxv.tar.zst" }
import cli.OsStr
import cli.Path
import cli.Stdout
import Greek
# kai run fix-tokens -- <conllu/generated/work-model>...: corrects a generated work in place (output.conllu and
# units.jsonl), for what check-tokens finds. It can be run again: a second run changes nothing.
#
# 1. conllu/corrections/<work-model>.tsv, if there is one, corrects tokens. Tab-separated, `#` lines are comments:
#
#        token  form  lemma  upos  xpos  feats  head  deprel  gloss  note
#
#    `token` is a token's ID (t_N), or `lemma:<lemma>` for every token with that lemma. `=` keeps a field. `head` is
#    the ID of the head token in the same sentence (t_N or e_N), or 0. `form` DELETE removes the token (its
#    dependents go to its head, or to `head` if one is given: the word a split word is joined into; it leaves its
#    passage in units.jsonl). `note` says why, for the reviewer.
#    A sentence whose forms change gets its `# text` again.
# 2. Glosses read as English: the pronoun I is a capital ("i-say" was "i say" in the reader), and the address particle
#    ὦ glossed o or O is "O (in address)" (a lone lowercase "o" read as a letter; a recording of Lyceum, 2026-12-19).
#    Crases whose coronis the source lost are joined (κ ἀγὼ → κἀγὼ), and an elision mark the source split off as a
#    word of its own (Euripides: τέκν ’, which OGA tags as a word, not punctuation) rejoins its word as ʼ (τέκνʼ).
# 3. A dialogue's speaker labels, sentences of one word in capitals (`ΣΩ .`, which OGA keeps from the edition), are
#    folded into the sentences they introduce as `# speaker = ΣΩ` and `# speaker_name = Socrates` (the label's
#    gloss), and leave their passages; the sentences are numbered again. A sentence left with no tokens of its own (an
#    edition's apparatus, deleted word by word) goes too.
# 4. A sentence's translation does not open with its own speaker's name, which `# speaker_name` gives, and
#    conllu/corrections/<work-model>.translations.tsv, if there is one, corrects translations. Tab-separated, `#` lines
#    are comments:
#
#        at  field  was  now  note
#
#    `at` is a token's ID (t_N), for the translation of the sentence holding it, or a passage's ref, for the passage's in
#    units.jsonl. `field` is `prose` or `literal`. `was` is the text replaced (its first occurrence), or `*` for all of
#    it. `now` is the new text; for a passage, `=` with `*` joins its sentences' translations as corrected, naming each
#    speaker who takes over. A row whose text is no longer there is named, and changes nothing.
Row : List(Str)
Block : { blank : U64, comments : List(Str), rows : List(Row) }
TextFix : { at : Str, field : Str, was : Str, now : Str }
Unit : { label : Str, literal : Str, prose : Str, ref : Str, tokens : List(Str) }
Fix : { form : Str, lemma : Str, upos : Str, xpos : Str, feats : Str, head : Str, deprel : Str, gloss : Str }

main! = |args| {
	for dir in List.map(args, OsStr.display) {
		fix_work!(dir)?
	}
	Ok({})
}

fix_work! = |dir| {
	name = List.last(Str.split_on(dir, "/")) ?? dir
	output = Path.read_utf8!(Path.utf8("${dir}/output.conllu"))?
	corrections_file = Path.utf8("conllu/corrections/${name}.tsv")
	fixes = if Path.exists!(corrections_file) ?? Bool.False parse_fixes(Path.read_utf8!(corrections_file)?) else { tokens: Dict.empty(), lemmas: Dict.empty() }
	parsed = parse_text(output)
	blocks = parsed.blocks
	var $corrected = []
	var $removed = []
	var $changed = 0
	for block in blocks {
		fixed = fix_block(block, fixes)?
		if fixed.changed {
			$changed = $changed + 1
		}
		$removed = List.concat($removed, fixed.deleted)
		$corrected = List.append($corrected, fixed.block)
	}
	kept = List.keep_if($corrected, |block| List.any(block.rows, |r| Str.starts_with(row_id(r), "t_")))
	occupied = List.map_with_index(kept, |block, i| if i == 0 { ..block, blank: (List.first($corrected) ?? block).blank } else block)
	folded = fold_speakers(occupied)
	all_removed = List.concat($removed, folded.removed)
	numbered = if folded.labels > 0 or List.len(occupied) != List.len($corrected) renumber(folded.blocks) else folded.blocks
	translations_file = Path.utf8("conllu/corrections/${name}.translations.tsv")
	text_fixes = if Path.exists!(translations_file) ?? Bool.False parse_text_fixes(Path.read_utf8!(translations_file)?) else []
	told = List.map(numbered, |block| fix_sentence(block, text_fixes))
	text = render_text(told, parsed.trailing)
	if text != output {
		Path.write_utf8!(Path.utf8("${dir}/output.conllu"), text)?
	}
	units = Path.read_utf8!(Path.utf8("${dir}/units.jsonl"))?
	new_units = fix_units(drop_tokens(units, all_removed), told, text_fixes)?
	if new_units != units {
		Path.write_utf8!(Path.utf8("${dir}/units.jsonl"), new_units)?
	}
	Stdout.line!("${dir}: ${U64.to_str($changed)} sentence(s) corrected, ${U64.to_str(List.len($removed))} token(s) deleted, ${U64.to_str(folded.labels)} speaker label(s) folded")?
	for fix in text_fixes {
		if !text_fix_holds(fix, told, new_units) {
			Stdout.line!("${dir}: the translation at ${fix.at} (${fix.field}) no longer reads \"${fix.was}\"")?
		}
	}
	Ok({})
}

# ---------- translations ----------

parse_text_fixes : Str -> List(TextFix)
parse_text_fixes = |text| {
	var $fixes = []
	for line in Str.split_on(Str.replace_each(text, "\r\n", "\n"), "\n") {
		if !Str.starts_with(line, "#") {
			match Str.split_on(line, "\t") {
				[at, field, was, now, ..] if at != "at" => {
					$fixes = List.append($fixes, { at, field, was, now })
				}
				_ => {}
			}
		}
	}
	$fixes
}

# The text with one correction made. A correction already made changes nothing, also where the new text holds the old.
fix_text : Str, TextFix -> Str
fix_text = |text, fix| if fix.was == "*" {
	fix.now
} else if Str.contains(fix.now, fix.was) and Str.contains(text, fix.now) {
	text
} else {
	match Str.split_on(text, fix.was) {
		[before, .. as rest] if !List.is_empty(rest) => "${before}${fix.now}${Str.join_with(rest, fix.was)}"
		_ => text
	}
}

comment_value : Block, Str -> Str
comment_value = |block, key| {
	prefix = "# ${key} = "
	match List.keep_if(block.comments, |c| Str.starts_with(c, prefix)) {
		[c, ..] => Str.drop_prefix(c, prefix)
		[] => ""
	}
}

fix_sentence : Block, List(TextFix) -> Block
fix_sentence = |block, fixes| {
	speaker = comment_value(block, "speaker_name")
	mine = List.keep_if(fixes, |f| Str.starts_with(f.at, "t_") and List.any(block.rows, |r| row_id(r) == f.at))
	comments = List.map(block.comments, |c| {
		spoken = if speaker != "" and Str.starts_with(c, "# prose_translation = ${speaker}: ") "# prose_translation = ${Str.drop_prefix(c, "# prose_translation = ${speaker}: ")}" else c
		var $c = spoken
		for fix in mine {
			prefix = "# ${fix.field}_translation = "
			if Str.starts_with($c, prefix) {
				$c = "${prefix}${fix_text(Str.drop_prefix($c, prefix), fix)}"
			}
		}
		$c
	})
	{ ..block, comments }
}

# The sentences a passage has tokens in, in order, and the speaker of the one before its first.
passage_sentences : Unit, List(Block) -> { sentences : List(Block), before : Str }
passage_sentences = |unit, blocks| {
	var $found = []
	var $before = ""
	var $last = ""
	for block in blocks {
		if List.any(block.rows, |r| List.contains(unit.tokens, row_id(r))) {
			if List.is_empty($found) {
				$before = $last
			}
			$found = List.append($found, block)
		}
		$last = comment_value(block, "speaker_name")
	}
	{ sentences: $found, before: $before }
}

joined : Unit, List(Block), Str -> Str
joined = |unit, blocks, field| {
	found = passage_sentences(unit, blocks)
	var $speaker = found.before
	var $parts = []
	for sentence in found.sentences {
		translation = comment_value(sentence, "${field}_translation")
		speaker = comment_value(sentence, "speaker_name")
		if translation != "" {
			$parts = List.append($parts, if field == "prose" and speaker != "" and speaker != $speaker "${speaker}: ${translation}" else translation)
			$speaker = speaker
		}
	}
	Str.join_with($parts, " ")
}

fix_units = |units, blocks, fixes| if List.is_empty(fixes) Ok(units) else {
	var $lines = []
	for line in Str.split_on(units, "\n") {
		if Str.trim(line) == "" {
			$lines = List.append($lines, line)
		} else {
			unit : Unit
			unit = Json.parse(line)?
			mine = List.keep_if(fixes, |f| f.at == unit.ref)
			var $unit = unit
			for fix in mine {
				change = |old| if fix.was == "*" and fix.now == "=" joined(unit, blocks, fix.field) else fix_text(old, fix)
				$unit = if fix.field == "literal" { ..$unit, literal: change($unit.literal) } else { ..$unit, prose: change($unit.prose) }
			}
			$lines = List.append($lines, if $unit == unit line else Json.to_str_try($unit)?)
		}
	}
	Ok(Str.join_with($lines, "\n"))
}

# Whether a correction is in the text, so that a row gone stale (the work regenerated, the row mistyped) is named.
text_fix_holds : TextFix, List(Block), Str -> Bool
text_fix_holds = |fix, blocks, units| if fix.was == "*" Bool.True else {
	if Str.starts_with(fix.at, "t_") {
		List.any(blocks, |b| List.any(b.comments, |c| Str.starts_with(c, "# ${fix.field}_translation = ") and Str.contains(c, fix.now)) and List.any(b.rows, |r| row_id(r) == fix.at))
	} else {
		quoted = Str.replace_each(fix.now, "\"", "\\\"")
		List.any(Str.split_on(units, "\n"), |line| Str.contains(line, "\"ref\":\"${fix.at}\"") and Str.contains(line, quoted))
	}
}

parse_fixes = |text| {
	var $tokens = Dict.empty()
	var $lemmas = Dict.empty()
	for line in Str.split_on(Str.replace_each(text, "\r\n", "\n"), "\n") {
		if !Str.starts_with(line, "#") and Str.trim(line) != "" {
			match Str.split_on(line, "\t") {
				[token, form, lemma, upos, xpos, feats, head, deprel, gloss, ..] => {
					fix = { form, lemma, upos, xpos, feats, head, deprel, gloss }
					if Str.starts_with(token, "lemma:") {
						$lemmas = Dict.insert($lemmas, Str.drop_prefix(token, "lemma:"), lemma)
					} else if token != "token" {
						$tokens = Dict.insert($tokens, token, fix)
					}
				}
				_ => {}
			}
		}
	}
	{ tokens: $tokens, lemmas: $lemmas }
}

# Sentences, each with the number of blank lines before it, and the blank lines after the last: rendering them gives
# the file back unchanged.
parse_text : Str -> { blocks : List(Block), trailing : U64 }
parse_text = |text| {
	var $blocks = []
	var $blank = 0
	var $comments = []
	var $rows = []
	var $open = Bool.False
	for line in Str.split_on(text, "\n") {
		if Str.trim(line) == "" {
			if $open {
				$blocks = List.append($blocks, { blank: $blank, comments: $comments, rows: $rows })
				$blank = 0
				$comments = []
				$rows = []
				$open = Bool.False
			}
			$blank = $blank + 1
		} else {
			$open = Bool.True
			if Str.starts_with(line, "#") {
				$comments = List.append($comments, line)
			} else {
				$rows = List.append($rows, Str.split_on(line, "\t"))
			}
		}
	}
	if $open {
		$blocks = List.append($blocks, { blank: $blank, comments: $comments, rows: $rows })
		{ blocks: $blocks, trailing: 0 }
	} else {
		{ blocks: $blocks, trailing: $blank }
	}
}

render_text : List(Block), U64 -> Str
render_text = |blocks, trailing| {
	var $lines = []
	for block in blocks {
		$lines = List.concat($lines, List.repeat("", block.blank))
		$lines = List.concat($lines, List.concat(block.comments, List.map(block.rows, |r| Str.join_with(r, "\t"))))
	}
	Str.join_with(List.concat($lines, List.repeat("", trailing)), "\n")
}

col : Row, U64 -> Str
col = |row, i| List.get(row, i) ?? ""

row_id : Row -> Str
row_id = |row| List.first(Str.split_on(col(row, 9), "|")) ?? ""

keep : Str, Str -> Str
keep = |new, old| if new == "=" or new == "" old else new

set_gloss : Str, Str -> Str
set_gloss = |misc, gloss| if gloss == "=" or gloss == "" misc else {
	parts = Str.split_on(misc, "|")
	others = List.keep_if(List.drop_first(parts, 1), |p| !Str.starts_with(p, "gloss="))
	Str.join_with(List.concat([List.first(parts) ?? "", "gloss=${gloss}"], others), "|")
}

fix_block = |block, fixes| {
	ids = Dict.from_list(List.map(block.rows, |r| (row_id(r), col(r, 0))))
	var $rows = []
	var $deleted = []
	var $changed = Bool.False
	for row in block.rows {
		lemma_fixed = match Dict.get(fixes.lemmas, col(row, 2)) {
			Ok(lemma) => put(row, 2, lemma)
			Err(_) => row
		}
		match Dict.get(fixes.tokens, row_id(row)) {
			Ok(fix) => {
				if fix.form == "DELETE" {
					heir = if fix.head == "=" or fix.head == "" col(row, 6) else if fix.head == "0" "0" else Dict.get(ids, fix.head) ? |_| UnknownHead(row_id(row), fix.head)
					$deleted = List.append($deleted, (col(row, 0), heir, row_id(row)))
					$rows = List.append($rows, row)
				} else {
					head = if fix.head == "=" or fix.head == "" col(row, 6) else if fix.head == "0" "0" else Dict.get(ids, fix.head) ? |_| UnknownHead(row_id(row), fix.head)
					$rows = List.append($rows, [col(row, 0), keep(fix.form, col(row, 1)), keep(fix.lemma, col(lemma_fixed, 2)), keep(fix.upos, col(row, 3)), keep(fix.xpos, col(row, 4)), keep(fix.feats, col(row, 5)), head, keep(fix.deprel, col(row, 7)), col(row, 8), set_gloss(col(row, 9), fix.gloss)])
				}
			}
			Err(_) => {
				$rows = List.append($rows, lemma_fixed)
			}
		}
	}
	$rows = List.map($rows, english_gloss)
	merged = crasis($rows, List.map($deleted, |(n, _, _)| n))
	elided = elide(merged.rows, List.concat(List.map($deleted, |(n, _, _)| n), List.map(merged.deleted, |(n, _, _)| n)))
	all_deleted = List.concat(List.concat($deleted, merged.deleted), elided.deleted)
	rows = if List.is_empty(all_deleted) elided.rows else delete_rows(elided.rows, all_deleted)
	if rows != block.rows {
		$changed = Bool.True
	}
	forms_changed = List.map(rows, |r| col(r, 1)) != List.map(block.rows, |r| col(r, 1))
	comments = if forms_changed List.map(block.comments, |c| if Str.starts_with(c, "# text = ") "# text = ${Str.join_with(List.map(rows, |r| col(r, 1)), " ")}" else c) else block.comments
	Ok({ block: { ..block, comments, rows }, deleted: List.map(all_deleted, |(_, _, id)| id), changed: $changed })
}

# Removes the deleted rows, numbers the rest again, and hangs a deleted row's dependents on its head.
delete_rows = |rows, deleted| {
	gone = List.map(deleted, |(n, _, _)| n)
	heads = Dict.from_list(List.map(deleted, |(n, head, _)| (n, head)))
	var $numbers = Dict.empty()
	var $next = 1
	for r in rows {
		if !List.contains(gone, col(r, 0)) {
			$numbers = Dict.insert($numbers, col(r, 0), U64.to_str($next))
			$next = $next + 1
		}
	}
	resolve = |head| {
		var $h = head
		var $steps = 0
		while List.contains(gone, $h) and $steps < 100 {
			$h = Dict.get(heads, $h) ?? "0"
			$steps = $steps + 1
		}
		if $h == "0" "0" else Dict.get($numbers, $h) ?? "0"
	}
	kept = List.keep_if(rows, |r| !List.contains(gone, col(r, 0)))
	# A deleted root leaves its dependents without a head: the sentence's remaining root takes them, or else the
	# first predicate among them (or the first word) becomes the root and takes the rest.
	orphans = List.keep_if(kept, |r| col(r, 6) != "0" and resolve(col(r, 6)) == "0")
	heir = match List.keep_if(kept, |r| col(r, 6) == "0") {
		[root, ..] => Dict.get($numbers, col(root, 0)) ?? "0"
		[] => {
			chosen = match List.keep_if(orphans, |r| Str.starts_with(col(r, 7), "PRED")) {
				[first, ..] => Ok(first)
				[] => List.first(List.keep_if(orphans, |r| col(r, 3) != "u"))
			}
			match chosen {
				Ok(r) => Dict.get($numbers, col(r, 0)) ?? "0"
				Err(_) => match orphans {
					[first, ..] => Dict.get($numbers, col(first, 0)) ?? "0"
					[] => "0"
				}
			}
		}
	}
	List.map(kept, |r| {
		n = Dict.get($numbers, col(r, 0)) ?? col(r, 0)
		head = resolve(col(r, 6))
		put(put(r, 0, n), 6, if col(r, 6) != "0" and head == "0" and n != heir heir else head)
	})
}

is_label : Block -> Bool
is_label = |block| {
	words = List.keep_if(block.rows, |r| col(r, 3) != "u" and col(r, 3) != "-")
	match words {
		[word] => Greek.capitals(col(word, 1))
		_ => Bool.False
	}
}

label_name : Row -> Str
label_name = |row| {
	gloss = List.first(List.keep_if(Str.split_on(col(row, 9), "|"), |p| Str.starts_with(p, "gloss="))) ?? ""
	Str.trim(Str.replace_each(Str.replace_each(Str.replace_each(Str.drop_prefix(gloss, "gloss="), ":", ""), "-", " "), ".", ""))
}

fold_speakers = |blocks| {
	var $out = []
	var $removed = []
	var $labels = 0
	var $speaker = ""
	var $name = ""
	for block in blocks {
		if is_label(block) {
			word = List.first(List.keep_if(block.rows, |r| col(r, 3) != "u" and col(r, 3) != "-")) ?? []
			$speaker = col(word, 1)
			$name = label_name(word)
			$labels = $labels + 1
			$removed = List.concat($removed, List.keep_if(List.map(block.rows, row_id), |id| Str.starts_with(id, "t_")))
		} else if $speaker != "" {
			others = List.keep_if(block.comments, |c| !Str.starts_with(c, "# speaker = ") and !Str.starts_with(c, "# speaker_name = "))
			speaker_lines = ["# speaker = ${$speaker}", "# speaker_name = ${$name}"]
			comments = match others {
				[first, .. as rest] if Str.starts_with(first, "# text = ") => List.concat(List.concat([first], speaker_lines), rest)
				_ => List.concat(speaker_lines, others)
			}
			$out = List.append($out, { ..block, comments })
		} else {
			$out = List.append($out, block)
		}
	}
	{ blocks: $out, removed: $removed, labels: $labels }
}

renumber = |blocks| {
	var $out = []
	var $i = 1
	for block in blocks {
		comments = List.map(block.comments, |c| if Str.starts_with(c, "# sentence_id = ") "# sentence_id = ${U64.to_str($i)}" else c)
		$out = List.append($out, { ..block, comments })
		$i = $i + 1
	}
	$out
}

# units.jsonl without the removed token IDs; a passage left with no tokens goes.
drop_tokens = |units, removed| if List.is_empty(removed) units else {
	gone = Dict.from_list(List.map(removed, |id| (id, {})))
	var $lines = []
	for line in Str.split_on(units, "\n") {
		match Str.split_on(line, "\"tokens\":[") {
			[before, after] => {
				match Str.split_on(after, "]") {
					[list, .. as rest] => {
						kept = List.keep_if(Str.split_on(list, ","), |quoted| !Dict.contains(gone, Str.replace_each(quoted, "\"", "")))
						if !List.is_empty(kept) {
							$lines = List.append($lines, "${before}\"tokens\":[${Str.join_with(kept, ",")}]${Str.join_with(rest, "]")}")
						}
					}
					_ => {
						$lines = List.append($lines, line)
					}
				}
			}
			_ => {
				$lines = List.append($lines, line)
			}
		}
	}
	Str.join_with($lines, "\n")
}

english_gloss : Row -> Row
english_gloss = |row| {
	misc = col(row, 9)
	var $old = ""
	var $has = Bool.False
	for part in Str.split_on(misc, "|") {
		if Str.starts_with(part, "gloss=") {
			$old = Str.drop_prefix(part, "gloss=")
			$has = Bool.True
		}
	}
	if !$has {
		row
	} else {
		new = if col(row, 2) == "ὦ" and ($old == "o" or $old == "O") "O-(in-address)" else Str.join_with(List.map(Str.split_on($old, "-"), |w| if w == "i" "I" else w), "-")
		if new == $old row else put(row, 9, set_gloss(misc, new))
	}
}

put : Row, U64, Str -> Row
put = |row, i, value| List.map_with_index(row, |x, j| if j == i value else x)

# A crasis whose coronis the source lost: a lone κ or τ before a word that starts with a smoothly breathed vowel
# (κ ἀγὼ, τ ἀληθῆ), or a lone χ, θ or πρ before any vowel (χ ὤταν, θ οἰμάτιον, πρ οὐσχόμην: καί or the article
# before a rough breathing, πρό), becomes that word (κἀγὼ, τἀληθῆ, χὤταν, θοἰμάτιον, προὐσχόμην), keeping its lemma
# and tags (κ ἂν becomes κἂν, lemma κἄν); the lone letter goes.
crasis = |rows, deleted| {
	var $out = []
	var $gone = []
	var $i = 0
	n = List.len(rows)
	while $i < n {
		row = List.get(rows, $i) ?? []
		next = List.get(rows, $i + 1) ?? []
		smooth_crasis = List.contains(["κ", "Κ", "τ", "Τ"], col(row, 1)) and Greek.smooth(col(next, 1))
		aspirate_crasis = List.contains(["χ", "Χ", "θ", "Θ", "πρ", "Πρ"], col(row, 1)) and Greek.vowel_start(col(next, 1))
		if (smooth_crasis or aspirate_crasis) and !List.contains(deleted, col(row, 0)) and !List.contains(deleted, col(next, 0)) {
			form = "${col(row, 1)}${col(next, 1)}"
			lemma = if (col(row, 1) == "κ" or col(row, 1) == "Κ") and col(next, 2) == "ἄν" "κἄν" else col(next, 2)
			$gone = List.append($gone, (col(row, 0), col(row, 6), row_id(row)))
			$out = List.append($out, row)
			$out = List.append($out, put(put(next, 1, form), 2, lemma))
			$i = $i + 2
		} else {
			$out = List.append($out, row)
			$i = $i + 1
		}
	}
	{ rows: $out, deleted: $gone }
}

# An elision mark the source split off (Euripides' "τέκν ’"), which OGA tags as a word rather than punctuation:
# it rejoins the word before it as ʼ, the mark the other works use, and goes. A quotation mark (tagged u) stays.
elide = |rows, deleted| {
	var $out = []
	var $gone = []
	for row in rows {
		mark = col(row, 1) == "’" or col(row, 1) == "ʼ" or col(row, 1) == "'"
		previous = List.last($out) ?? []
		if mark and col(row, 3) != "u" and !List.contains(deleted, col(row, 0)) and previous != [] and !List.contains(deleted, col(previous, 0)) and col(previous, 3) != "u" and !Str.ends_with(col(previous, 1), "ʼ") {
			$out = List.append(List.drop_last($out, 1), put(previous, 1, "${col(previous, 1)}ʼ"))
			$gone = List.append($gone, (col(row, 0), col(row, 6), row_id(row)))
		} else {
			$out = List.append($out, row)
		}
	}
	{ rows: $out, deleted: $gone }
}
