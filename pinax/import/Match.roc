import pinax.Raw
import Csv
import Greek
import Work

# Which places a work names, before anyone decides: for the New Testament and the Septuagint, OpenBible.info's
# places at the work's verses, each with the work's names found at those verses (`Option`s, scored); for other
# works, each name of the work with the Pleiades places that bear it (`Candidate`s). The choice between them is made
# in main.roc, by the scores alone or, with --ai, by a model whose decisions are kept for review.
Match :: [].{

	Place : { id : Str, label : Str, lat : Str, lon : Str, place_type : Str, same_as : Str, url : Str, confidence : Str, note : Str, description : Str, weight : U64 }

	Option : { lemma : Str, forms : List(Str), refs : List(Str), coverage : F64, similarity : F64, score : F64 }

	# An OpenBible place at `refs` of the work, and the work's names at those refs, best first.
	Verse : { place : Place, refs : List(Str), options : List(Option) }

	# A name of the work and the Pleiades places it could be, best known first.
	Named : { name : Work.Name, candidates : List(Place), in_greek : U64 }

	# A coordinate to 5 decimals, as JSON number text.
	round5 : Str -> Str
	round5 = |t| round_coord(t)

	# ---------- OpenBible.info ----------

	# The places of `ancient` (ancient.jsonl) at verses of `book` (an OSIS book, e.g. "Mark") that are refs of `text`.
	openbible : Str, Str, Work.Text -> List(Verse)
	openbible = |ancient, book, text| {
		known = Set.from_list(text.refs)
		var $out = []
		for line in Str.split_on(ancient, "\n") {
			if Str.contains(line, "\"osis\":\"${book}.") {
				match Raw.members(line) {
					Ok(m) => {
						refs = List.keep_oks(
							Raw.items(Raw.get(m, "verses") ?? "[]") ?? [],
							|v| {
								osis = str(Raw.members(v) ?? [], "osis")
								ref = Str.drop_prefix(osis, "${book}.")
								if Str.starts_with(osis, "${book}.") and Set.contains(known, ref) Ok(ref) else Err(Other)
							},
						)
						if !List.is_empty(refs) {
							place = openbible_place(m)
							names = List.append(List.map(Raw.members(Raw.get(m, "translation_name_counts") ?? "{}") ?? [], |(k, _)| k), place.label)
							options = List.sort_with(
								List.keep_oks(
									text.names,
									|n| {
										at = List.keep_if(n.refs, |r| List.contains(refs, r))
										if List.is_empty(at) {
											Err(Absent)
										} else {
											coverage = U64.to_f64(List.len(at)) / U64.to_f64(List.len(refs))
											similarity = List.fold(names, 0.0, |best, name| F64.max(best, Greek.dice(Greek.key(n.lemma), Greek.key(name))))
											Ok({ lemma: n.lemma, forms: n.forms, refs: at, coverage, similarity, score: 0.5 * coverage + 0.5 * similarity })
										}
									},
								),
								|a, b| if a.score > b.score Before else if a.score < b.score After else Same,
							)
							$out = List.append($out, { place, refs, options })
						}
					}
					Err(_) => {}
				}
			}
		}
		$out
	}

	# One OpenBible place record by its id (for a composition place).
	openbible_by_id : Str, Str -> Try(Place, [NotFound])
	openbible_by_id = |ancient, id| {
		for line in Str.split_on(ancient, "\n") {
			if Str.contains(line, "\"id\":\"${id}\"") {
				match Raw.members(line) {
					Ok(m) => if str(m, "id") == id return Ok(openbible_place(m))
					Err(_) => {}
				}
			}
		}
		Err(NotFound)
	}

	# ---------- Pleiades ----------

	Gazetteer : { by_greek : Dict(Str, List(Str)), by_key : Dict(Str, List(Str)), places : Dict(Str, Place) }

	# Pleiades' names (pleiades-names.csv) indexed by folded Greek and by Latin key, and its places (pleiades-places.csv).
	gazetteer : Str, Str -> Gazetteer
	gazetteer = |names_csv, places_csv| {
		names = Csv.rows(names_csv)
		header = List.first(names) ?? []
		pid = Csv.column(header, "pid")
		attested = Csv.column(header, "nameAttested")
		translit = Csv.column(header, "nameTransliterated")
		var $by_greek = Dict.empty()
		var $by_key = Dict.empty()
		for row in List.drop_first(names, 1) {
			id = Str.drop_prefix(Csv.cell(row, pid), "/places/")
			a = Csv.cell(row, attested)
			if a != "" and Greek.is_greek(a) {
				$by_greek = add(Greek.fold(a), id, $by_greek)
			}
			for variant in Str.split_on(Csv.cell(row, translit), ",") {
				k = Greek.key(Str.trim(variant))
				if Str.count_utf8_bytes(k) >= 3 {
					$by_key = add(k, id, $by_key)
				}
			}
		}
		rows = Csv.rows(places_csv)
		ph = List.first(rows) ?? []
		c_id = Csv.column(ph, "id")
		c_title = Csv.column(ph, "title")
		c_lat = Csv.column(ph, "reprLat")
		c_lon = Csv.column(ph, "reprLong")
		c_types = Csv.column(ph, "featureTypes")
		c_desc = Csv.column(ph, "description")
		c_out = Csv.column(ph, "connectsWith")
		c_in = Csv.column(ph, "hasConnectionsWith")
		var $places = Dict.empty()
		for row in List.drop_first(rows, 1) {
			id = Csv.cell(row, c_id)
			lat = Csv.cell(row, c_lat)
			if id != "" and lat != "" {
				title = Csv.cell(row, c_title)
				links = List.len(Str.split_on(Csv.cell(row, c_out), ",")) + List.len(Str.split_on(Csv.cell(row, c_in), ","))
				$places = Dict.insert(
					$places,
					id,
					{
						id: "pleiades:${id}",
						label: title,
						lat: round_coord(lat),
						lon: round_coord(Csv.cell(row, c_lon)),
						place_type: List.first(Str.split_on(Csv.cell(row, c_types), ",")) ?? "",
						same_as: "",
						url: "https://pleiades.stoa.org/places/${id}",
						confidence: "",
						note: "Pleiades title: ${title}.",
						description: Csv.cell(row, c_desc),
						weight: links,
					},
				)
			}
		}
		{ by_greek: $by_greek, by_key: $by_key, places: $places }
	}

	# Each name of `text` that names a located Pleiades place: the places bearing it in Greek first, then those whose
	# romanised name has its Latin key; at most 6, best connected first. A Roman administrative unit (a province, a
	# diocese) is no candidate for a work written before it existed (`written_by`, the latest year the work may have been
	# written): Ἑλλάς in the Meno (c. 385 BCE) is not "Hellas (Late Roman province)". Pleiades' own dates cannot say so:
	# they span every attestation of the name, classical ones included.
	pleiades : Gazetteer, Work.Text, I64 -> List(Named)
	pleiades = |g, text, written_by| {
		var $out = []
		for n in text.names {
			k = Greek.key(n.lemma)
			greek_ids = Dict.get(g.by_greek, Greek.fold(n.lemma)) ?? []
			key_ids = if Str.count_utf8_bytes(k) >= 3 Dict.get(g.by_key, k) ?? [] else []
			located = |ids| List.sort_with(List.keep_if(List.keep_oks(dedupe(ids), |id| Dict.get(g.places, id)), |p| in_time(p, written_by)), |a, b| if a.weight > b.weight Before else if a.weight < b.weight After else Same)
			first = located(greek_ids)
			rest = List.keep_if(located(key_ids), |p| !List.any(first, |q| q.id == p.id))
			candidates = List.take_first(List.concat(first, rest), 6)
			if !List.is_empty(candidates) {
				$out = List.append($out, { name: n, candidates, in_greek: List.len(first) })
			}
		}
		$out
	}
}

