app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst" }

import cli.Cmd
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import Treebank

# A dependency treebank of a Perseus TEI book, annotated from scratch by Claude in OGA's AGDT format (see
# data/treebanks/README.md). Model calls use `claude -p` on this machine's Claude Code login, never an API key;
# costs are Claude Code's list-price estimates, not amounts billed.
#
#   extract <tei.xml> <skeleton.conllu> <refs.tsv> [<chapter>...]   tokens and sentences in OGA's tokenization
#   annotate <skeleton.conllu> <refs.tsv> <run-dir> [--batch N] [--thinking N] [--model M] [--part K/N]
#   assemble <run-dir> <out.conllu>             replies (and repairs) -> CoNLL-U with # sent_id, AuxC fix, checks
#   repair <run-dir> <assembled.conllu> [--thinking N] [--model M]   one call per flagged sentence
#   check <file.conllu>                         the deterministic checks
#   oga <in.conllu> <out.conllu>                OGA's layout: the rows only
#   score <gold.conllu> <pred.conllu> <disagreements.tsv>
#   export <run-dir> <out-dir>                  costs.tsv and replies.jsonl of every call, with totals
main! : List(OsStr) => Try({}, _)
main! = |args|
	match List.map(List.drop_first(args, 1), OsStr.display) {
		["extract", xml_path, out_conllu, out_refs, .. as chapters] => {
			xml = Path.utf8(xml_path).read_utf8!()?
			vs = Treebank.verses(xml, chapters)
			tokens = Treebank.tokens_of(vs)
			sents = Treebank.split_sentences(tokens)
			Path.utf8(out_conllu).write_utf8!(Treebank.skeleton(sents))?
			Path.utf8(out_refs).write_utf8!(Treebank.refs_tsv(tokens))?
			Stdout.line!("${List.len(tokens).to_str()} tokens, ${List.len(sents).to_str()} sentences, ${List.len(vs).to_str()} verses")
		}
		["annotate", skel_path, refs_path, run, .. as opts] => annotate!(skel_path, refs_path, run, opts)
		["assemble", run, out_path] => assemble!(run, out_path)
		["repair", run, assembled, .. as opts] => repair!(run, assembled, opts)
		["check", path] => {
			sents = Treebank.sentences(Path.utf8(path).read_utf8!()?)
			Stdout.line!(check_report(sents))
		}
		["oga", in_path, out_path] => {
			sents = Treebank.sentences(Path.utf8(in_path).read_utf8!()?)
			Path.utf8(out_path).write_utf8!(Treebank.render_oga(sents))?
			Stdout.line!("${out_path}: ${List.len(sents).to_str()} sentences")
		}
		["score", gold_path, pred_path, out_path] => {
			gold = Treebank.sentences(Path.utf8(gold_path).read_utf8!()?)
			pred = Treebank.sentences(Path.utf8(pred_path).read_utf8!()?)
			(report, disagreements) = Treebank.score(gold, pred)
			Path.utf8(out_path).write_utf8!(disagreements)?
			Stdout.line!(report)
		}
		["export", run, out_dir] => export!(run, out_dir)
		_ => {
			Stderr.line!("usage: treebank extract|annotate|assemble|repair|check|oga|score|export ... (see scripts/treebank/main.roc)")?
			Err(Exit(2))
		}
	}

prompt_path = "scripts/treebank/system.md"

default_model = "claude-sonnet-5"

# ---------- options ----------

option : List(Str), Str, Str -> Str
option = |opts, name, default|
	match opts {
		[key, value, ..] => if key == name value else option(List.drop_first(opts, 1), name, default)
		_ => default
	}

# ---------- batches ----------

Batch : { tag : Str, sids : List(Str) }

# Consecutive sentences of one chapter (the chapter of a sentence's first token), at most `size` sentences and,
# past the first, at most 160 tokens.
plan : List(Treebank.Sentence), Dict(Str, Str), U64 -> List(Batch)
plan = |sents, refs, size| {
	var $out = []
	var $current = []
	var $chapter = ""
	var $tokens = 0.U64
	for s in sents {
		ch = chapter_of(s, refs)
		n = List.len(s.rows)
		if !List.is_empty($current) and (ch != $chapter or List.len($current) >= size or $tokens + n > 160) {
			$out = List.append($out, batch_of($current))
			$current = []
			$tokens = 0
		}
		$current = List.append($current, s.sid)
		$chapter = ch
		$tokens = $tokens + n
	}
	if List.is_empty($current) $out else List.append($out, batch_of($current))
}

batch_of : List(Str) -> Batch
batch_of = |sids| {
	first = List.first(sids) ?? "0"
	last = List.last(sids) ?? "0"
	{ tag: "s${pad(first)}-s${pad(last)}", sids }
}

