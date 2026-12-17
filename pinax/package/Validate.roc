import Dataset
import Licence
import Raw
import Schema

# Whether pinax's data holds together: every record's fields have the types Schema gives them, every id is in a known
# scheme and unique, every record and link says where it comes from under an accepted licence, every link joins
# records that exist with a relation that fits their kinds, and every passage ref is one of its work's units.
Validate :: [].{

	# The problems of `data`, each "<file>:<line>: <problem>". `units` gives each Archeion work (by its preload id,
	# a work's `archeion`) its passage refs in order.
	problems : Dataset.Data, Dict(Str, List(Str)) -> List(Str)
	problems = |data, units| {
		var $out = []
		positions = Dict.from_list(
			List.map(
				Dict.to_list(units),
				|(work, refs)| (work, Dict.from_list(List.map_with_index(refs, |ref, i| (ref, i)))),
			),
		)

		var $sources = Dict.empty()
		for line in data.sources {
			$out = List.concat($out, at(line, fields(line.members, Schema.source_fields, { sources: Dict.empty(), names: [] })))
			id = Dataset.text(line, "id")
			if Dict.contains($sources, id) {
				$out = List.append($out, "${Dataset.location(line)}: source ${id} is defined twice")
			}
			$sources = Dict.insert($sources, id, Dataset.text(line, "kind"))
		}

		var $kinds = Dict.empty()
		var $archeion = Dict.empty()
		var $claimed = Dict.empty()
		var $caches = Set.empty()
		for (kind, line) in data.entities {
			spec = Schema.spec(kind)
			names = List.map(line.members, |(name, _)| name)
			$out = List.concat($out, at(line, fields(line.members, spec.fields, { sources: $sources, names })))
			id = Dataset.text(line, "id")
			if id != "" and !List.contains(spec.schemes, Schema.scheme(id)) {
				$out = List.append($out, "${Dataset.location(line)}: a ${spec.name} id uses ${Str.join_with(spec.schemes, ", ")}, not ${id}")
			}
			if Dict.contains($kinds, id) {
				$out = List.append($out, "${Dataset.location(line)}: ${id} is defined twice")
			}
			$kinds = Dict.insert($kinds, id, kind)
			for other in Dataset.texts(line, "same_as") {
				match Dict.get($claimed, other) {
					Ok(owner) => {
						$out = List.append($out, "${Dataset.location(line)}: same_as ${other} is already claimed by ${owner}")
					}
					Err(_) => {
						$claimed = Dict.insert($claimed, other, id)
					}
				}
			}
			match kind {
				Work => {
					work = Dataset.text(line, "archeion")
					if work != "" {
						if !Dict.contains(units, work) {
							$out = List.append($out, "${Dataset.location(line)}: archeion ${work} has no units in the works folder")
						}
						if List.contains(Dict.values($archeion), work) {
							$out = List.append($out, "${Dataset.location(line)}: archeion ${work} names two works")
						}
						$archeion = Dict.insert($archeion, id, work)
					}
					edition = Dataset.text(line, "edition")
					if edition != "" and !Str.starts_with(edition, "${id}.") {
						$out = List.append($out, "${Dataset.location(line)}: edition ${edition} is not an edition of ${id}")
					}
				}
				Place => {
					has_lat = Raw.get(line.members, "lat").is_ok()
					has_lon = Raw.get(line.members, "lon").is_ok()
					if has_lat != has_lon {
						$out = List.append($out, "${Dataset.location(line)}: give both lat and lon, or neither")
					}
					lat : Try(F64, _)
					lat = Json.parse(Raw.get(line.members, "lat") ?? "0")
					lon : Try(F64, _)
					lon = Json.parse(Raw.get(line.members, "lon") ?? "0")
					if F64.abs(lat ?? 0.0) > 90.0 or F64.abs(lon ?? 0.0) > 180.0 {
						$out = List.append($out, "${Dataset.location(line)}: lat or lon out of range")
					}
				}
				Media => {
					cache = Dataset.text(line, "cache")
					if Set.contains($caches, cache) {
						$out = List.append($out, "${Dataset.location(line)}: cache path ${cache} is used twice")
					}
					$caches = Set.insert($caches, cache)
					match Licence.find(Dataset.text(line, "licence")) {
						Ok(licence) => {
							if !licence.media {
								$out = List.append($out, "${Dataset.location(line)}: licence ${licence.id} does not apply to images")
							}
							if licence.attribution and Dataset.text(line, "credit") == "" and Dataset.text(line, "author") == "" {
								$out = List.append($out, "${Dataset.location(line)}: licence ${licence.id} needs a credit or author")
							}
							if licence.caveat and Dataset.text(line, "caveat") == "" {
								$out = List.append($out, "${Dataset.location(line)}: licence ${licence.id} needs a caveat saying why the image is free")
							}
						}
						Err(_) => {}
					}
				}
				_ => {}
			}
		}

		for (kind, line) in data.entities {
			if kind == Media {
				of = Dataset.text(line, "of")
				match Dict.get($kinds, of) {
					Ok(Media) => {
						$out = List.append($out, "${Dataset.location(line)}: of ${of} is itself media")
					}
					Ok(_) => {}
					Err(_) => {
						$out = List.append($out, "${Dataset.location(line)}: of ${of} is no pinax record")
					}
				}
			}
		}

		var $links = Set.empty()
		for line in data.links {
			names = List.map(line.members, |(name, _)| name)
			$out = List.concat($out, at(line, fields(line.members, Schema.link_fields, { sources: $sources, names })))
			from = Dataset.text(line, "from")
			to = Dataset.text(line, "to")
			name = Dataset.text(line, "relation")
			key = "${from} ${name} ${to}"
			if Set.contains($links, key) {
				$out = List.append($out, "${Dataset.location(line)}: the link ${key} is stated twice")
			}
			$links = Set.insert($links, key)
			from_kind = Dict.get($kinds, from)
			to_kind = Dict.get($kinds, to)
			if from_kind.is_err() {
				$out = List.append($out, "${Dataset.location(line)}: from ${from} is no pinax record")
			}
			if to_kind.is_err() {
				$out = List.append($out, "${Dataset.location(line)}: to ${to} is no pinax record")
			}
			match (Schema.relation(name), from_kind, to_kind) {
				(Ok(relation), Ok(a), Ok(b)) => {
					if !List.contains(relation.from, a) or !List.contains(relation.to, b) {
						$out = List.append($out, "${Dataset.location(line)}: ${name} cannot join a ${Schema.spec(a).name} to a ${Schema.spec(b).name}")
					}
					refs = Dataset.texts(line, "refs")
					given = Raw.get(line.members, "refs").is_ok()
					match relation.refs {
						Required if List.is_empty(refs) => {
							$out = List.append($out, "${Dataset.location(line)}: ${name} needs refs")
						}
						Never if given => {
							$out = List.append($out, "${Dataset.location(line)}: ${name} takes no refs")
						}
						_ => {}
					}
					if !List.is_empty(refs) {
						work = if a == Work from else if b == Work to else ""
						match Dict.get($archeion, work) {
							Ok(archeion) => {
								known = Dict.get(positions, archeion) ?? Dict.empty()
								for ref in refs {
									match ref_problem(ref, known) {
										Ok({}) => {}
										Err(problem) => {
											$out = List.append($out, "${Dataset.location(line)}: ${problem} in ${archeion}")
										}
									}
								}
							}
							Err(_) => {
								$out = List.append(
									$out,
									if work == "" "${Dataset.location(line)}: refs need a work at one end" else "${Dataset.location(line)}: refs need ${work} to name its archeion work",
								)
							}
						}
					}
				}
				_ => {}
			}
		}
		$out
	}
}

