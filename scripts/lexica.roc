app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.23.0/GNN5tt2gKdX4dhawg4915C4YB193woHFdcCkz31fhGxv.tar.zst" }

import cli.Cmd
import cli.Env
import cli.OsStr
import cli.Path
import cli.Stdout
import Lexicon
import LyceumWebsite

# Builds the Lyceum reader's dictionary and morphology databases from CC BY-SA sources, in the schemas of
# db/schemas/lsj.md and db/schemas/morph.md, into ARCHEION_RELEASE_DIR/lexica/ (default /var/tmp/archeion-releases):
#   fetch  downloads the Perseus LSJ (PerseusDL/lexica at a pinned commit, CC BY-SA 4.0) into data/lexica/lsj/
#          (git-ignored).
#   lsj    writes lsj.db: `definitions` holds every English gloss (<tr>) of each LSJ headword, in the entry's order;
#          `shortdefs` its first senses (the first gloss of each top-level sense, up to four), or for an entry with no
#          gloss its text cut short, or the meaning of the entry a bare cross-reference names ("v. εἴδω"); led by the
#          LSJ gloss closest to how the generated works (conllu/generated) gloss the lemma (Lexicon.corpus_short).
#   morph  writes morph.db from Opera Graeca Adnotata v0.2.0's CoNLL-U (CC BY-SA 4.0; ../OGA, see AGENTS.md): one row
#          per form, lemma and tag OGA gives a word, leaving out an analysis under 5% of its form's tokens and a lemma
#          under 1% of its lookup key's, most frequent first, with the lemma's short definition from lsj.db.
# Lemmas and forms are normalized as the Lyceum website looks them up (normalizeGreek in its internal/db/morph.go).
# Roc parses the sources and merges the LSJ's homographs; sqlite3 counts, joins and orders morph.db's rows.
# Usage: roc scripts/lexica.roc fetch | lsj | morph
lexica_commit = "1c34cdf756c63cf37db61bd366d733431dbd7aa0"
lsj_dir = "data/lexica/lsj"
oga_dir = "../OGA/opera_graeca_adnotata_v0.2.0/workspace/conllu"
generated_dir = "conllu/generated"

main! = |args| {
	releases = if setting!("ARCHEION_RELEASE_DIR") == "" "/var/tmp/archeion-releases" else setting!("ARCHEION_RELEASE_DIR")
	out = "${releases}/lexica"
	match List.map(args, OsStr.display) {
		["fetch"] => fetch!()
		["lsj"] => lsj!(out)
		["morph"] => morph!(out)
		_ => Err(Lexica("Usage: lexica fetch | lsj | morph"))
	}
}

lsj_files = List.map([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27], |n| "grc.lsj.perseus-eng${U64.to_str(n)}.xml")

fetch! = || {
	_ = run!("mkdir", ["-p", "--", lsj_dir])?
	for file in lsj_files {
		path = "${lsj_dir}/${file}"
		if !(Path.exists!(Path.utf8(path)) ?? Bool.False) {
			_ = run!("curl", ["-fsSL", "-o", path, "https://raw.githubusercontent.com/PerseusDL/lexica/${lexica_commit}/CTS_XML_TEI/perseus/pdllex/grc/lsj/${file}"])?
			{}
		}
	}
	Stdout.line!("${lsj_dir}: the Perseus LSJ at PerseusDL/lexica ${lexica_commit}")
}

