# pinax: check pinax's data and build the bundles the apps load (see pinax/package/main.roc and
# docs/plans/pinax/README.md).
#   pinax validate [<data-dir> [<works-dir>]]     every problem of the data, one per line; exit 1 if any
#   pinax build <data-dir> <works-dir> <out-dir>  validate, then write <out-dir>/pinax.json and pinax/<work>.json
# <data-dir> defaults to pinax/data and <works-dir> to conllu/generated, whose <work>-<model>/units.jsonl give each
# work's passage refs. Bad usage exits 2.
app [main!] {
	cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst",
	pinax: "../package/main.roc",
}

import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import pinax.Bundle
import pinax.Dataset
import pinax.Validate

usage = "usage: pinax validate [<data-dir> [<works-dir>]] | pinax build <data-dir> <works-dir> <out-dir>"

main! = |args| {
	outcome = match List.map(List.drop_first(args, 1), OsStr.display) {
		["validate"] => validate!("pinax/data", "conllu/generated")
		["validate", data] => validate!(data, "conllu/generated")
		["validate", data, works] => validate!(data, works)
		["build", data, works, out] => build!(data, works, out)
		_ => Err(Usage)
	}
	match outcome {
		Ok({}) => Ok({})
		Err(Usage) => {
			Stderr.line!(usage)?
			Err(Exit(2))
		}
		Err(Pinax(message)) => {
			Stderr.line!("pinax: ${message}")?
			Err(Exit(1))
		}
	}
}

validate! = |dir, works| {
	data = checked!(dir, works)?
	say!("${dir}: valid (${List.len(data.entities).to_str()} records, ${List.len(data.links).to_str()} links, ${List.len(data.sources).to_str()} sources)")
}

build! = |dir, works, out| {
	data = checked!(dir, works)?
	built = Bundle.build(data)
	Path.create_all!(Path.utf8("${out}/pinax")) ? |_| Pinax("cannot create ${out}/pinax")
	write!("${out}/pinax.json", built.index)?
	for (work, json) in built.bundles {
		write!("${out}/pinax/${work}.json", json)?
	}
	say!("wrote ${out}/pinax.json and ${List.len(built.bundles).to_str()} bundles")
}

# The data of `dir`, if it validates against the works of `works`; otherwise every problem on stderr.
checked! = |dir, works| {
	var $texts = []
	for file in Dataset.files {
		path = "${dir}/${file}"
		text = if Path.exists!(Path.utf8(path)) ?? Bool.False read!(path)? else ""
		$texts = List.append($texts, (file, text))
	}
	parsed = Dataset.parse($texts)
	found = List.concat(parsed.problems, Validate.problems(parsed.data, units!(works)?))
	if List.is_empty(found) {
		Ok(parsed.data)
	} else {
		for problem in found {
			Stderr.line!("${dir}/${problem}").map_err(|_| Pinax("could not write to stderr"))?
		}
		Err(Pinax("${List.len(found).to_str()} problems"))
	}
}

# Each work of `dir` (a <work>-<model>/ folder with config.json and units.jsonl, as metron finds them) with its refs
# in order. A work generated with several models takes the first folder's.
units! = |dir| {
	entries = Path.list!(Path.utf8(dir)) ? |_| Pinax("cannot list ${dir}")
	folders = List.sort_with(List.map(entries, |entry| entry.display()), compare)
	var $works = Dict.empty()
	for folder in folders {
		present! = |name| Path.exists!(Path.utf8("${folder}/${name}")) ?? Bool.False
		if present!("units.jsonl") and present!("config.json") {
			settings : Try({ model : Str }, _)
			settings = Json.parse(read!("${folder}/config.json")?)
			model = (settings ? |_| Pinax("${folder}/config.json names no model")).model
			name = List.last(Str.split_on(folder, "/")) ?? folder
			suffix = "-${Str.replace_each(model, "/", "-")}"
			id = if Str.ends_with(name, suffix) and name != suffix Str.drop_suffix(name, suffix) else name
			if !Dict.contains($works, id) {
				var $refs = []
				for line in Str.split_on(read!("${folder}/units.jsonl")?, "\n") {
					if Str.trim(line) != "" {
						unit : Try({ ref : Str }, _)
						unit = Json.parse(line)
						$refs = List.append($refs, (unit ? |_| Pinax("${folder}/units.jsonl: unreadable passage ${line}")).ref)
					}
				}
				$works = Dict.insert($works, id, $refs)
			}
		}
	}
	Ok($works)
}

read! = |path| Path.read_utf8!(Path.utf8(path)).map_err(|_| Pinax("cannot read ${path}"))

write! = |path, text| Path.write_utf8!(Path.utf8(path), text).map_err(|_| Pinax("cannot write ${path}"))

say! = |text| Stdout.line!(text).map_err(|_| Pinax("could not write to stdout"))

compare = |a, b| compare_bytes(Str.to_utf8(a), Str.to_utf8(b))

compare_bytes = |a, b|
	match (a, b) {
		([], []) => Same
		([], _) => Before
		(_, []) => After
		([x, .. as xs], [y, .. as ys]) => if x < y Before else if x > y After else compare_bytes(xs, ys)
	}