Context : { sources : Dict(Str, Str), names : List(Str) }

at : Dataset.Line, List(Str) -> List(Str)
at = |line, found| List.map(found, |problem| "${Dataset.location(line)}: ${problem}")

# The problems of `members` against `specs`: unknown fields, missing required ones, and values of the wrong type.
fields : List((Str, Str)), List(Schema.Field), Context -> List(Str)
fields = |members, specs, context| {
	var $out = []
	var $seen = []
	for (name, _) in members {
		if !List.any(specs, |f| f.name == name) {
			$out = List.append($out, "unknown field ${name}")
		}
		if List.contains($seen, name) {
			$out = List.append($out, "${name} is given twice")
		}
		$seen = List.append($seen, name)
	}
	for field in specs {
		match Raw.get(members, field.name) {
			Ok(raw) => {
				$out = List.concat($out, List.map(value(raw, field.type, context), |problem| "${field.name}: ${problem}"))
			}
			Err(Missing) => {
				if field.required {
					$out = List.append($out, "missing ${field.name}")
				}
			}
		}
	}
	$out
}

value : Str, Schema.FieldType, Context -> List(Str)
value = |raw, type, context|
	match type {
		Text => string(raw, |text| if Str.trim(text) == "" ["is empty"] else [])
		Texts => each(raw, |item| value(item, Text, context))
		Url => string(raw, |text| if Str.starts_with(text, "https://") or Str.starts_with(text, "http://") [] else ["${text} is not an http(s) URL"])
		Day => string(raw, |text| if day(text) [] else ["${text} is not a YYYY-MM-DD date"])
		Date => date(raw)
		Number => {
			parsed : Try(F64, _)
			parsed = Json.parse(raw)
			if parsed.is_ok() [] else ["${raw} is not a number"]
		}
		Count => {
			parsed : Try(U64, _)
			parsed = Json.parse(raw)
			match parsed {
				Ok(n) if n > 0 => []
				_ => ["${raw} is not a positive integer"]
			}
		}
		Id => string(
			raw,
			|text| match Schema.id_problem(text) {
				Ok({}) => []
				Err(problem) => [problem]
			},
		)
		Ids => each(raw, |item| value(item, Id, context))
		Licence => string(
			raw,
			|text| match Licence.find(text) {
				Ok(_) => []
				Err(problem) => [problem]
			},
		)
		Path => string(
			raw,
			|text| match Schema.path_problem(text) {
				Ok({}) => []
				Err(problem) => [problem]
			},
		)
		Choice(options) => string(raw, |text| if List.contains(options, text) [] else ["${text} is not one of ${Str.join_with(options, ", ")}"])
		Source => string(raw, |text| if Dict.contains(context.sources, text) [] else ["${text} is not in sources.jsonl"])
		Fields => each(raw, |item| string(item, |text| if List.contains(context.names, text) and text != "provenance" [] else ["${text} is not a field of this record"]))
		Provenance => each(raw, |item| provenance(item, context))
	}