pad : Str -> Str
pad = |s| {
	n = List.len(Str.to_utf8(s))
	if n >= 4 s else Str.concat(Str.repeat("0", 4 - n), s)
}

chapter_of : Treebank.Sentence, Dict(Str, Str) -> Str
chapter_of = |s, refs|
	match List.first(s.rows) {
		Ok(r) =>
			match Str.split_first(Dict.get(refs, Treebank.token_id(r)) ?? "", "_") {
				Ok({ before, after: _ }) => before
				Err(_) => ""
			}
		Err(_) => ""
	}

refs_dict : Str -> Dict(Str, Str)
refs_dict = |tsv| {
	var $d = Dict.empty()
	for line in Str.split_on(tsv, "\n") {
		match Str.split_on(Str.trim(line), "\t") {
			[t, r, ..] => { $d = Dict.insert($d, t, r) }
			_ => {}
		}
	}
	$d
}

read_plan! : Str => Try(List(Batch), _)
read_plan! = |run| {
	text = Path.utf8("${run}/plan.tsv").read_utf8!()?
	Ok(List.keep_oks(Str.split_on(text, "\n"), |line|
		match Str.split_on(line, "\t") {
			[tag, sids] => Ok({ tag, sids: Str.split_on(sids, " ") })
			_ => Err(Blank)
		}))
}

# ---------- model calls ----------

claude_args : Str, Str, Str, Str -> List(Str)
claude_args = |model, thinking, system, user| [
	"-u",
	"ANTHROPIC_API_KEY",
	"-C",
	"/tmp",
	"MAX_THINKING_TOKENS=${thinking}",
	"claude",
	"-p",
	"--model",
	model,
	"--system-prompt",
	system,
	"--output-format",
	"json",
	"--tools",
	"",
	"--strict-mcp-config",
	"--disable-slash-commands",
	"--no-session-persistence",
	"--setting-sources",
	"",
	user,
]

ClaudeResult : { is_error : Bool, result : Str, usage : { input_tokens : U64, output_tokens : U64, cache_creation_input_tokens : U64, cache_read_input_tokens : U64 } }

# Calls claude and keeps its JSON result at `out_json` only when it succeeded; a failed call leaves nothing, so a
# rerun retries it.
call! : Str, Str, Str, Str, Str => Try(Str, _)
call! = |model, thinking, system, user, out_json| {
	Path.utf8(Str.replace_each(out_json, ".json", ".prompt.txt")).write_utf8!(user)?
	match Cmd.new_str("env").args_str(claude_args(model, thinking, system, user)).exec_output!() {
		Ok(output) => {
			parsed : Try(ClaudeResult, _)
			parsed = Json.parse(Str.trim(output.stdout_utf8))
			match parsed {
				Ok(reply) =>
					if reply.is_error {
						Err(CallFailed(reply.result))
					} else {
						Path.utf8(out_json).write_utf8!(output.stdout_utf8)?
						Ok("${cost_text(output.stdout_utf8)} USD list, ${reply.usage.output_tokens.to_str()} output tokens")
					}
				Err(_) => Err(CallFailed(Str.trim(output.stdout_utf8)))
			}
		}
		Err(e) => Err(CallFailed(Str.inspect(e)))
	}
}

# `total_cost_usd` as printed (JavaScript can print more decimals than Dec holds), cut to 12 decimal places.
cost_text : Str -> Str
cost_text = |output|
	match Str.split_on(output, "\"total_cost_usd\":") {
		[_, after, ..] => {
			number = Str.trim(List.first(Str.split_on(after, ",")) ?? "")
			match Str.split_on(number, ".") {
				[whole, fraction] => "${whole}.${Str.from_utf8(List.take_first(Str.to_utf8(fraction), 12)) ?? "0"}"
				_ => number
			}
		}
		_ => "0"
	}

# ---------- annotate ----------

