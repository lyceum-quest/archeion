app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst" }
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import Coverage
# Checks every passage of the generated works (each conllu/generated/<work>-<model>/ folder with output.conllu and
# units.jsonl, or the folders given) against its sentences' translations with Coverage.check, and fails naming each
# passage that leaves out a whole sentence or is under 0.6 of its expected length.
Unit : { label : Str, literal : Str, prose : Str, tokens : List(Str) }

main! = |args| {
	dirs = match List.map(List.drop_first(args, 1), OsStr.display) {
		[] => works!("conllu/generated")?
		given => given
	}
	var $failed = 0
	for dir in dirs {
		problems = check_work!(dir)?
		for problem in problems {
			Stderr.line!(problem)?
		}
		$failed = $failed + List.len(problems)
	}
	if $failed > 0 {
		Stderr.line!("${U64.to_str($failed)} passage(s) leave out part of their sentences; regenerate them.")?
		Err(Exit(1))
	} else {
		Stdout.line!("Every passage of ${U64.to_str(List.len(dirs))} work(s) covers its sentences.")
	}
}

works! = |root| {
	var $found = []
	for entry in Path.utf8(root).list!()? {
		if entry.join("output.conllu").exists!()? and entry.join("units.jsonl").exists!()? {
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

check_work! = |dir| {
	text = Str.replace_each(Path.read_utf8!(Path.utf8("${dir}/output.conllu"))?, "\r\n", "\n")
	sentences = List.map(List.keep_if(List.map(Str.split_on(Str.trim(text), "\n\n"), Str.trim), |block| block != ""), Coverage.sentence)
	owner = Coverage.owners(sentences)
	var $problems = []
	for line in Str.split_on(Path.read_utf8!(Path.utf8("${dir}/units.jsonl"))?, "\n") {
		if Str.trim(line) != "" {
			unit : Unit
			unit = Json.parse(line)?
			match Coverage.check(Coverage.parts(sentences, owner, unit.tokens), { prose: unit.prose, literal: unit.literal }) {
				Ok(_) => {}
				Err(problem) => {
					$problems = List.append($problems, "${dir} ${unit.label}: ${problem}")
				}
			}
		}
	}
	Ok($problems)
}