lsj! = |out| {
	var $entries = []
	for file in lsj_files {
		xml = Path.read_utf8!(Path.utf8("${lsj_dir}/${file}")) ? |_| Lexica("${lsj_dir}/${file} is missing; run `kai run lexica-sources`")
		$entries = List.concat($entries, Lexicon.entries(xml))
	}
	glossed = glosses!(generated_dir)?
	headwords = Lexicon.headwords($entries, Lexicon.usage(glossed))
	rows = List.map_with_index(headwords, |h, i| {
		values = List.map([h.lemma, h.lemma_normalized, h.definitions, h.short], Lexicon.sql_text)
		"INSERT INTO headwords VALUES (${U64.to_str(i + 1)}, ${Str.join_with(values, ", ")});"
	})
	before =
		\\CREATE TABLE definitions (
		\\	id INTEGER PRIMARY KEY,
		\\	lemma TEXT NOT NULL,
		\\	lemma_normalized TEXT NOT NULL,
		\\	definitions TEXT NOT NULL
		\\);
		\\CREATE TABLE shortdefs (
		\\	lemma TEXT PRIMARY KEY,
		\\	lemma_normalized TEXT NOT NULL,
		\\	definition TEXT NOT NULL
		\\);
		\\CREATE TEMP TABLE headwords (id INTEGER PRIMARY KEY, lemma TEXT, lemma_normalized TEXT, definitions TEXT, short TEXT);
	after =
		\\INSERT INTO definitions SELECT id, lemma, lemma_normalized, definitions FROM headwords ORDER BY id;
		\\INSERT INTO shortdefs SELECT lemma, lemma_normalized, short FROM headwords ORDER BY id;
		\\CREATE INDEX idx_def_lemma ON definitions(lemma);
		\\CREATE INDEX idx_def_normalized ON definitions(lemma_normalized);
		\\CREATE INDEX idx_shortdef_normalized ON shortdefs(lemma_normalized);
	_ = write_db!("${out}/lsj.db", before, rows, [], after)?
	resolved = List.len(List.keep_if(headwords, |h| h.resolved))
	reordered = List.len(List.keep_if(headwords, |h| h.reordered))
	Stdout.line!("wrote ${out}/lsj.db: ${U64.to_str(List.len($entries))} LSJ entries, ${U64.to_str(List.len(headwords))} headwords (${U64.to_str(resolved)} cross-references resolved; ${U64.to_str(reordered)} short definitions led by the sense ${U64.to_str(List.len(glossed))} glossed tokens of the generated works use)")
}