# Whether a place can be meant by a work written by `written_by`: a Roman province or diocese exists from the first
# provinces in the Greek East (Macedonia and Achaea, 146 BCE), a Late Roman one from Diocletian's reforms (c. 293 CE).
in_time : Match.Place, I64 -> Bool
in_time = |p, written_by| {
	administrative = List.any(["province", "diocese", "regio-augusti", "conventus", "admin-place"], |t| Str.starts_with(p.place_type, t))
	from = if Str.contains(p.label, "Late Roman") 293 else -146
	!administrative or written_by >= from
}

openbible_place : List((Str, Str)) -> Match.Place
openbible_place = |m| {
	id = str(m, "id")
	friendly = str(m, "friendly_id")
	label = strip_number(friendly)
	slug = str(m, "url_slug")
	types = List.keep_oks(Raw.items(Raw.get(m, "types") ?? "[]") ?? [], Raw.text)
	# The best-scored modern association, and the identification and resolution it points to.
	assocs = List.keep_oks(Raw.members(Raw.get(m, "modern_associations") ?? "{}") ?? [], |(_, v)| Raw.members(v))
	best = List.fold(assocs, Err(None), |acc, a| match acc {
		Ok(b) => if num(a, "score") > num(b, "score") Ok(a) else Ok(b)
		Err(_) => Ok(a)
	})
	(score, assoc_name, pair) = match best {
		Ok(a) => {
			ids = Raw.items(Raw.get(a, "identification_ids") ?? "[]") ?? []
			p = List.map(Raw.items(List.first(ids) ?? "[]") ?? [], |x| U64.from_str(x) ?? 0)
			(num(a, "score"), str(a, "name"), p)
		}
		Err(_) => (0, "", [])
	}
	(i, j) = match pair {
		[a, b, ..] => (a, b)
		_ => (0, 0)
	}
	identification = Raw.members(List.get(Raw.items(Raw.get(m, "identifications") ?? "[]") ?? [], i) ?? "{}") ?? []
	resolution = Raw.members(List.get(Raw.items(Raw.get(identification, "resolutions") ?? "[]") ?? [], j) ?? "{}") ?? []
	(lon, lat) = match Str.split_on(str(resolution, "lonlat"), ",") {
		[a, b] => (round_coord(a), round_coord(b))
		_ => ("", "")
	}
	wd = List.fold(Raw.members(Raw.get(m, "linked_data") ?? "{}") ?? [], "", |acc, (_, v)| {
		q = str(Raw.members(v) ?? [], "id")
		if acc == "" and Str.starts_with(q, "Q") and U64.from_str(Str.drop_prefix(q, "Q")).is_ok() "wd:${q}" else acc
	})
	confidence = if score >= 900 "certain" else if score >= 600 "probable" else if score >= 300 "possible" else "uncertain"
	coord = str(resolution, "lonlat_type")
	{
		id: "openbible:${id}",
		label,
		lat,
		lon,
		place_type: List.first(types) ?? "",
		same_as: wd,
		url: "https://www.openbible.info/geo/ancient/${id}/${slug}",
		confidence,
		note: "OpenBible.info: ${friendly}, identified with ${if assoc_name == "" "no modern place" else assoc_name} (score ${score.to_str()} of 1000)${if coord == "" "" else "; coordinates: ${coord}"}.",
		description: Str.join_with(types, ", "),
		weight: score,
	}
}

