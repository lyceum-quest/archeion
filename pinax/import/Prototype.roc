import pinax.Raw
import Pretty

# The Lyceum prototype's data/context.json (~/src/lyceum-prototype; its data/SOURCES.md describes the shape) from
# pinax's bundles. The prototype's own entries are kept: for each work pinax has, an entry is made from its bundle
# and merged in, adding facts the entry lacks, art, manuscripts, timeline events and places it does not have yet, and
# the Greek name to each place it has without one. Images point at copies under data/img/pinax/.
Prototype :: [].{

	Out : { json : Str, images : List((Str, Str)), summary : Str }

	# `context` (the file's text) with `bundles` (each the prototype's id for the work and its bundle's JSON).
	merge : Str, List((Str, Str)) -> Try(Out, Str)
	merge = |context, bundles| {
		top = Raw.members(context) ? |_| "context.json is not a JSON object"
		works = Raw.members(Raw.get(top, "works") ?? "{}") ? |_| "context.json: works is not an object"
		var $works = works
		var $images = []
		var $added = []
		for (id, bundle) in bundles {
			made = entry(bundle)?
			$images = List.concat($images, made.images)
			match Raw.get($works, id) {
				Ok(existing) => {
					(merged, what) = merge_entry(Raw.members(existing) ?? [], made.members)
					$works = replace($works, id, Raw.object(merged))
					$added = List.append($added, "${id}: ${what}")
				}
				Err(_) => {
					$works = List.append($works, (id, Raw.object(made.members)))
					$added = List.append($added, "${id}: new")
				}
			}
		}
		meta = Raw.members(Raw.get(top, "meta") ?? "{}") ?? []
		note = "Works, places' Greek names, art, manuscripts and timeline events from Archeion's pinax (pinax/data, via kai run pinax-prototype) are merged into this file; every item keeps its licence and source. Entries written before pinax are kept."
		out = replace(replace(top, "meta", Raw.object(replace(meta, "pinax", Raw.string(note)))), "works", Raw.object($works))
		Ok({ json: Pretty.json(Raw.object(out)), images: dedupe_pairs($images), summary: Str.join_with($added, "; ") })
	}
}

Rec : List((Str, Str))

Made : { members : List((Str, Str)), images : List((Str, Str)) }