morph! = |out| {
	lsj_db = "${out}/lsj.db"
	_ = if Path.exists!(Path.utf8(lsj_db)) ?? Bool.False Ok({}) else Err(Lexica("${lsj_db} is missing; run `kai run build-lsj` first"))?
	listed = Path.list!(Path.utf8(oga_dir)) ? |_| Lexica("${oga_dir} is missing (see AGENTS.md)")
	files = List.sort_with(List.keep_if(List.map(listed, |p| p.display()), |p| Str.ends_with(p, ".conllu")), compare)
	scratch = run!("mktemp", ["-d", "/tmp/archeion-morph.XXXXXXXXXX"])?
	# Each file's distinct analyses with their counts, as tab-separated rows for sqlite3 to sum.
	var $imports = []
	var $pending = []
	var $tags = Dict.empty()
	var $tokens = 0
	for file in files {
		var $counts = Dict.empty()
		for line in Str.split_on(Path.read_utf8!(Path.utf8(file))?, "\n") {
			match Str.split_on(line, "\t") {
				[id, form, lemma, upos, xpos, _, _, _, _, _] => {
					if word(id, form, lemma, upos, xpos) {
						key = "${form}\t${Lexicon.strip_digits(lemma)}\t${xpos}"
						$counts = Dict.insert($counts, key, (Dict.get($counts, key) ?? 0) + 1)
						$tokens = $tokens + 1
					}
				}
				_ => {}
			}
		}
		for (key, n) in Dict.to_list($counts) {
			match Str.split_on(key, "\t") {
				[form, lemma, xpos] => {
					if !Dict.contains($tags, xpos) {
						$tags = Dict.insert($tags, xpos, {})
					}
					$pending = List.append($pending, "${form}\t${Lexicon.normalize(form)}\t${lemma}\t${Lexicon.normalize(lemma)}\t${xpos}\t${U64.to_str(n)}")
				}
				_ => {}
			}
		}
		if List.len($pending) >= 500000 {
			path = "${scratch}/tokens-${U64.to_str(List.len($imports) + 1)}.tsv"
			Path.write_utf8!(Path.utf8(path), "${Str.join_with($pending, "\n")}\n")?
			$imports = List.append($imports, ".import ${path} tokens")
			$pending = []
		}
	}
	last = "${scratch}/tokens-${U64.to_str(List.len($imports) + 1)}.tsv"
	Path.write_utf8!(Path.utf8(last), "${Str.join_with($pending, "\n")}\n")?
	tag_rows = List.map(Dict.keys($tags), |xpos| {
		a = Lexicon.analysis(xpos)
		Str.join_with([xpos, a.pos, a.morphology, a.tense, a.voice, a.mood, a.person, a.number, a.case_name, a.gender, a.degree], "\t")
	})
	Path.write_utf8!(Path.utf8("${scratch}/tags.tsv"), "${Str.join_with(tag_rows, "\n")}\n")?
	commands = List.concat(List.concat([".mode tabs"], List.append($imports, ".import ${last} tokens")), [".import ${scratch}/tags.tsv tags", ".mode list"])
	before =
		\\CREATE TABLE morphology (
		\\	id INTEGER PRIMARY KEY,
		\\	form TEXT NOT NULL,
		\\	form_normalized TEXT NOT NULL,
		\\	lemma TEXT NOT NULL,
		\\	definition TEXT,
		\\	pos TEXT,
		\\	morphology TEXT,
		\\	tense TEXT,
		\\	voice TEXT,
		\\	mood TEXT,
		\\	person TEXT,
		\\	number TEXT,
		\\	case_name TEXT,
		\\	gender TEXT,
		\\	degree TEXT
		\\);
		\\CREATE TEMP TABLE tokens (form TEXT, form_normalized TEXT, lemma TEXT, lemma_normalized TEXT, xpos TEXT, n INTEGER);
		\\CREATE TEMP TABLE tags (xpos TEXT PRIMARY KEY, pos TEXT, morphology TEXT, tense TEXT, voice TEXT, mood TEXT, person TEXT, number TEXT, case_name TEXT, gender TEXT, degree TEXT);
	# Rows are ordered by lookup key, then most frequent first, so the website's LIMIT 20 keeps the likeliest analyses.
	# The short definition is the lemma's, or else the first headword's with its lookup key.
	# A lemma under 1% of its lookup key's tokens is left out of that key: the website scores the analyses of a key by
	# part of speech, not frequency, so a handful of OGA slips (οἱος, 17 tokens tagged as the article ὁ) would outrank
	# οἷος, "such as". A rarer word with its own key keeps all its forms.
	after =
		\\ATTACH DATABASE 'LSJ_DB' AS lsj;
		\\CREATE TEMP TABLE analyses AS
		\\SELECT form, form_normalized, lemma, lemma_normalized, xpos, sum(n) AS n FROM tokens GROUP BY form, lemma, xpos;
		\\CREATE TEMP TABLE keys AS SELECT form_normalized, sum(n) AS total FROM analyses GROUP BY form_normalized;
		\\CREATE INDEX temp.keys_key ON keys(form_normalized);
		\\CREATE TEMP TABLE rare AS
		\\SELECT a.form_normalized, a.lemma FROM analyses a JOIN keys k ON k.form_normalized = a.form_normalized
		\\GROUP BY a.form_normalized, a.lemma HAVING sum(a.n) * 100 < max(k.total);
		\\CREATE INDEX temp.rare_key ON rare(form_normalized, lemma);
		\\DELETE FROM analyses WHERE (form_normalized, lemma) IN (SELECT form_normalized, lemma FROM rare);
		\\CREATE TEMP TABLE forms AS SELECT form, sum(n) AS total, max(n) AS top FROM analyses GROUP BY form;
		\\CREATE INDEX temp.forms_form ON forms(form);
		\\INSERT INTO morphology (form, form_normalized, lemma, definition, pos, morphology, tense, voice, mood, person, number, case_name, gender, degree)
		\\SELECT a.form, a.form_normalized, a.lemma,
		\\	COALESCE((SELECT definition FROM lsj.shortdefs WHERE lemma = a.lemma),
		\\		(SELECT definition FROM lsj.shortdefs WHERE lemma_normalized = a.lemma_normalized ORDER BY rowid LIMIT 1), ''),
		\\	t.pos, t.morphology, t.tense, t.voice, t.mood, t.person, t.number, t.case_name, t.gender, t.degree
		\\FROM analyses a JOIN forms f ON f.form = a.form JOIN tags t ON t.xpos = a.xpos
		\\WHERE a.n * 20 >= f.total OR a.n = f.top
		\\ORDER BY a.form_normalized, a.n DESC, a.form, a.lemma, a.xpos;
		\\CREATE INDEX idx_morph_form ON morphology(form);
		\\CREATE INDEX idx_morph_normalized ON morphology(form_normalized);
		\\CREATE INDEX idx_morph_lemma ON morphology(lemma);
		\\SELECT (SELECT count(*) FROM morphology) || ' analyses of ' || (SELECT count(DISTINCT form) FROM morphology) || ' forms (' || (SELECT count(*) FROM morphology WHERE definition != '') || ' with a short definition)';
	report = write_db!("${out}/morph.db", before, [], commands, Str.replace_each(after, "LSJ_DB", Str.replace_each(lsj_db, "'", "''")))?
	_ = run!("rm", ["-rf", "--", scratch])?
	Stdout.line!("wrote ${out}/morph.db: ${U64.to_str($tokens)} OGA tokens in ${U64.to_str(List.len(files))} files, ${report}")
}