provenance : Str, Context -> List(Str)
provenance = |raw, context|
	match Raw.members(raw) {
		Ok(members) => {
			found = fields(members, Schema.provenance_fields, context)
			text = |key| Raw.text(Raw.get(members, key) ?? "\"\"") ?? ""
			kind = Dict.get(context.sources, text("source")) ?? ""
			if kind == "editorial" and text("note") == "" {
				List.append(found, "an editorial statement needs a note")
			} else if kind != "editorial" and kind != "" and text("url") == "" {
				List.append(found, "a ${kind} source needs the url of what was used")
			} else {
				found
			}
		}
		Err(problem) => [problem]
	}

string : Str, (Str -> List(Str)) -> List(Str)
string = |raw, check|
	match Raw.text(raw) {
		Ok(text) => check(text)
		Err(problem) => [problem]
	}

# The problems of every item of the non-empty array `raw`.
each : Str, (Str -> List(Str)) -> List(Str)
each = |raw, check|
	match Raw.items(raw) {
		Ok([]) => ["is empty"]
		Ok(items) => List.join(List.map(items, check))
		Err(problem) => [problem]
	}

# { from, to, label? }: whole years, negative BCE, no year 0, from <= to.
date : Str -> List(Str)
date = |raw|
	match Raw.members(raw) {
		Ok(members) => {
			year = |key| {
				parsed : Try(I64, _)
				parsed = Json.parse(Raw.get(members, key) ?? "")
				parsed
			}
			unknown = List.keep_if(members, |(name, _)| name != "from" and name != "to" and name != "label")
			label_ok = match Raw.get(members, "label") {
				Ok(label) => Raw.text(label).is_ok()
				Err(_) => Bool.True
			}
			var $out = List.map(unknown, |(name, _)| "unknown field ${name}")
			if !label_ok {
				$out = List.append($out, "label is not a string")
			}
			match (year("from"), year("to")) {
				(Ok(from), Ok(to)) => {
					if from == 0 or to == 0 {
						$out = List.append($out, "there is no year 0 (1 BCE is -1)")
					}
					if from > to {
						$out = List.append($out, "from ${from.to_str()} is after to ${to.to_str()}")
					}
				}
				_ => {
					$out = List.append($out, "needs whole years from and to")
				}
			}
			$out
		}
		Err(problem) => [problem]
	}

day : Str -> Bool
day = |text|
	match Str.split_on(text, "-") {
		[y, m, d] =>
			Str.count_utf8_bytes(y) == 4
				and Str.count_utf8_bytes(m) == 2
					and Str.count_utf8_bytes(d) == 2
						and match (U64.from_str(y), U64.from_str(m), U64.from_str(d)) {
							(Ok(_), Ok(month), Ok(dd)) => month >= 1 and month <= 12 and dd >= 1 and dd <= 31
							_ => Bool.False
						}
		_ => Bool.False
	}

# Why `ref` (a ref, or a range "<ref>-<ref>") is not among the work's units, whose positions `known` gives.
ref_problem : Str, Dict(Str, U64) -> Try({}, Str)
ref_problem = |ref, known|
	match Str.split_on(ref, "-") {
		[single] => if Dict.contains(known, single) Ok({}) else Err("ref ${single} is no passage")
		[first, last] =>
			match (Dict.get(known, first), Dict.get(known, last)) {
				(Ok(a), Ok(b)) => if a < b Ok({}) else Err("range ${ref} does not run forwards")
				(Err(_), _) => Err("ref ${first} is no passage")
				(_, Err(_)) => Err("ref ${last} is no passage")
			}
		_ => Err("${ref} is neither a ref nor a range <ref>-<ref>")
	}