entry : Str -> Try(Made, Str)
entry = |bundle| {
	b = Raw.members(bundle) ? |_| "a bundle is not a JSON object"
	work_id = text(b, "work")
	records = |key| List.keep_oks(Raw.items(Raw.get(b, key) ?? "[]") ?? [], Raw.members)
	all = List.join(List.map(["works", "people", "places", "manuscripts", "artworks", "events", "periods", "media"], records))
	by_id = Dict.from_list(List.map(all, |r| (text(r, "id"), r)))
	media = records("media")
	links = records("links")
	work = Dict.get(by_id, work_id) ?? []
	of_work = |relation| List.keep_if(links, |l| text(l, "relation") == relation and text(l, "from") == work_id)
	to_work = |relation| List.keep_if(links, |l| text(l, "relation") == relation and text(l, "to") == work_id)
	image_of = |id| List.find_first(media, |m| text(m, "of") == id)
	# A manuscript's image of this work: one that shows its passages.
	page_of = |id| List.find_first(media, |m| text(m, "of") == id and List.any(links, |l| text(l, "relation") == "shows" and text(l, "from") == text(m, "id") and text(l, "to") == work_id))

	# Facts.
	wd = List.fold(texts(work, "same_as"), "", |acc, s| if Str.starts_with(s, "wd:") Str.drop_prefix(s, "wd:") else acc)
	composed = Raw.members(Raw.get(work, "composed") ?? "{}") ?? []
	composed_source = statement_for(work, "composed")
	author = match List.first(of_work("author")) {
		Ok(l) => {
			p = Dict.get(by_id, text(l, "to")) ?? []
			q = Str.drop_prefix(text(p, "id"), "wd:")
			s = List.first(provenance(l)) ?? []
			[
				(
					"author",
					object([
						("id", Raw.string(q)),
						("label", Raw.string(text(p, "label"))),
						("description", Raw.string(text(p, "description"))),
						("url", Raw.string("https://www.wikidata.org/wiki/${q}")),
						("note", Raw.string(text(s, "note"))),
						("certainty", Raw.string(text(s, "confidence"))),
						("source", Raw.string(if text(s, "source") == "wikidata" "Wikidata P50" else "pinax (Archeion); person from Wikidata")),
					]),
				),
			]
		}
		Err(_) => []
	}
	place = match List.first(of_work("composed_at")) {
		Ok(l) => {
			p = Dict.get(by_id, text(l, "to")) ?? []
			s = List.first(provenance(l)) ?? []
			ps = List.first(provenance(p)) ?? []
			[
				(
					"place",
					object([
						("name", Raw.string(text(p, "label"))),
						("greek", Raw.string(text(p, "greek"))),
						("lat", Raw.get(p, "lat") ?? "null"),
						("lon", Raw.get(p, "lon") ?? "null"),
						(scheme_key(text(p, "id")), Raw.string(text(ps, "url"))),
						("certainty", Raw.string(text(s, "confidence"))),
						("note", Raw.string(text(s, "note"))),
						("source", source_json(ps, place_licence(text(ps, "source")))),
					]),
				),
			]
		}
		Err(_) => []
	}
	facts = object(
		List.concat(
			[
				("title", Raw.string(text(work, "label"))),
				("greekTitle", Raw.string(text(work, "greek"))),
				(
					"wikidata",
					if wd == "" "" else object([
						("id", Raw.string(wd)),
						("url", Raw.string("https://www.wikidata.org/wiki/${wd}")),
						("licence", Raw.string("CC0 1.0")),
						("licenceUrl", Raw.string("https://creativecommons.org/publicdomain/zero/1.0/")),
					]),
				),
			],
			List.concat(
				List.concat(author, place),
				[
					(
						"date",
						if composed == [] "" else object([
							("from", Raw.get(composed, "from") ?? "null"),
							("to", Raw.get(composed, "to") ?? "null"),
							("label", Raw.string(text(composed, "label"))),
							("certainty", Raw.string(text(composed_source, "confidence"))),
							("note", Raw.string(text(composed_source, "note"))),
							("source", source_json(composed_source, "cited (facts only)")),
						]),
					),
					("description", Raw.string(text(work, "description"))),
					("descriptionSource", Raw.string(if text(work, "description") == "" "" else "Written for pinax (Archeion), one sentence.")),
				],
			),
		),
	)

	# Timeline: when it was written, its people's births and deaths, its events and periods. A composition
	# date, a birth or a death given as a range is uncertain, so it sorts by its middle year when the range is short ("c. 385 BCE",
	# 390-380, comes after a death in 388); an event or period that lasts (a war, a reign) sorts by its start; a composition
	# comes after what happened in its year.
	composition = if composed == [] [] else [
		(
			middle(composed) * 2 + 1,
			object([
				("label", Raw.string("${text(work, "label")} written")),
				("from", Raw.get(composed, "from") ?? "0"),
				("to", Raw.get(composed, "to") ?? "0"),
				("display", Raw.string(text(composed, "label"))),
				("kind", Raw.string("composition")),
				("source", source_json(composed_source, "cited (facts only)")),
			]),
		),
	]
	people_ids = List.map(List.concat(of_work("author"), List.keep_if(of_work("context"), |l| Dict.get(by_id, text(l, "to")).map_ok(|r| Raw.get(r, "when").is_err()) == Ok(Bool.True))), |l| (text(l, "to"), text(l, "note")))
	lives = List.join(
		List.map(
			dedupe_pairs(people_ids),
			|(pid, note)| {
				p = Dict.get(by_id, pid) ?? []
				life = |key, what| {
					d = Raw.members(Raw.get(p, key) ?? "{}") ?? []
					if d == [] {
						[]
					} else {
						[(middle(d) * 2, event_json(if what == "" text(p, "label") else "${what} of ${text(p, "label")}", d, "event", List.first(provenance(p)) ?? [], note))]
					}
				}
				List.concat(List.concat(life("born", "Birth"), life("died", "Death")), life("floruit", ""))
			},
		),
	)
	happenings = List.keep_oks(
		of_work("context"),
		|l| {
			r = Dict.get(by_id, text(l, "to")) ? |_| Missing
			when = Raw.members(Raw.get(r, "when") ? |_| Missing) ? |_| Missing
			Ok(((I64.from_str(Raw.get(when, "from") ?? "0") ?? 0) * 2, event_json(text(r, "label"), when, if Str.contains(text(l, "to"), "period") "period" else "event", List.first(provenance(r)) ?? [], text(l, "note"))))
		},
	)
	timeline = List.map(List.sort_with(List.concat(composition, List.concat(lives, happenings)), |(x, _), (y, _)| if x < y Before else if x > y After else Same), |(_, j)| j)

	# Art.
	var $images = []
	var $art = []
	for l in List.concat(to_work("related"), to_work("depicts")) {
		a = Dict.get(by_id, text(l, "from")) ?? []
		museum_key = List.first(Str.split_on(text(a, "id"), ":")) ?? ""
		s = List.first(provenance(a)) ?? []
		pic = match image_of(text(a, "id")) {
			Ok(m) => {
				local = local_path(text(m, "cache"))
				$images = List.append($images, ("${text(m, "cache")}\t${text(m, "source_url")}", local))
				[("imageUrl", Raw.string(text(m, "source_url"))), ("image", object([("localPath", Raw.string(local)), ("width", Raw.get(m, "width") ?? "0"), ("height", Raw.get(m, "height") ?? "0")]))]
			}
			Err(_) => []
		}
		$art = List.append(
			$art,
			object(
				List.concat(
					[
						("museum", Raw.string(text(a, "museum"))),
						("museumKey", Raw.string(museum_key)),
						("objectId", Raw.string(Str.drop_prefix(text(a, "id"), "${museum_key}:"))),
						("title", Raw.string(text(a, "label"))),
						("date", Raw.string(text(a, "date_label"))),
						("artist", Raw.string(text(a, "artist"))),
						("culture", Raw.string(text(a, "culture"))),
						("medium", Raw.string(text(a, "medium"))),
						("accession", Raw.string(text(a, "accession"))),
						("creditLine", Raw.string(text(a, "credit_line"))),
						("pageUrl", Raw.string(text(a, "page_url"))),
						("licence", Raw.string("CC0 1.0 (${text(a, "museum")} open access)")),
						("licenceUrl", Raw.string("https://creativecommons.org/publicdomain/zero/1.0/")),
						("apiUrl", Raw.string(text(s, "url"))),
					],
					List.concat(pic, [("caption", Raw.string(text(l, "note")))]),
				),
			),
		)
	}

	# Manuscripts.
	var $manuscripts = []
	for l in to_work("contains") {
		m = Dict.get(by_id, text(l, "from")) ?? []
		date = Raw.members(Raw.get(m, "date") ?? "{}") ?? []
		pic = match page_of(text(m, "id")) {
			Ok(i) => {
				local = local_path(text(i, "cache"))
				$images = List.append($images, ("${text(i, "cache")}\t${text(i, "source_url")}", local))
				shows = List.join(List.map(List.keep_if(links, |x| text(x, "relation") == "shows" and text(x, "from") == text(i, "id")), |x| texts(x, "refs")))
				[
					("contains", Raw.string(if List.is_empty(shows) "" else "Shows ${Str.join_with(shows, ", ")}")),
					("imageUrl", Raw.string(text(i, "source_url"))),
					("filePageUrl", Raw.string(text(i, "page_url"))),
					("image", object([("localPath", Raw.string(local)), ("width", Raw.get(i, "width") ?? "0"), ("height", Raw.get(i, "height") ?? "0")])),
					("licence", Raw.string(licence_name(text(i, "licence")))),
					("licenceUrl", Raw.string(text(i, "licence_url"))),
					("author", Raw.string(text(i, "author"))),
					("credit", Raw.string(text(i, "credit"))),
					("licenceCaveat", Raw.string(text(i, "caveat"))),
				]
			}
			Err(_) => []
		}
		$manuscripts = List.append(
			$manuscripts,
			object(
				List.concat(
					[
						("name", Raw.string(text(m, "label"))),
						("date", Raw.string(text(date, "label"))),
						("institution", Raw.string("${text(m, "holder")} (${text(m, "shelfmark")})")),
					],
					List.concat(pic, [("note", Raw.string(text(l, "note")))]),
				),
			),
		)
	}

	# Places the text names.
	places = List.keep_oks(
		of_work("mentions"),
		|l| {
			p = Dict.get(by_id, text(l, "to")) ? |_| Missing
			if Raw.get(p, "lat").is_err() {
				return Err(Missing)
			}
			ps = List.first(provenance(p)) ?? []
			editorial = List.find_first(provenance(l), |s| text(s, "source") == "pinax") ?? []
			id = text(p, "id")
			greek = if text(l, "greek") != "" text(l, "greek") else text(p, "greek")
			Ok(object([
				("name", Raw.string(text(p, "label"))),
				("greek", Raw.string(greek)),
				("lat", Raw.get(p, "lat") ?? "null"),
				("lon", Raw.get(p, "lon") ?? "null"),
				(id_key(id), Raw.string(List.last(Str.split_on(id, ":")) ?? "")),
				("refs", Raw.array(List.map(texts(l, "refs"), Raw.string))),
				("confidence", Raw.string(text(editorial, "confidence"))),
				("note", Raw.string(text(l, "note"))),
				("source", Raw.string(text(ps, "url"))),
				("licence", Raw.string(place_licence(text(ps, "source")))),
			]))
		},
	)

	Ok({
		members: List.keep_if(
			[
				("facts", facts),
				("timeline", Raw.array(timeline)),
				("manuscripts", Raw.array($manuscripts)),
				("art", Raw.array($art)),
				("places", Raw.array(places)),
			],
			|(_, v)| v != "[]",
		),
		images: $images,
	})
}

