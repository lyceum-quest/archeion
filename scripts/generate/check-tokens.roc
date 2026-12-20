app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst" }
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import Greek
# Checks the tokens of the generated works (each conllu/generated/<work>-<model>/output.conllu, or the folders given)
# for the source artefacts and tagging slips that OGA's automatic annotation makes on them, and fails naming each:
#
#   capitals       a word printed in unaccented capitals (Westcott-Hort opens a book or an inscription so, a title or
#                  rubric may be): OGA cannot analyse it. Give it its polytonic form, lemma and tags.
#   speaker label  a sentence of one capitalised word (ΣΩ .): a dialogue's change of speaker, which fix-tokens folds into
#                  `# speaker =` on the sentences it introduces.
#   bare lemma     a lemma with no accent or breathing, or ending in σ (αρχη, ιησουσ): OGA's guess at a form it did not
#                  know.
#   mixed case     a capital inside a lower-case word (σκοποῦΜΕΝ), or a digit (⁷κατέβην): a source artefact.
#   verb as noun   a token tagged as a noun or adjective with a case, whose lemma is a verb in 95% of its 5 or more
#                  tokens across the works: ΗΝ (ἦν) as "εἰμί, nominative".
#   verb case      a verb with a case that is not a participle.
#   pos            the part of speech (column 4) disagrees with the tag's first letter (column 5).
#   loose          an ExD or APOS relation hung on a punctuation mark that is not itself a coordination or apposition
#                  (AGDT hangs what coordinated members share on the comma that joins them).
#   stray letter   a lone consonant (κ, a crasis whose coronis was lost: κ ἀγώ for κἀγώ; γ; Κ ἂν for κἂν).
#   roots          a sentence without exactly one root (named on its first token), which the preload refuses.
#   lemma          a lemma that does not fit its form at all (πεπληροφορημένων as βεβαίως): see Greek.lemma_fits.
Token : { work : Str, sentence : Str, id : Str, form : Str, lemma : Str, upos : Str, xpos : Str, feats : Str, head : Str, deprel : Str, label : Bool, loose : Bool, roots : Bool }

main! = |args| {
	dirs = match List.map(List.drop_first(args, 1), OsStr.display) {
		[] => works!("conllu/generated")?
		given => given
	}
	var $tokens = []
	for dir in dirs {
		text = Str.replace_each(Path.read_utf8!(Path.utf8("${dir}/output.conllu"))?, "\r\n", "\n")
		$tokens = List.concat($tokens, parse(dir, text))
	}
	verbs = verb_lemmas($tokens)
	var $failed = 0
	for t in $tokens {
		for problem in problems(t, verbs) {
			Stderr.line!("${t.work} sentence ${t.sentence} ${t.id} ${t.form} (${t.lemma}, ${t.upos} ${t.feats}, ${t.deprel}): ${problem}")?
			$failed = $failed + 1
		}
	}
	if $failed > 0 {
		Stderr.line!("${U64.to_str($failed)} token problem(s) in ${U64.to_str(List.len(dirs))} work(s).")?
		Err(Exit(1))
	} else {
		Stdout.line!("The tokens of ${U64.to_str(List.len(dirs))} work(s) pass.")
	}
}

works! = |root| {
	var $found = []
	for entry in Path.utf8(root).list!()? {
		if entry.join("output.conllu").exists!()? {
			$found = List.append($found, entry.display())
		}
	}
	Ok(List.sort_with($found, |a, b| compare(Str.to_utf8(a), Str.to_utf8(b))))
}

compare = |a, b| match (a, b) {
	([], []) => Same
	([], _) => Before
	(_, []) => After
	([x, .. as xs], [y, .. as ys]) => if x < y Before else if x > y After else compare(xs, ys)
}

parse : Str, Str -> List(Token)
parse = |work, text| {
	var $out = []
	for block in Str.split_on(Str.trim(text), "\n\n") {
		var $sentence = ""
		var $rows = []
		for line in Str.split_on(Str.trim(block), "\n") {
			if Str.starts_with(line, "# sentence_id = ") {
				$sentence = Str.drop_prefix(line, "# sentence_id = ")
			} else if !Str.starts_with(line, "#") {
				match Str.split_on(line, "\t") {
					[n, form, lemma, upos, xpos, feats, head, deprel, _, misc] => {
						$rows = List.append($rows, { n, form, lemma, upos, xpos, feats, head, deprel, id: List.first(Str.split_on(misc, "|")) ?? "" })
					}
					_ => {}
				}
			}
		}
		words = List.len(List.keep_if($rows, |r| r.upos != "u" and r.upos != "-"))
		roots = List.len(List.keep_if($rows, |r| r.head == "0"))
		first = List.first(List.keep_if(List.map($rows, |r| r.id), |id| Str.starts_with(id, "t_"))) ?? ""
		puncts = List.map(List.keep_if($rows, |r| r.upos == "u" and r.deprel != "COORD" and r.deprel != "APOS"), |r| r.n)
		for r in $rows {
			if Str.starts_with(r.id, "t_") {
				label = words == 1 and r.upos != "u" and Greek.capitals(r.form)
				loose = (r.deprel == "ExD" or r.deprel == "APOS") and r.upos != "u" and List.contains(puncts, r.head)
				$out = List.append($out, { work, sentence: $sentence, id: r.id, form: r.form, lemma: r.lemma, upos: r.upos, xpos: r.xpos, feats: r.feats, head: r.head, deprel: r.deprel, label, loose, roots: roots != 1 and r.id == first })
			}
		}
	}
	$out
}

# Lemmas tagged as verbs in at least 95% of their 5 or more tokens.
verb_lemmas : List(Token) -> Dict(Str, {})
verb_lemmas = |tokens| {
	var $counts = Dict.empty()
	for t in tokens {
		was = Dict.get($counts, t.lemma) ?? { all: 0, verb: 0 }
		$counts = Dict.insert($counts, t.lemma, { all: was.all + 1, verb: was.verb + (if t.upos == "v" 1 else 0) })
	}
	var $verbs = Dict.empty()
	for (lemma, c) in Dict.to_list($counts) {
		if c.all >= 5 and c.verb * 100 >= c.all * 95 {
			$verbs = Dict.insert($verbs, lemma, {})
		}
	}
	$verbs
}

problems : Token, Dict(Str, {}) -> List(Str)
problems = |t, verbs| {
	cased = Str.contains(t.feats, "Case=")
	var $found = []
	if t.label {
		$found = List.append($found, "speaker label")
	} else if Greek.capitals(t.form) {
		$found = List.append($found, "capitals")
	}
	if Greek.bare(t.lemma) {
		$found = List.append($found, "bare lemma")
	}
	if Greek.mixed(t.form) {
		$found = List.append($found, "mixed case")
	}
	if (t.upos == "n" or t.upos == "a") and cased and Dict.contains(verbs, t.lemma) {
		$found = List.append($found, "verb as noun")
	}
	if t.upos == "v" and cased and !Str.contains(t.feats, "Mood=p") {
		$found = List.append($found, "verb case")
	}
	if t.upos != "-" and !Str.starts_with(t.xpos, t.upos) {
		$found = List.append($found, "pos")
	}
	if Greek.stray(t.form) {
		$found = List.append($found, "stray letter")
	}
	if t.upos != "u" and t.upos != "-" and !Greek.lemma_fits(t.form, t.lemma) {
		$found = List.append($found, "lemma")
	}
	if t.roots {
		$found = List.append($found, "roots")
	}
	if t.loose {
		$found = List.append($found, "loose")
	}
	$found
}