annotate! = |skel_path, refs_path, run, opts| {
	batch_size = U64.from_str(option(opts, "--batch", "8")) ?? 8
	thinking = option(opts, "--thinking", "32000")
	model = option(opts, "--model", default_model)
	(part, parts) = match Str.split_on(option(opts, "--part", "1/1"), "/") {
		[k, n] => (U64.from_str(k) ?? 1, U64.from_str(n) ?? 1)
		_ => (1, 1)
	}
	skel = Path.utf8(skel_path).read_utf8!()?
	refs = Path.utf8(refs_path).read_utf8!()?
	Path.utf8("${run}/batches").create_all!()?
	_ = same_or_write!("${run}/skeleton.conllu", skel)?
	_ = same_or_write!("${run}/refs.tsv", refs)?
	sents = Treebank.sentences(skel)
	batches = plan(sents, refs_dict(refs), batch_size)
	_ = same_or_write!("${run}/plan.tsv", Str.join_with(List.map(batches, |b| "${b.tag}\t${Str.join_with(b.sids, " ")}\n"), ""))?
	system = Path.utf8(prompt_path).read_utf8!()?
	by_sid = Dict.from_list(List.map(sents, |s| (s.sid, s)))
	ref_map = refs_dict(refs)
	var $i = 0.U64
	var $failed = 0.U64
	for b in batches {
		$i = $i + 1
		out_json = "${run}/batches/${b.tag}.json"
		mine = ($i - 1) % parts == part - 1
		if mine and !(Path.utf8(out_json).exists!() ?? False) {
			chosen = List.keep_oks(b.sids, |sid| Dict.get(by_sid, sid))
			chapters = List.map(chosen, |s| chapter_of(s, ref_map))
			context = Str.join_with(List.map(List.keep_if(sents, |s| List.contains(chapters, chapter_of(s, ref_map))), |s| Str.join_with(List.map(s.rows, |r| r.form), " ")), " ")
			body = Str.join_with(List.map(chosen, |s| "# sent_id = ${s.sid}\n${Str.join_with(List.map(s.rows, |r| "${r.id.to_str()}\t${r.form}"), "\n")}"), "\n\n")
			user = "The whole chapter, for context:\n${context}\n\nAnnotate these sentences (sentences ${List.first(b.sids) ?? ""} to ${List.last(b.sids) ?? ""}):\n\n${body}\n"
			match call!(model, thinking, system, user, out_json) {
				Ok(summary) => Stdout.line!("${b.tag} ${summary}")?
				Err(e) => {
					$failed = $failed + 1
					Stderr.line!("${b.tag} failed: ${Str.inspect(e)}")?
				}
			}
		}
	}
	Stdout.line!("${List.len(batches).to_str()} batches; ${$failed.to_str()} failed this run (rerun to retry)")
}

# Writes `content` to `path` unless the path holds something else already (a run keeps one skeleton).
same_or_write! = |path, content|
	match Path.utf8(path).read_utf8!() {
		Ok(existing) => if existing == content Ok({}) else Err(RunMismatch("${path} differs; use a new run directory"))
		Err(_) => Path.utf8(path).write_utf8!(content)
	}

# ---------- assemble ----------

result_of : Str -> Str
result_of = |json| {
	parsed : Try({ result : Str }, _)
	parsed = Json.parse(Str.trim(json))
	match parsed {
		Ok(r) => r.result
		Err(_) => ""
	}
}

assemble! = |run, out_path| {
	skel = Treebank.sentences(Path.utf8("${run}/skeleton.conllu").read_utf8!()?)
	batches = read_plan!(run)?
	var $replies = ""
	var $missing = []
	for b in batches {
		match Path.utf8("${run}/batches/${b.tag}.json").read_utf8!() {
			Ok(json) => { $replies = Str.concat($replies, "\n${result_of(json)}\n") }
			Err(_) => { $missing = List.append($missing, b.tag) }
		}
	}
	var $repairs = Dict.empty()
	for s in skel {
		match Path.utf8("${run}/repairs/${s.sid}.json").read_utf8!() {
			Ok(json) => { $repairs = Dict.insert($repairs, s.sid, result_of(json)) }
			Err(_) => {}
		}
	}
	done = Treebank.assemble(skel, $replies, $repairs)
	Path.utf8(out_path).write_utf8!(Treebank.render(done.sentences))?
	for p in done.problems {
		Stdout.line!("ASSEMBLY\t${p}")?
	}
	report = check_report(done.sentences)
	Path.utf8("${run}/check.txt").write_utf8!("${report}\n")?
	Stdout.line!("${out_path}: ${List.len(done.sentences).to_str()} sentences; batches missing: ${List.len($missing).to_str()} ${Str.join_with($missing, " ")}; ${List.len(done.problems).to_str()} assembly problems; ${Dict.len($repairs).to_str()} repairs, ${done.repaired.to_str()} adopted; ${done.auxc.to_str()} AuxC fixes, ${done.preps.to_str()} preposition fixes")?
	Stdout.line!(summary_of(done.sentences))
}

check_report : List(Treebank.Sentence) -> Str
check_report = |sents| {
	problems = Treebank.check(sents)
	lines = List.map(problems, |p| "PROBLEM\t${p.kind}\t${p.sent}\t${p.detail}")
	counts = List.map(Treebank.count_kinds(problems), |(kind, n)| "COUNT\t${kind}\t${n.to_str()}")
	flagged = Set.len(Set.from_list(List.map(problems, |p| p.sent)))
	Str.join_with(List.concat(lines, List.append(counts, "TOTAL\t${List.len(problems).to_str()} problems in ${flagged.to_str()} of ${List.len(sents).to_str()} sentences")), "\n")
}