# The entry `existing` with what `made` adds; and what it added, in words.
merge_entry : Rec, Rec -> (Rec, Str)
merge_entry = |existing, made| {
	var $out = existing
	var $said = []
	# Facts the entry lacks.
	made_facts = Raw.members(Raw.get(made, "facts") ?? "{}") ?? []
	old_facts = Raw.members(Raw.get(existing, "facts") ?? "{}") ?? []
	new_facts = List.keep_if(made_facts, |(k, _)| match Raw.get(old_facts, k) {
		Ok(v) => v == "null"
		Err(_) => Bool.True
	})
	if !List.is_empty(new_facts) {
		facts = List.fold(new_facts, old_facts, |acc, (k, v)| replace(acc, k, v))
		$out = replace($out, "facts", Raw.object(facts))
		$said = List.append($said, "facts ${Str.join_with(List.map(new_facts, |(k, _)| k), ", ")}")
	}
	# Art: the objects not there yet (a museum page names each). Manuscripts and the timeline: only where the entry has
	# none, since the entry's own (written before pinax) name the same things in other words.
	for (key, same) in [("art", ["pageUrl"]), ("manuscripts", ["name"]), ("timeline", ["label"])] {
		old = List.keep_oks(Raw.items(Raw.get($out, key) ?? "[]") ?? [], Raw.members)
		fresh = if key != "art" and !List.is_empty(old) {
			[]
		} else {
			List.keep_if(
				List.keep_oks(Raw.items(Raw.get(made, key) ?? "[]") ?? [], Raw.members),
				|m| !List.any(old, |o| List.all(same, |k| text(o, k) == text(m, k))),
			)
		}
		if !List.is_empty(fresh) {
			$out = replace($out, key, Raw.array(List.map(List.concat(old, fresh), Raw.object)))
			$said = List.append($said, "${List.len(fresh).to_str()} ${key}")
		}
	}
	# Places: the Greek for those without it.
	old_places = List.keep_oks(Raw.items(Raw.get($out, "places") ?? "[]") ?? [], Raw.members)
	made_places = List.keep_oks(Raw.items(Raw.get(made, "places") ?? "[]") ?? [], Raw.members)
	key_of = |p| if text(p, "openbibleId") != "" "o${text(p, "openbibleId")}" else "p${text(p, "pleiadesId")}"
	var $greek = 0
	updated = List.map(
		old_places,
		|p|
			if text(p, "greek") != "" {
				p
			} else {
				match List.find_first(made_places, |m| key_of(m) == key_of(p) and text(m, "greek") != "") {
					Ok(m) => insert_after(p, "name", ("greek", Raw.get(m, "greek") ?? "\"\""))
					Err(_) => p
				}
			},
	)
	$greek = List.len(List.keep_if(updated, |p| text(p, "greek") != "")) - List.len(List.keep_if(old_places, |p| text(p, "greek") != ""))
	# New places only where the entry has none (its own come from the same gazetteers, with notes).
	fresh_places = if List.is_empty(old_places) made_places else []
	if $greek > 0 or !List.is_empty(fresh_places) {
		$out = replace($out, "places", Raw.array(List.map(List.concat(updated, fresh_places), Raw.object)))
		$said = List.append($said, "${$greek.to_str()} Greek names, ${List.len(fresh_places).to_str()} places")
	}
	(List.keep_if($out, |_| Bool.True), if List.is_empty($said) "nothing new" else Str.join_with($said, ", "))
}

