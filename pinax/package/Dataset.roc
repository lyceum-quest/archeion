import Raw
import Schema

# pinax's data as read from its folder: one JSON object per line in sources.jsonl, one file per entity kind
# (Schema.specs), and links.jsonl. Each line keeps its raw text, which the bundles pass through unchanged.
Dataset :: [].{

	Line : { file : Str, line : U64, raw : Str, members : List((Str, Str)) }

	Data : { sources : List(Line), entities : List((Schema.Kind, Line)), links : List(Line) }

	# The file names of a data folder, in the order `parse` takes their texts.
	files : List(Str)
	files = List.concat(["sources.jsonl", "links.jsonl"], List.map(Schema.specs, |s| s.file))

	# The data in `texts`, each a file name from `files` and its text ("" for a missing file), and every line that is
	# not a JSON object, as "<file>:<line>: <problem>".
	parse : List((Str, Str)) -> { data : Data, problems : List(Str) }
	parse = |texts| {
		var $sources = []
		var $links = []
		var $entities = []
		var $problems = []
		for (file, content) in texts {
			for (raw, index) in List.map_with_index(Str.split_on(content, "\n"), |raw, i| (raw, i)) {
				if Str.trim(raw) != "" {
					number = index + 1
					match Raw.members(raw) {
						Ok(members) => {
							line = { file, line: number, raw: Str.trim(raw), members }
							if file == "sources.jsonl" {
								$sources = List.append($sources, line)
							} else if file == "links.jsonl" {
								$links = List.append($links, line)
							} else {
								match List.find_first(Schema.specs, |s| s.file == file) {
									Ok(found) => {
										$entities = List.append($entities, (found.kind, line))
									}
									Err(_) => {
										$problems = List.append($problems, "${file}: not a pinax file")
									}
								}
							}
						}
						Err(problem) => {
							$problems = List.append($problems, "${file}:${number.to_str()}: ${problem}")
						}
					}
				}
			}
		}
		{ data: { sources: $sources, entities: $entities, links: $links }, problems: $problems }
	}

	# The string member `key` of `line`, or "" if it is missing or not a string.
	text : Line, Str -> Str
	text = |line, key|
		match Raw.get(line.members, key) {
			Ok(raw) => Raw.text(raw) ?? ""
			Err(_) => ""
		}

	# The strings of the array member `key` of `line` ([] if missing).
	texts : Line, Str -> List(Str)
	texts = |line, key|
		match Raw.get(line.members, key) {
			Ok(raw) => List.keep_oks(Raw.items(raw) ?? [], Raw.text)
			Err(_) => []
		}

	location : Line -> Str
	location = |line| "${line.file}:${line.line.to_str()}"
}
