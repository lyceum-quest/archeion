# metron: measure Archeion's works and ask Jev closed questions (see metron/package/main.roc and PIPELINE.md).
#   metron difficulty <works-dir> [<output.json>] [--scale <scale-dir>]
#                                                    difficulty-v2 of every <work>-<model>/ in <works-dir>, as JSON;
#                                                    with --scale, on the scale of <scale-dir>'s works (- for stdout)
#   metron decide [<request.json> | -]               Jev's answers to { state, questions }, as JSON
#   metron grade [<answer.json> | -]                 Jev's verdict on a learner's answer, as JSON
# decide and grade read stdin without a file or with -, print JSON on stdout, and on failure print a message on
# stderr and exit 1 (2 for bad usage). They call Jev with TYPESAFE_API_KEY from the environment or ./.env.
app [main!] {
	cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.23.0/GNN5tt2gKdX4dhawg4915C4YB193woHFdcCkz31fhGxv.tar.zst",
	metron: "../package/main.roc",
}

import cli.Cmd
import cli.Env
import cli.OsStr
import cli.Path
import cli.Sleep
import cli.Stderr
import cli.Stdin
import cli.Stdout
import metron.Difficulty
import metron.Jev

usage = "usage: metron difficulty <works-dir> [<output.json>] [--scale <scale-dir>] | metron decide [<request.json> | -] | metron grade [<answer.json> | -]"

main! = |args| {
	outcome = match List.map(args, OsStr.display) {
		["difficulty", dir] => difficulty!(dir, "", "")
		["difficulty", dir, output] => difficulty!(dir, output, "")
		["difficulty", dir, output, "--scale", scale] => difficulty!(dir, if output == "-" "" else output, scale)
		["decide"] => decide!("-")
		["decide", input] => decide!(input)
		["grade"] => grade!("-")
		["grade", input] => grade!(input)
		_ => Err(Usage)
	}
	match outcome {
		Ok({}) => Ok({})
		Err(Usage) => {
			Stderr.line!(usage)?
			Err(Exit(2))
		}
		Err(Metron(message)) => {
			Stderr.line!("metron: ${message}")?
			Err(Exit(1))
		}
	}
}

difficulty! = |dir, output, scale_dir| {
	works = discover!(dir)?
	if List.is_empty(works) {
		return Err(Metron("${dir} holds no <work>-<model>/ folder with output.conllu, units.jsonl and config.json"))
	}
	scale = if scale_dir == "" [] else discover!(scale_dir)?
	if scale_dir != "" and List.is_empty(scale) {
		return Err(Metron("${scale_dir} holds no <work>-<model>/ folder with output.conllu, units.jsonl and config.json"))
	}
	json = Difficulty.report_on(works, scale)
	if output == "" {
		Stdout.write!(json).map_err(|_| Metron("could not write to stdout"))
	} else {
		Path.write_utf8!(Path.utf8(output), json) ? |_| Metron("could not write ${output}")
		Stderr.line!("wrote ${output}: ${List.len(works).to_str()} works").map_err(|_| Metron("could not write to stderr"))
	}
}

# Every <work>-<model>/ folder of `dir` with output.conllu, units.jsonl and config.json, as the work <work> (the id
# Lyceum Study's preload gives it), in id order.
discover! = |dir| {
	entries = Path.list!(Path.utf8(dir)) ? |_| Metron("cannot list ${dir}")
	var $works = []
	for entry in entries {
		folder = entry.display()
		present! = |name| Path.exists!(Path.utf8("${folder}/${name}")) ?? Bool.False
		if present!("output.conllu") and present!("units.jsonl") and present!("config.json") {
			settings : Try({ model : Str }, _)
			settings = Json.parse(read!("${folder}/config.json")?)
			model = (settings ? |_| Metron("${folder}/config.json names no model")).model
			name = List.last(Str.split_on(folder, "/")) ?? folder
			suffix = "-${Str.replace_each(model, "/", "-")}"
			id = if Str.ends_with(name, suffix) and name != suffix Str.drop_suffix(name, suffix) else name
			units = units!("${folder}/units.jsonl")?
			$works = List.append($works, { id, conllu: read!("${folder}/output.conllu")?, units })
		}
	}
	Ok(List.sort_with($works, |a, b| compare_bytes(Str.to_utf8(a.id), Str.to_utf8(b.id))))
}

units! = |path| {
	var $found = []
	for line in Str.split_on(read!(path)?, "\n") {
		if Str.trim(line) != "" {
			unit : Try({ ref : Str, tokens : List(Str) }, _)
			unit = Json.parse(line)
			$found = List.append($found, unit ? |_| Metron("${path}: unreadable passage ${line}"))
		}
	}
	Ok($found)
}