# A word of OGA's: not punctuation (u), an elided-verb placeholder ([0], -), a multiword range, a form with Latin
# letters, digits or quotes, or one that cannot be a Greek word (Lexicon.greek_word: no Greek letter, a lone consonant).
word = |id, form, lemma, upos, xpos|
	upos != "u" and upos != "-" and form != "" and lemma != "" and !Str.contains(id, "-") and !Str.contains(id, ".") and Str.count_utf8_bytes(xpos) == 9 and !List.any(Str.to_utf8(form), |b| (b >= '0' and b <= '9') or (b >= 'a' and b <= 'z') or (b >= 'A' and b <= 'Z') or b == '[' or b == '"') and Lexicon.greek_word(form)

# A fresh database: `before` (the schema), the statements (in transactions of 100,000, read from a scratch folder) and
# dot-commands, then `after`; returns what sqlite3 prints.
write_db! = |db, before, statements, commands, after| {
	scratch = run!("mktemp", ["-d", "/tmp/archeion-lexica.XXXXXXXXXX"])?
	var $reads = []
	var $rest = statements
	while !List.is_empty($rest) {
		path = "${scratch}/rows-${U64.to_str(List.len($reads) + 1)}.sql"
		Path.write_utf8!(Path.utf8(path), "BEGIN;\n${Str.join_with(List.take_first($rest, 100000), "\n")}\nCOMMIT;\n")?
		$reads = List.append($reads, ".read ${path}")
		$rest = List.drop_first($rest, 100000)
	}
	Path.write_utf8!(Path.utf8("${scratch}/before.sql"), before)?
	Path.write_utf8!(Path.utf8("${scratch}/after.sql"), after)?
	_ = run!("mkdir", ["-p", "--", Str.join_with(List.drop_last(Str.split_on(db, "/"), 1), "/")])?
	_ = run!("rm", ["-f", "--", db])?
	printed = run!("sqlite3", List.concat(List.concat(List.concat(["-bail", db, ".read ${scratch}/before.sql"], $reads), commands), [".read ${scratch}/after.sql"]))?
	_ = run!("rm", ["-rf", "--", scratch])?
	Ok(printed)
}

compare = |a, b| {
	x = Str.to_utf8(a)
	y = Str.to_utf8(b)
	var $i = 0
	while $i < List.len(x) and $i < List.len(y) and List.get(x, $i) == List.get(y, $i) {
		$i = $i + 1
	}
	p = List.get(x, $i) ?? 0
	q = List.get(y, $i) ?? 0
	if $i == List.len(x) and $i == List.len(y) Same else if $i == List.len(x) Before else if $i == List.len(y) After else if p < q Before else After
}

run! = |program, args| {
	output = Cmd.new_str(program).args_str(args).exec_output!() ? |err| Lexica("${program}: ${Str.inspect(err)}")
	Ok(Str.trim(output.stdout_utf8))
}

setting! = |key| LyceumWebsite.setting(key, Env.var_str!(OsStr.from_str(key)) ?? "", Path.read_utf8!(Path.utf8(LyceumWebsite.dotenv_path)) ?? "")

# Each glossed word of the generated works (conllu/generated/<work>-<model>/output.conllu) as its lemma (OGA's, without
# a homograph number) and its English gloss (MISC gloss=).
glosses! = |dir| {
	listed = Path.list!(Path.utf8(dir)) ? |_| Lexica("${dir} is missing")
	var $out = []
	for work in List.sort_with(List.map(listed, |p| p.display()), compare) {
		path = "${work}/output.conllu"
		if Path.exists!(Path.utf8(path)) ?? Bool.False {
			for line in Str.split_on(Path.read_utf8!(Path.utf8(path))?, "\n") {
				match Str.split_on(line, "\t") {
					[id, _, lemma, upos, _, _, _, _, _, misc] => {
						gloss = List.fold(Str.split_on(misc, "|"), "", |found, part| if found == "" and Str.starts_with(part, "gloss=") Str.drop_prefix(part, "gloss=") else found)
						if upos != "u" and lemma != "" and lemma != "_" and gloss != "" and gloss != "_" and !Str.contains(id, "-") and !Str.contains(id, ".") {
							$out = List.append($out, (Lexicon.strip_digits(lemma), gloss))
						}
					}
					_ => {}
				}
			}
		}
	}
	Ok($out)
}