str : List((Str, Str)), Str -> Str
str = |m, key| Raw.text(Raw.get(m, key) ?? "\"\"") ?? ""

num : List((Str, Str)), Str -> U64
num = |m, key| U64.from_str(Raw.get(m, key) ?? "0") ?? 0

# "Galilee 1" -> "Galilee".
strip_number : Str -> Str
strip_number = |name|
	match Str.split_last(name, " ") {
		Ok({ before, after }) => if U64.from_str(after).is_ok() before else name
		Err(_) => name
	}

# A coordinate to 5 decimals, as text.
round_coord : Str -> Str
round_coord = |text|
	match Str.split_first(Str.trim(text), ".") {
		Ok({ before, after }) => {
			digits = Str.from_utf8_lossy(List.take_first(Str.to_utf8(after), 5))
			trimmed = Str.from_utf8_lossy(drop_trailing_zeros(Str.to_utf8(digits)))
			if trimmed == "" before else "${before}.${trimmed}"
		}
		Err(_) => Str.trim(text)
	}

drop_trailing_zeros : List(U8) -> List(U8)
drop_trailing_zeros = |bytes|
	match List.last(bytes) {
		Ok('0') => drop_trailing_zeros(List.drop_last(bytes, 1))
		_ => bytes
	}

add : Str, Str, Dict(Str, List(Str)) -> Dict(Str, List(Str))
add = |key, id, dict| {
	ids = Dict.get(dict, key) ?? []
	if List.contains(ids, id) dict else Dict.insert(dict, key, List.append(ids, id))
}

dedupe : List(Str) -> List(Str)
dedupe = |ids| List.fold(ids, [], |acc, id| if List.contains(acc, id) acc else List.append(acc, id))