summary_of : List(Treebank.Sentence) -> Str
summary_of = |sents| {
	problems = Treebank.check(sents)
	flagged = Set.len(Set.from_list(List.map(problems, |p| p.sent)))
	"checks: ${List.len(problems).to_str()} problems in ${flagged.to_str()} of ${List.len(sents).to_str()} sentences"
}

# ---------- repair ----------

repair! = |run, assembled, opts| {
	thinking = option(opts, "--thinking", "8000")
	model = option(opts, "--model", default_model)
	sents = Treebank.sentences(Path.utf8(assembled).read_utf8!()?)
	problems = Treebank.check(sents)
	system = Path.utf8(prompt_path).read_utf8!()?
	Path.utf8("${run}/repairs").create_all!()?
	var $n = 0.U64
	for s in sents {
		mine = List.keep_if(problems, |p| p.sent == s.sid)
		out_json = "${run}/repairs/${s.sid}.json"
		if !List.is_empty(mine) and !(Path.utf8(out_json).exists!() ?? False) {
			listed = Str.join_with(List.map(mine, |p| "- ${p.kind}: ${p.detail}"), "\n")
			rows = Str.join_with(List.map(s.rows, |r| "${r.id.to_str()}\t${r.form}\t${r.lemma}\t${Treebank.features_of(r.xpos)}\t${r.head.to_str()}\t${r.deprel}"), "\n")
			user = "Automatic checks flagged problems in this annotated sentence. Problems (token ID and form first; tags are shown as the AGDT positions pos, person, number, tense, mood, voice, gender, case, degree):\n${listed}\n\nFix each real problem (a check can be a false alarm; then keep the annotation) and review the rest of the sentence. Output the whole corrected sentence in the same format (named FEATURES), nothing else.\n\n# sent_id = ${s.sid}\n${rows}\n"
			$n = $n + 1
			match call!(model, thinking, system, user, out_json) {
				Ok(summary) => Stdout.line!("repair ${s.sid} ${summary}")?
				Err(e) => Stderr.line!("repair ${s.sid} failed: ${Str.inspect(e)}")?
			}
		}
	}
	Stdout.line!("${$n.to_str()} repair calls")
}

# ---------- export ----------

Usage : { input_tokens : U64, output_tokens : U64, cache_creation_input_tokens : U64, cache_read_input_tokens : U64 }

export! = |run, out_dir| {
	skel = Treebank.sentences(Path.utf8("${run}/skeleton.conllu").read_utf8!()?)
	batches = read_plan!(run)?
	items = List.concat(List.map(batches, |b| ("annotate", b.tag, "${run}/batches/${b.tag}.json")), List.map(skel, |s| ("repair", s.sid, "${run}/repairs/${s.sid}.json")))
	var $costs = "stage\titem\tinput_tokens\tcache_creation_input_tokens\tcache_read_input_tokens\toutput_tokens\tcost_usd_list\n"
	var $replies = ""
	var $cost = 0.Dec
	var $output = 0.U64
	var $calls = 0.U64
	for (stage, item, path) in items {
		match Path.utf8(path).read_utf8!() {
			Ok(json) => {
				parsed : Try({ result : Str, usage : Usage }, _)
				parsed = Json.parse(Str.trim(json))
				match parsed {
					Ok(r) => {
						c = cost_text(json)
						$cost = $cost + (Dec.from_str(c) ?? 0)
						$output = $output + r.usage.output_tokens
						$calls = $calls + 1
						$costs = Str.concat($costs, "${stage}\t${item}\t${r.usage.input_tokens.to_str()}\t${r.usage.cache_creation_input_tokens.to_str()}\t${r.usage.cache_read_input_tokens.to_str()}\t${r.usage.output_tokens.to_str()}\t${c}\n")
						line = Json.to_str_try({ stage, item, result: r.result }) ?? ""
						$replies = Str.concat($replies, "${line}\n")
					}
					Err(_) => {}
				}
			}
			Err(_) => {}
		}
	}
	Path.utf8(out_dir).create_all!()?
	Path.utf8("${out_dir}/costs.tsv").write_utf8!($costs)?
	Path.utf8("${out_dir}/replies.jsonl").write_utf8!($replies)?
	Stdout.line!("${$calls.to_str()} calls, ${$output.to_str()} output tokens, ${Dec.to_str($cost)} USD at list price")
}