event_json : Str, Rec, Str, Rec, Str -> Str
event_json = |label, when, kind, s, note| object([
	("label", Raw.string(label)),
	("from", Raw.get(when, "from") ?? "0"),
	("to", Raw.get(when, "to") ?? "0"),
	("display", Raw.string(text(when, "label"))),
	("kind", Raw.string(kind)),
	("source", source_json(s, if text(s, "source") == "wikidata" "CC0 1.0" else "cited (facts only)")),
	("note", Raw.string(note)),
])

source_json : Rec, Str -> Str
source_json = |s, licence| {
	src = text(s, "source")
	type = match src {
		"wikidata" => "wikidata"
		"pinax" => "editorial"
		"pleiades" | "openbible" => "dataset"
		_ => "reference"
	}
	label = match src {
		"wikidata" => "Wikidata ${List.last(Str.split_on(text(s, "url"), "/")) ?? ""}"
		"wikipedia-en" => "English Wikipedia (facts cited, not copied)"
		"pinax" => "pinax (Archeion)"
		"pleiades" => "Pleiades"
		"openbible" => "OpenBible.info"
		other => other
	}
	object([
		("type", Raw.string(type)),
		("label", Raw.string(label)),
		("url", Raw.string(text(s, "url"))),
		("licence", Raw.string(licence)),
		("note", Raw.string(text(s, "note"))),
	])
}