read! = |path| Path.read_utf8!(Path.utf8(path)).map_err(|_| Metron("cannot read ${path}"))

decide! = |input| {
	body = Jev.decide_body(input!(input)?) ? |problem| Metron(problem)
	answered = Jev.answers(ask!(body)?) ? |problem| Metron(problem)
	Stdout.line!(answered).map_err(|_| Metron("could not write to stdout"))
}

grade! = |input| {
	body = Jev.grade_request(input!(input)?) ? |problem| Metron(problem)
	judged = Jev.verdict(ask!(body)?) ? |problem| Metron(problem)
	Stdout.line!(judged).map_err(|_| Metron("could not write to stdout"))
}

input! = |input|
	if input == "-" {
		bytes = Stdin.read_to_end!() ? |_| Metron("cannot read stdin")
		Str.from_utf8(bytes).map_err(|_| Metron("stdin is not UTF-8"))
	} else {
		read!(input)
	}

# Jev's response to `body`, retried twice on a transport failure, 429 or 5xx.
# Sent with curl, as scripts/run-jev-gloss-experiment-4.roc does: basic-cli's HTTP/1-only Hyper transport fails this
# TypeSafe POST (https://github.com/roc-lang/basic-cli/issues/455, https://github.com/roc-lang/basic-cli/issues/438).
# Use Http.send! once a released basic-cli completes it.
ask! = |body| {
	key = api_key!()?
	request = Str.trim((Cmd.new_str("mktemp").args_str(["-t", "metron-request.XXXXXXXXXX"]).exec_output!() ? |_| Metron("mktemp failed")).stdout_utf8)
	Path.write_utf8!(Path.utf8(request), body) ? |_| Metron("cannot write ${request}")
	var $attempt = 1
	var $outcome = Err(Metron("Jev was not called"))
	while $attempt <= 3 {
		result = Cmd.new_str("curl")
			.args_str([
				"--silent",
				"--show-error",
				"--request",
				"POST",
				"--connect-timeout",
				"30",
				"--max-time",
				"300",
				"--proto",
				"=https",
				"--header",
				"Content-Type: application/json",
				"--header",
				"Expect:",
				"--variable",
				"%METRON_TYPESAFE_API_KEY",
				"--expand-header",
				"Authorization: Bearer {{METRON_TYPESAFE_API_KEY}}",
				"--data-binary",
				"@${request}",
				"--write-out",
				"\n%{http_code}",
				Jev.endpoint,
			])
			.env_str("METRON_TYPESAFE_API_KEY", key)
			.exec_output!()
		(retry, outcome) = match result {
			Ok(output) =>
				match Str.split_last(output.stdout_utf8, "\n") {
					Ok({ before, after }) =>
						if after == "200" {
							(Bool.False, Ok(before))
						} else {
							(after == "429" or Str.starts_with(after, "5"), Err(Metron("Jev returned HTTP ${after}: ${redact(before, key)}")))
						}
					Err(_) => (Bool.True, Err(Metron("curl returned no HTTP status")))
				}
			Err(NonZeroExitCode(details)) => (Bool.True, Err(Metron("curl failed (exit ${details.exit_code.to_str()}): ${redact(Str.trim(details.stderr_utf8_lossy), key)}")))
			Err(_) => (Bool.False, Err(Metron("curl could not be started")))
		}
		$outcome = outcome
		$attempt = if retry $attempt + 1 else 4
		if retry and $attempt <= 3 {
			Sleep.millis!(2000 * $attempt)
		}
	}
	_ = Path.delete!(Path.utf8(request))
	$outcome
}

redact = |text, key| if key == "" text else Str.replace_each(text, key, "[REDACTED]")

# TYPESAFE_API_KEY from the environment, or else from ./.env.
api_key! = || {
	from_env = Str.trim(Env.var_str!(OsStr.from_str("TYPESAFE_API_KEY")) ?? "")
	if from_env != "" {
		return Ok(from_env)
	}
	dotenv = Path.read_utf8!(Path.utf8(".env")) ?? ""
	match List.keep_if(Str.split_on(dotenv, "\n"), |line| Str.starts_with(line, "TYPESAFE_API_KEY=")) {
		[line, ..] => {
			value = Str.trim(Str.drop_prefix(line, "TYPESAFE_API_KEY="))
			if value == "" Err(Metron("TYPESAFE_API_KEY is empty")) else Ok(value)
		}
		[] => Err(Metron("set TYPESAFE_API_KEY in the environment or in .env"))
	}
}

compare_bytes = |a, b|
	match (a, b) {
		([], []) => Same
		([], _) => Before
		(_, []) => After
		([x, .. as xs], [y, .. as ys]) => if x < y Before else if x > y After else compare_bytes(xs, ys)
	}