# The record's provenance statement that covers `field`, else its first.
statement_for : Rec, Str -> Rec
statement_for = |r, field| List.find_first(provenance(r), |s| List.contains(texts(s, "fields"), field)) ?? []

provenance : Rec -> List(Rec)
provenance = |r| List.keep_oks(Raw.items(Raw.get(r, "provenance") ?? "[]") ?? [], Raw.members)

place_licence : Str -> Str
place_licence = |source|
	match source {
		"openbible" => "CC BY 4.0 (OpenBible.info)"
		"pleiades" => "CC BY 3.0 (Pleiades)"
		"wikidata" => "CC0 1.0 (Wikidata)"
		_ => "CC0 1.0"
	}

licence_name : Str -> Str
licence_name = |id|
	match id {
		"PD" | "PD-Art" => "Public domain"
		"CC0-1.0" => "CC0 1.0"
		"CC-BY-3.0" => "CC BY 3.0"
		"CC-BY-4.0" => "CC BY 4.0"
		"CC-BY-SA-3.0" => "CC BY-SA 3.0"
		"CC-BY-SA-4.0" => "CC BY-SA 4.0"
		other => other
	}

scheme_key : Str -> Str
scheme_key = |id| if Str.starts_with(id, "openbible:") "openbible" else if Str.starts_with(id, "wd:") "wikidata" else "pleiades"

id_key : Str -> Str
id_key = |id| if Str.starts_with(id, "openbible:") "openbibleId" else if Str.starts_with(id, "wd:") "wikidataId" else "pleiadesId"

# media/met/436105.jpg -> data/img/pinax/met-436105.jpg
local_path : Str -> Str
local_path = |cache| "data/img/pinax/${Str.join_with(List.drop_first(Str.split_on(cache, "/"), 1), "-")}"

text : Rec, Str -> Str
text = |m, key| Raw.text(Raw.get(m, key) ?? "\"\"") ?? ""

texts : Rec, Str -> List(Str)
texts = |m, key| List.keep_oks(Raw.items(Raw.get(m, key) ?? "[]") ?? [], Raw.text)

object : List((Str, Str)) -> Str
object = |pairs| Raw.object(List.keep_if(pairs, |(_, v)| v != "" and v != "\"\""))

replace : Rec, Str, Str -> Rec
replace = |m, key, value| if List.any(m, |(k, _)| k == key) List.map(m, |(k, v)| if k == key (k, value) else (k, v)) else List.append(m, (key, value))

insert_after : Rec, Str, (Str, Str) -> Rec
insert_after = |m, key, pair| List.fold(m, [], |acc, (k, v)| if k == key List.concat(acc, [(k, v), pair]) else List.append(acc, (k, v)))

dedupe_pairs : List((Str, Str)) -> List((Str, Str))
dedupe_pairs = |items| List.fold(items, [], |acc, (a, b)| if List.any(acc, |(x, _)| x == a) acc else List.append(acc, (a, b)))

# Where an uncertain date ({from, to}) sorts: a short range (15 years or less, a "c.") by its middle year, a wider one
# (a tradition and its doubters: Ignatius c. 105-135) by its start.
middle : List((Str, Str)) -> I64
middle = |d| {
	from = I64.from_str(Raw.get(d, "from") ?? "0") ?? 0
	to = I64.from_str(Raw.get(d, "to") ?? "") ?? from
	if to >= from and to - from <= 15 (from + to) // 2 else from
}
