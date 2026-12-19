# pinax-import: fill pinax/data with a generated work's context (see docs/plans/pinax/README.md, "Filling it in").
#
#   sources                       download OpenBible.info's ancient.jsonl and Pleiades' names and places dumps into
#                                 pinax/cache/ (git-ignored); `places` reads them
#   work <work> [--ai]            `seed`, then `places`: the whole import for one work (its archeion id, e.g. mark)
#   seed <work>                   the records pinax/seeds/<work>.json names (the work, its authors, composition place,
#                                 timeline, artworks, manuscripts), each fetched from Wikidata, Pleiades, OpenBible,
#                                 the museum APIs or Wikimedia Commons, with provenance from what was read
#   places <work> [--ai]          the places the work names, with their refs and the Greek the text uses: OpenBible.info
#                                 for the New Testament and the Septuagint, Pleiades otherwise (seed's "places")
#   prototype <build-dir> <context.json> [<archeion>=<id>...]
#                                 write the prototype's data/context.json from the built bundles (kai run pinax-build),
#                                 keeping what it already holds and adding what pinax has; images are copied beside it
#                                 into data/img/pinax/
#
# Records are only ever added: a record or link already in pinax/data is kept as it is, except that a place mention
# without the Greek gains it. Every file stays sorted by id (links by from, relation, to).
#
# Matching names to places is deterministic (scores in pinax/review/<work>.places.json). With --ai, a model
# (`claude -p` on this machine's Claude Code login, never an API key) confirms or corrects each match and its note
# is kept in the review file; a rerun with the same candidates reuses those decisions and makes no call.
app [main!] {
	cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst",
	pinax: "../package/main.roc",
}

import cli.Cmd
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import pinax.Raw
import Greek
import Image
import Match
import Pretty
import Prototype
import Work

usage = "usage: pinax-import sources | work <work> [--ai] | seed <work> | places <work> [--ai] | prototype <build-dir> <context.json> [<archeion>=<id>...]"

data_dir = "pinax/data"
cache_dir = "pinax/cache"
seeds_dir = "pinax/seeds"
review_dir = "pinax/review"
works_dir = "conllu/generated"
media_root = "pinax"
model = "claude-sonnet-5"
agent = "Archeion-pinax/0.1"

main! = |args| {
	outcome = match List.map(List.drop_first(args, 1), OsStr.display) {
		["sources"] => sources!({})
		["work", work, .. as opts] => {
			seed!(work)?
			places!(work, List.contains(opts, "--ai"))
		}
		["seed", work] => seed!(work)
		["places", work, .. as opts] => places!(work, List.contains(opts, "--ai"))
		["prototype", build, context, .. as aliases] => prototype!(build, context, aliases)
		_ => Err(Usage)
	}
	match outcome {
		Ok({}) => Ok({})
		Err(Usage) => {
			Stderr.line!(usage)?
			Err(Exit(2))
		}
		Err(Pinax(message)) => {
			Stderr.line!("pinax-import: ${message}")?
			Err(Exit(1))
		}
	}
}

# ---------- sources ----------

sources! = |{}| {
	Path.create_all!(Path.utf8(cache_dir)) ? |_| Pinax("cannot create ${cache_dir}")
	download!("https://raw.githubusercontent.com/openbibleinfo/Bible-Geocoding-Data/main/data/ancient.jsonl", "${cache_dir}/openbible-ancient.jsonl")?
	for name in ["names", "places"] {
		gz = "${cache_dir}/pleiades-${name}.csv.gz"
		download!("https://atlantides.org/downloads/pleiades/dumps/pleiades-${name}-latest.csv.gz", gz)?
		_ = run!("gzip", ["--decompress", "--force", gz])?
	}
	say!("${cache_dir}: openbible-ancient.jsonl, pleiades-names.csv, pleiades-places.csv (retrieved ${today!({})?})")
}

# ---------- places ----------

places! = |work, ai| {
	seed = read_seed!(work)?
	setting = Raw.members(Raw.get(seed, "places") ?? "{}") ?? []
	source = text(setting, "source")
	urn = work_urn!(work, seed)?
	text_ = read_work!(work)?
	day = today!({})?
	review_path = "${review_dir}/${work}.places.json"
	(items, auto) = match source {
		"openbible" => {
			book = text(setting, "book")
			ancient = read!("${cache_dir}/openbible-ancient.jsonl")?
			verses = Match.openbible(ancient, book, text_)
			(List.map_with_index(verses, |v, i| openbible_item(text_, v, i)), List.map_with_index(verses, |v, i| openbible_auto(v, i)))
		}
		"pleiades" => {
			g = Match.gazetteer(read!("${cache_dir}/pleiades-names.csv")?, read!("${cache_dir}/pleiades-places.csv")?)
			composed = Raw.members(Raw.get(seed, "composed") ?? "{}") ?? []
			written_by = I64.from_str(Raw.get(composed, "to") ?? "") ?? 9999
			named = Match.pleiades(g, text_, written_by)
			(List.map_with_index(named, |n, i| pleiades_item(text_, n, i)), List.map_with_index(named, |n, i| pleiades_auto(n, i)))
		}
		"none" => ([], [])
		_ => return Err(Pinax("${seeds_dir}/${work}.json: \"places\".source must be openbible, pleiades or none"))
	}
	if List.is_empty(items) {
		return say!("${work}: no places to match")
	}
	items_json = Raw.array(List.map(items, |i| i.json))
	cached = if Path.exists!(Path.utf8(review_path)) ?? Bool.False {
		previous = Raw.members(read!(review_path)?) ?? []
		if Pretty.json(Raw.get(previous, "items") ?? "[]") == Pretty.json(items_json) Ok(previous) else Err(Stale)
	} else {
		Err(Missing)
	}
	(decisions, by) = match cached {
		Ok(previous) => (List.keep_oks(Raw.items(Raw.get(previous, "decisions") ?? "[]") ?? [], Raw.members), text(previous, "decided_by"))
		Err(_) =>
			if ai {
				say!("${work}: asking ${model} to review ${List.len(items).to_str()} matches")?
				# 20 items a call: a long work's items do not fit in one command-line argument.
				var $asked = []
				var $rest = List.map(items, |i| i.json)
				while !List.is_empty($rest) {
					$asked = List.concat($asked, ask!(Raw.array(List.take_first($rest, 20)))?)
					$rest = List.drop_first($rest, 20)
				}
				($asked, model)
			} else {
				(auto, "scores")
			}
	}
	Path.create_all!(Path.utf8(review_dir)) ? |_| Pinax("cannot create ${review_dir}")
	review = Raw.object([
		("work", Raw.string(work)),
		("source", Raw.string(source)),
		("decided_by", Raw.string(by)),
		("note", Raw.string("Candidates are pinax-import's; each decision names the place (or null), the Greek the text uses, and why. Edit a decision to correct it; a rerun with the same candidates keeps it.")),
		("items", items_json),
		("decisions", Raw.array(List.map(decisions, Raw.object))),
	])
	write!(review_path, "${Pretty.json(review)}\n")?
	# Records and links from the decisions; a decision's Greek must be words of the text.
	words = Set.from_list(List.concat(List.map(text_.tokens, |t| Greek.fold(t.form)), List.map(text_.tokens, |t| Greek.fold(t.lemma))))
	var $places = []
	var $links = []
	var $found = []
	var $skipped = []
	for d in decisions {
		item_id = text(d, "item")
		chosen = text(d, "place")
		match List.find_first(items, |i| i.id == item_id) {
			Ok(item) =>
				match resolve(item, chosen, text(d, "lemma"), text(d, "greek")) {
					Ok(found) => {
						greek = checked_greek(words, text(d, "greek"), found.forms)
						confidence = valid_confidence(text(d, "confidence"), found.place.confidence)
						key = base_id(found.place.id)
						# Two names of one place (Ἴλιος, Τροίη): one mention at the refs of both, with the first's Greek.
						match List.find_first_index($found, |f| base_id(f.place.id) == key) {
							Ok(i) =>
								match List.get($found, i) {
									Ok(f) => {
										merged = List.keep_if(text_.refs, |r| List.contains(f.refs, r) or List.contains(found.refs, r))
										$found = List.set($found, i, { ..f, refs: merged, note: "${f.note} ${text(d, "note")}" }) ?? $found
									}
									Err(_) => {}
								}
							Err(_) => {
								$found = List.append($found, { place: found.place, refs: found.refs, greek, confidence, note: text(d, "note") })
							}
						}
					}
					Err(_) => {
						$skipped = List.append($skipped, "${item.label}${if text(d, "note") == "" "" else ": ${text(d, "note")}"}")
					}
				}
			Err(_) => {}
		}
	}
	for f in $found {
		$places = List.append($places, place_line(f.place, f.greek, day, source))
		$links = List.append($links, mention_line(urn, f.place, f.refs, f.greek, f.confidence, Str.trim(f.note), by, day, source))
	}
	added = add_entities!("places.jsonl", $places)?
	linked = add_links!($links)?
	say!("${work}: ${List.len($links).to_str()} places matched (${added.to_str()} new places, ${linked}); ${List.len($skipped).to_str()} left out (see ${review_path})")
}

# A choice to make: the item as the review file and the model see it, and the places it may resolve to, each with
# the refs and forms that go with it.
Choice : { id : Str, label : Str, json : Str, places : List({ place : Match.Place, refs : List(Str), forms : List(Str) }) }

openbible_item : Work.Text, Match.Verse, U64 -> Choice
openbible_item = |text_, v, i| {
	id = "o${(i + 1).to_str()}"
	options = List.take_first(v.options, 5)
	json = Raw.object([
		("item", Raw.string(id)),
		("place", Raw.string("${v.place.label} (${v.place.description}; ${v.place.id})")),
		("verses", Raw.string("${List.len(v.refs).to_str()}")),
		("examples", Raw.array(List.map(List.take_first(v.refs, 3), |r| Raw.string("${r}: ${Work.greek_at(text_, r)} | ${Dict.get(text_.prose, r) ?? ""}")))),
		(
			"names",
			Raw.array(
				List.map(
					options,
					|o| Raw.object([
						("lemma", Raw.string(o.lemma)),
						("forms", Raw.array(List.map(dedupe(List.take_first(o.forms, 4)), Raw.string))),
						("at", Raw.string("${List.len(o.refs).to_str()} of ${List.len(v.refs).to_str()} verses")),
						("score", Raw.string(two(o.score))),
					]),
				),
			),
		),
	])
	# Resolving to the place with a lemma: the refs are where that lemma is.
	{ id, label: v.place.label, json, places: List.map(options, |o| { place: { ..v.place, id: "${v.place.id}#${o.lemma}", note: "${v.place.note} The text's name: ${o.lemma}." }, refs: o.refs, forms: o.forms }) }
}

openbible_auto : Match.Verse, U64 -> List((Str, Str))
openbible_auto = |v, i| {
	id = "o${(i + 1).to_str()}"
	match v.options {
		[best, .. as rest] => {
			second = match rest {
				[s, ..] => s.score
				[] => 0.0
			}
			if best.score >= 0.6 and best.score - second >= 0.1 {
				decision(id, "${v.place.id}#${best.lemma}", "", "possible", "Scored: ${best.lemma} at ${List.len(best.refs).to_str()} of ${List.len(v.refs).to_str()} verses, name similarity ${two(best.similarity)}.")
			} else {
				decision(id, "", "", "", "No name scored clearly best; left for review.")
			}
		}
		[] => decision(id, "", "", "", "No name of the Greek text is at these verses.")
	}
}

pleiades_item : Work.Text, Match.Named, U64 -> Choice
pleiades_item = |text_, n, i| {
	id = "p${(i + 1).to_str()}"
	json = Raw.object([
		("item", Raw.string(id)),
		("name", Raw.string(n.name.lemma)),
		("forms", Raw.array(List.map(dedupe(List.take_first(n.name.forms, 4)), Raw.string))),
		("passages", Raw.string("${List.len(n.name.refs).to_str()}")),
		("examples", Raw.array(List.map(List.take_first(n.name.refs, 3), |r| Raw.string("${r}: ${Work.greek_at(text_, r)} | ${Dict.get(text_.prose, r) ?? ""}")))),
		(
			"candidates",
			Raw.array(
				List.map(
					n.candidates,
					|p| Raw.object([
						("place", Raw.string(p.id)),
						("title", Raw.string(p.label)),
						("type", Raw.string(p.place_type)),
						("at", Raw.string("${p.lat}, ${p.lon}")),
						("description", Raw.string(p.description)),
					]),
				),
			),
		),
	])
	{ id, label: n.name.lemma, json, places: List.map(n.candidates, |p| { place: p, refs: n.name.refs, forms: n.name.forms }) }
}

pleiades_auto : Match.Named, U64 -> List((Str, Str))
pleiades_auto = |n, i| {
	id = "p${(i + 1).to_str()}"
	match n.candidates {
		[only] if n.in_greek == 1 => decision(id, only.id, "", "possible", "The only located Pleiades place with this name in Greek.")
		_ => decision(id, "", "", "", "Not one Pleiades place with this Greek name; left for review (--ai).")
	}
}

decision : Str, Str, Str, Str, Str -> List((Str, Str))
decision = |id, place, greek, confidence, note| [
	("item", Raw.string(id)),
	("place", if place == "" "null" else Raw.string(place)),
	("greek", Raw.string(greek)),
	("confidence", Raw.string(confidence)),
	("note", Raw.string(note)),
]

system_prompt =
	\\You review automatic matches between the place names of an Ancient Greek text and a gazetteer, for a reading app's map.
	\\Each item is either an OpenBible.info place found at some verses (choose which of the listed Greek names is that place's name in the text)
	\\or a Greek name found in the text (choose which listed Pleiades place, if any, the text means here).
	\\Reject a match when the name is a person, a god, a people or an adjective rather than the place, or when no candidate is the place meant.
	\\For each item answer with: item, place (the chosen place id; for OpenBible items the place id given in "place" if one of the names is its name, else null),
	\\lemma (OpenBible items: the chosen lemma, exactly as listed), greek (the place's name as this text spells it, in the nominative, with accents; a phrase if the text names it so,
	\\e.g. "θάλασσα τῆς Γαλιλαίας"; use only words that occur in the text), confidence (certain, probable or possible), and note (one short sentence: why).
	\\Reply with only a JSON array of these objects, one per item, no prose.

ask! = |items_json| {
	user = "Items:\n${items_json}"
	output = run!(
		"env",
		[
			"-u",
			"ANTHROPIC_API_KEY",
			"-C",
			"/tmp",
			"claude",
			"-p",
			"--model",
			model,
			"--system-prompt",
			system_prompt,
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
		],
	)?
	reply = Raw.members(Str.trim(output)) ? |_| Pinax("claude gave no JSON: ${output}")
	if Raw.get(reply, "is_error") == Ok("true") {
		return Err(Pinax("claude failed: ${text(reply, "result")}"))
	}
	answer = text(reply, "result")
	start = Str.split_first(answer, "[").map_ok(|{ after, .. }| "[${after}")
	body = match start {
		Ok(rest) =>
			match Str.split_last(rest, "]") {
				Ok({ before, .. }) => "${before}]"
				Err(_) => rest
			}
		Err(_) => answer
	}
	decisions = List.keep_oks(Raw.items(body) ? |_| Pinax("claude's answer is not a JSON array: ${answer}"), Raw.members)
	Ok(decisions)
}

# The option a decision chose: its place id exactly, or for an OpenBible item (whose options are its place with each
# name) the option with the decision's lemma, else the one whose name is in the decision's Greek, else the best.
resolve = |item, chosen, lemma, greek| {
	exact = List.find_first(item.places, |p| p.place.id == chosen)
	if exact.is_ok() or chosen == "" or chosen == "null" or !List.any(item.places, |p| Str.starts_with(p.place.id, "openbible:")) {
		exact
	} else {
		lemma_of = |p| List.last(Str.split_on(p.place.id, "#")) ?? ""
		words = List.map(Str.split_on(greek, " "), Greek.fold)
		by_lemma = List.find_first(item.places, |p| lemma != "" and Greek.fold(lemma_of(p)) == Greek.fold(lemma))
		by_word = List.find_first(item.places, |p| List.contains(words, Greek.fold(lemma_of(p))) or List.any(p.forms, |f| List.contains(words, Greek.fold(f))))
		match by_lemma {
			Ok(p) => Ok(p)
			Err(_) => if by_word.is_ok() by_word else List.first(item.places).map_err(|_| NotFound)
		}
	}
}

# The Greek a decision gives, if every word of it is in the text; else the first form found (nominatives first).
checked_greek : Set(Str), Str, List(Str) -> Str
checked_greek = |words, greek, forms| {
	ok = greek != "" and List.all(Str.split_on(greek, " "), |w| Set.contains(words, Greek.fold(w)))
	if ok greek else List.first(forms) ?? ""
}

valid_confidence : Str, Str -> Str
valid_confidence = |given, fallback| if List.contains(["certain", "probable", "possible", "uncertain"], given) given else if fallback == "" "possible" else fallback

place_line : Match.Place, Str, Str, Str -> Str
place_line = |p, greek, day, source| {
	(licence, fields) = if source == "openbible" ("CC-BY-4.0", ["label", "lat", "lon", "place_type", "same_as"]) else ("CC-BY-3.0", ["label", "lat", "lon", "place_type"])
	pairs = [
		("id", Raw.string(base_id(p.id))),
		("label", Raw.string(p.label)),
		("greek", Raw.string(greek)),
		("lat", p.lat),
		("lon", p.lon),
		("place_type", Raw.string(p.place_type)),
		("same_as", Raw.array(if p.same_as == "" [] else [Raw.string(p.same_as)])),
		(
			"provenance",
			Raw.array([
				Raw.object(
					[
						("source", Raw.string(source)),
						("url", Raw.string(p.url)),
						("retrieved", Raw.string(day)),
						("licence", Raw.string(licence)),
						("fields", Raw.array(List.map(List.keep_if(fields, |f| (f != "same_as" or p.same_as != "") and (f != "place_type" or p.place_type != "") and ((f != "lat" and f != "lon") or p.lat != "")), Raw.string))),
						("note", Raw.string(Str.trim(List.first(Str.split_on(p.note, " The text's name:")) ?? p.note))),
					],
				),
				Raw.object([
					("source", Raw.string("pinax")),
					("retrieved", Raw.string(day)),
					("licence", Raw.string("CC0-1.0")),
					("fields", Raw.array([Raw.string("greek")])),
					("note", Raw.string("The name as the first work matched to this place spells it.")),
				]),
			]),
		),
	]
	Raw.object(List.keep_if(pairs, |(k, v)| !(v == "\"\"" or v == "[]" or (v == "" and (k == "lat" or k == "lon")))))
}

mention_line : Str, Match.Place, List(Str), Str, Str, Str, Str, Str, Str -> Str
mention_line = |urn, p, refs, greek, confidence, note, by, day, source| {
	(licence, what) = if source == "openbible" ("CC-BY-4.0", "OpenBible.info's verses for this place, where the text names it") else ("CC-BY-3.0", "the passages where the text uses this name")
	how = if by == "scores" "Matched by pinax-import's scores." else "Matched by pinax-import, reviewed by ${by} (pinax/review)."
	Raw.object([
		("from", Raw.string(urn)),
		("relation", Raw.string("mentions")),
		("to", Raw.string(base_id(p.id))),
		("refs", Raw.array(List.map(refs, Raw.string))),
		("greek", Raw.string(greek)),
		(
			"provenance",
			Raw.array([
				Raw.object([
					("source", Raw.string(source)),
					("url", Raw.string(p.url)),
					("retrieved", Raw.string(day)),
					("licence", Raw.string(licence)),
					("fields", Raw.array([Raw.string("to")])),
					("note", Raw.string(what)),
				]),
				Raw.object([
					("source", Raw.string("pinax")),
					("retrieved", Raw.string(day)),
					("licence", Raw.string("CC0-1.0")),
					("fields", Raw.array([Raw.string("refs"), Raw.string("greek")])),
					("confidence", Raw.string(confidence)),
					("note", Raw.string(if note == "" how else "${how} ${note}")),
				]),
			]),
		),
	])
}

# openbible:a15257a#ἱεροσόλυμα (an OpenBible place resolved with one of its names) -> openbible:a15257a.
base_id : Str -> Str
base_id = |id| List.first(Str.split_on(id, "#")) ?? id

# ---------- seed ----------

seed! = |work| {
	seed = read_seed!(work)?
	day = today!({})?
	urn = work_urn!(work, seed)?
	wd = text(seed, "wikidata")
	var $entities = []
	var $links = []

	# The work.
	work_wd = if wd == "" [] else wikidata!(wd)?
	label = if text(seed, "label") != "" text(seed, "label") else wd_label(work_wd)
	composed = Raw.members(Raw.get(seed, "composed") ?? "{}") ?? []
	work_prov = List.concat(
		if wd == "" [] else [statement("wikidata", wd_url(wd), day, "CC0-1.0", ["label", "same_as"], "", "")],
		List.concat(
			if composed == [] [] else [cited(composed, day, ["composed"])],
			[statement("pinax", "", day, "CC0-1.0", List.keep_if(["greek", "description", "archeion"], |f| text(seed, f) != "" or f == "archeion"), "", "Written for pinax; the Greek title as the editions give it.")],
		),
	)
	$entities = List.append(
		$entities,
		("works.jsonl", object([
			("id", Raw.string(urn)),
			("label", Raw.string(label)),
			("greek", Raw.string(text(seed, "greek"))),
			("description", Raw.string(text(seed, "description"))),
			("same_as", Raw.array(if wd == "" [] else [Raw.string("wd:${wd}")])),
			("archeion", Raw.string(work)),
			("composed", if composed == [] "" else date_json(composed)),
			("provenance", Raw.array(work_prov)),
		])),
	)
	p50 = wd_claim_ids(work_wd, "P50")

	# Authors.
	for a in List.keep_oks(Raw.items(Raw.get(seed, "authors") ?? "[]") ?? [], Raw.members) {
		q = text(a, "wikidata")
		$entities = List.append($entities, ("people.jsonl", person!(q, day)?))
		prov = if List.contains(p50, q) {
			statement("wikidata", wd_url(wd), day, "CC0-1.0", [], valid_confidence(text(a, "confidence"), "certain"), "P50 (author). ${text(a, "note")}")
		} else {
			statement("pinax", "", day, "CC0-1.0", [], valid_confidence(text(a, "confidence"), "probable"), text(a, "note"))
		}
		$links = List.append($links, link(urn, "author", "wd:${q}", [], "", [prov]))
	}

	# Where it was written.
	at = Raw.members(Raw.get(seed, "composed_at") ?? "{}") ?? []
	if at != [] {
		place = text(at, "place")
		$entities = List.append($entities, ("places.jsonl", place_record!(place, day)?))
		prov = if text(at, "source") == "" or text(at, "source") == "pinax" {
			statement("pinax", "", day, "CC0-1.0", [], valid_confidence(text(at, "confidence"), "possible"), text(at, "note"))
		} else {
			cited(at, day, [])
		}
		$links = List.append($links, link(urn, "composed_at", place, [], "", [prov]))
	}

	# The timeline: people (their birth and death), events, periods.
	for t in List.keep_oks(Raw.items(Raw.get(seed, "timeline") ?? "[]") ?? [], Raw.members) {
		id = if text(t, "wikidata") != "" "wd:${text(t, "wikidata")}" else text(t, "id")
		kind = text(t, "kind")
		record = if text(t, "wikidata") != "" and Raw.get(t, "when").is_err() {
			if kind == "person" person!(text(t, "wikidata"), day)? else event!(text(t, "wikidata"), kind, day)?
		} else {
			made_event(t, id, if kind == "person" "floruit" else "when", day)
		}
		file = if kind == "person" "people.jsonl" else if kind == "period" "periods.jsonl" else "events.jsonl"
		$entities = List.append($entities, (file, record))
		$links = List.append($links, link(urn, "context", id, [], text(t, "note"), [statement("pinax", "", day, "CC0-1.0", [], "", "On the work's timeline.")]))
	}

	# Artworks and their images.
	for a in List.keep_oks(Raw.items(Raw.get(seed, "art") ?? "[]") ?? [], Raw.members) {
		match artwork!(text(a, "museum"), text(a, "object"), day) {
			Ok({ record, media, id }) => {
				$entities = List.concat($entities, [("artworks.jsonl", record), ("media.jsonl", media)])
				$links = List.append($links, link(id, "related", urn, [], text(a, "caption"), [statement("pinax", "", day, "CC0-1.0", [], "", "Chosen to illustrate the work.")]))
			}
			Err(Pinax(problem)) => warn!("${work}: art ${text(a, "museum")}:${text(a, "object")} left out: ${problem}")?
			Err(e) => warn!("${work}: art ${text(a, "museum")}:${text(a, "object")} left out: ${Str.inspect(e)}")?
		}
	}

	# Manuscripts and their images.
	for m in List.keep_oks(Raw.items(Raw.get(seed, "manuscripts") ?? "[]") ?? [], Raw.members) {
		id = text(m, "id")
		mwd = text(m, "wikidata")
		date = Raw.members(Raw.get(m, "date") ?? "{}") ?? []
		$entities = List.append(
			$entities,
			("manuscripts.jsonl", object([
				("id", Raw.string(id)),
				("label", Raw.string(text(m, "label"))),
				("holder", Raw.string(text(m, "holder"))),
				("shelfmark", Raw.string(text(m, "shelfmark"))),
				("date", if date == [] "" else date_json(date)),
				("material", Raw.string(text(m, "material"))),
				("same_as", Raw.array(if mwd == "" or "wd:${mwd}" == id [] else [Raw.string("wd:${mwd}")])),
				(
					"provenance",
					Raw.array(
						List.concat(
							if mwd == "" [] else [statement("wikidata", wd_url(mwd), day, "CC0-1.0", ["same_as"], "", "")],
							[statement("pinax", "", day, "CC0-1.0", [], "", "Holder, shelfmark and date as the manuscript's catalogues and Wikipedia give them.")],
						),
					),
				),
			])),
		)
		image = Raw.members(Raw.get(m, "image") ?? "{}") ?? []
		shows = List.keep_oks(Raw.items(Raw.get(image, "shows") ?? "[]") ?? [], Raw.text)
		$links = List.append($links, link(id, "contains", urn, [], text(m, "note"), [statement("pinax", "", day, "CC0-1.0", [], "", "The manuscript carries the work.")]))
		if text(image, "commons") != "" {
			match commons!(text(image, "commons"), id, day) {
				Ok({ record, media_id }) => {
					$entities = List.append($entities, ("media.jsonl", record))
					if !List.is_empty(shows) {
						$links = List.append($links, link(media_id, "shows", urn, shows, "", [statement("pinax", "", day, "CC0-1.0", [], "", "The passages visible in the image.")]))
					}
				}
				Err(Pinax(problem)) => warn!("${work}: image of ${id} left out: ${problem}")?
				Err(e) => warn!("${work}: image of ${id} left out: ${Str.inspect(e)}")?
			}
		}
	}

	var $added = 0.U64
	for file in ["works.jsonl", "people.jsonl", "places.jsonl", "events.jsonl", "periods.jsonl", "artworks.jsonl", "media.jsonl", "manuscripts.jsonl"] {
		lines = List.keep_oks($entities, |(f, l)| if f == file Ok(l) else Err(Other))
		if !List.is_empty(lines) {
			$added = $added + add_entities!(file, lines)?
		}
	}
	linked = add_links!($links)?
	say!("${work}: ${$added.to_str()} new records; ${linked}")
}

# An object without its empty members.
object : List((Str, Str)) -> Str
object = |pairs| Raw.object(List.keep_if(pairs, |(_, v)| v != "" and v != "\"\"" and v != "[]"))

link : Str, Str, Str, List(Str), Str, List(Str) -> Str
link = |from, relation, to, refs, note, provenance| object([
	("from", Raw.string(from)),
	("relation", Raw.string(relation)),
	("to", Raw.string(to)),
	("refs", Raw.array(List.map(refs, Raw.string))),
	("note", Raw.string(note)),
	("provenance", Raw.array(provenance)),
])

statement : Str, Str, Str, Str, List(Str), Str, Str -> Str
statement = |source, url, day, licence, fields, confidence, note| object([
	("source", Raw.string(source)),
	("url", Raw.string(url)),
	("retrieved", Raw.string(day)),
	("licence", Raw.string(licence)),
	("fields", Raw.array(List.map(fields, Raw.string))),
	("confidence", Raw.string(confidence)),
	("note", Raw.string(note)),
])

# A statement citing a seed's reference ({ source, url, confidence, note }).
cited : List((Str, Str)), Str, List(Str) -> Str
cited = |s, day, fields| {
	source = if text(s, "source") == "" "pinax" else text(s, "source")
	statement(
		source,
		if source == "pinax" "" else text(s, "url"),
		day,
		if source == "pinax" or source == "wikidata" "CC0-1.0" else "facts",
		fields,
		valid_confidence(text(s, "confidence"), "probable"),
		text(s, "note"),
	)
}

date_json : List((Str, Str)) -> Str
date_json = |d| object([("from", Raw.get(d, "from") ?? "0"), ("to", Raw.get(d, "to") ?? "0"), ("label", Raw.string(text(d, "label")))])

# A pinax event (or period), or a person known only by when they were active (`floruit`), from the seed.
made_event : List((Str, Str)), Str, Str, Str -> Str
made_event = |t, id, field, day| {
	when = Raw.members(Raw.get(t, "when") ?? "{}") ?? []
	object([
		("id", Raw.string(id)),
		("label", Raw.string(text(t, "label"))),
		(field, date_json(when)),
		("provenance", Raw.array([cited(t, day, ["label", field])])),
	])
}

# ---------- Wikidata ----------

wd_url : Str -> Str
wd_url = |q| "https://www.wikidata.org/wiki/${q}"

wikidata! = |q| {
	body = fetch!("https://www.wikidata.org/w/api.php?action=wbgetentities&format=json&props=labels%7Cdescriptions%7Cclaims&languages=en%7Cmul&ids=${q}")?
	entity = at(body, ["entities", q]) ? |_| Pinax("Wikidata has no ${q}")
	Raw.members(entity).map_err(|_| Pinax("Wikidata ${q}: unreadable"))
}

wd_label : List((Str, Str)) -> Str
wd_label = |e| {
	labels = Raw.get(e, "labels") ?? "{}"
	en = text(Raw.members(at(labels, ["en"]) ?? "{}") ?? [], "value")
	if en != "" en else text(Raw.members(at(labels, ["mul"]) ?? "{}") ?? [], "value")
}

wd_description : List((Str, Str)) -> Str
wd_description = |e| text(Raw.members(at(Raw.get(e, "descriptions") ?? "{}", ["en"]) ?? "{}") ?? [], "value")

# The values (ids) of claim `p`.
wd_claim_ids : List((Str, Str)), Str -> List(Str)
wd_claim_ids = |e, p| List.keep_oks(
	Raw.items(at(Raw.get(e, "claims") ?? "{}", [p]) ?? "[]") ?? [],
	|claim| match at(claim, ["mainsnak", "datavalue", "value", "id"]) {
		Ok(raw) => Raw.text(raw)
		Err(_) => Err("none")
	},
)

# The year of claim `p` if it is precise to the year or better (Wikidata's JSON years: -0399 is 399 BCE).
wd_year : List((Str, Str)), Str -> Try(I64, [NoYear])
wd_year = |e, p| {
	claim = at(Raw.get(e, "claims") ?? "{}", [p, "0", "mainsnak", "datavalue", "value"]) ? |_| NoYear
	value = Raw.members(claim) ? |_| NoYear
	precision = U64.from_str(Raw.get(value, "precision") ?? "0") ?? 0
	time = text(value, "time")
	negative = Str.starts_with(time, "-")
	year_text = List.first(Str.split_on(Str.drop_prefix(Str.drop_prefix(time, "+"), "-"), "-")) ?? ""
	year = I64.from_str(year_text) ? |_| NoYear
	if precision < 9 or year == 0 Err(NoYear) else Ok(if negative -year else year)
}

year_range : I64, I64 -> Str
year_range = |from, to| object([("from", from.to_str()), ("to", to.to_str()), ("label", Raw.string(if from == to era(from) else "${era(from)}–${era(to)}"))])

era : I64 -> Str
era = |y| if y < 0 "${(-y).to_str()} BCE" else "${y.to_str()} CE"

person! = |q, day| {
	e = wikidata!(q)?
	born = wd_year(e, "P569")
	died = wd_year(e, "P570")
	Ok(object([
		("id", Raw.string("wd:${q}")),
		("label", Raw.string(wd_label(e))),
		("description", Raw.string(wd_description(e))),
		("born", match born { Ok(y) => year_range(y, y), Err(_) => "" }),
		("died", match died { Ok(y) => year_range(y, y), Err(_) => "" }),
		("provenance", Raw.array([statement("wikidata", wd_url(q), day, "CC0-1.0", [], "", "Label, description, P569 and P570 (dates precise to the year only).")])),
	]))
}

event! = |q, kind, day| {
	e = wikidata!(q)?
	start = wd_year(e, "P580")
	end = wd_year(e, "P582")
	point = wd_year(e, "P585")
	inception = wd_year(e, "P571")
	(from, to, which) = match (start, end, point, inception) {
		(Ok(a), Ok(b), _, _) => (a, b, "P580/P582")
		(Ok(a), Err(_), _, _) => (a, a, "P580")
		(_, _, Ok(a), _) => (a, a, "P585")
		(_, _, _, Ok(a)) => (a, a, "P571")
		_ => return Err(Pinax("Wikidata ${q} has no year (P580/P582, P585 or P571); give the seed a \"when\""))
	}
	Ok(object([
		("id", Raw.string("wd:${q}")),
		("label", Raw.string(wd_label(e))),
		("description", Raw.string(wd_description(e))),
		("when", year_range(from, to)),
		("provenance", Raw.array([statement("wikidata", wd_url(q), day, "CC0-1.0", [], "", "Label, description and ${which}${if kind == "period" " (a period)" else ""}.")])),
	]))
}

# A place record for a composition place: Pleiades (its JSON), OpenBible (the cached dump) or Wikidata (P625).
place_record! = |id, day|
	match Str.split_first(id, ":") {
		Ok({ before: "pleiades", after: n }) => {
			url = "https://pleiades.stoa.org/places/${n}"
			body = Raw.members(fetch!("${url}/json")?) ? |_| Pinax("Pleiades ${n}: unreadable")
			point = Raw.items(Raw.get(body, "reprPoint") ?? "[]") ?? []
			(lon, lat) = match point {
				[a, b] => (a, b)
				_ => ("", "")
			}
			types = List.keep_oks(Raw.items(Raw.get(body, "placeTypes") ?? "[]") ?? [], Raw.text)
			Ok(object([
				("id", Raw.string(id)),
				("label", Raw.string(text(body, "title"))),
				("lat", Match.round5(lat)),
				("lon", Match.round5(lon)),
				("place_type", Raw.string(List.first(types) ?? "")),
				("provenance", Raw.array([statement("pleiades", url, day, "CC-BY-3.0", [], "", "Pleiades title: ${text(body, "title")}.")])),
			]))
		}
		Ok({ before: "openbible", after: key }) => {
			found = Match.openbible_by_id(read!("${cache_dir}/openbible-ancient.jsonl")?, key) ? |_| Pinax("OpenBible has no ${key}")
			Ok(place_line(found, "", day, "openbible"))
		}
		Ok({ before: "wd", after: q }) => {
			e = wikidata!(q)?
			coord = Raw.members(at(Raw.get(e, "claims") ?? "{}", ["P625", "0", "mainsnak", "datavalue", "value"]) ?? "{}") ?? []
			Ok(object([
				("id", Raw.string(id)),
				("label", Raw.string(wd_label(e))),
				("lat", Match.round5(Raw.get(coord, "latitude") ?? "")),
				("lon", Match.round5(Raw.get(coord, "longitude") ?? "")),
				("provenance", Raw.array([statement("wikidata", wd_url(q), day, "CC0-1.0", [], "", "Label and P625.")])),
			]))
		}
		_ => Err(Pinax("composition place ${id}: use a pleiades:, openbible: or wd: id"))
	}

# ---------- museums ----------

artwork! = |museum, object_id, day| {
	(api, json) = match museum {
		"met" => {
			url = "https://collectionapi.metmuseum.org/public/collection/v1/objects/${object_id}"
			(url, Raw.members(fetch!(url)?) ? |_| Pinax("unreadable"))
		}
		"cma" => {
			url = "https://openaccess-api.clevelandart.org/api/artworks/${object_id}"
			(url, Raw.members(at(fetch!(url)?, ["data"]) ? |_| Pinax("no data")) ? |_| Pinax("unreadable"))
		}
		"aic" => {
			url = "https://api.artic.edu/api/v1/artworks/${object_id}?fields=id,title,artist_display,date_display,medium_display,credit_line,place_of_origin,main_reference_number,is_public_domain,image_id"
			(url, Raw.members(at(fetch!(url)?, ["data"]) ? |_| Pinax("no data")) ? |_| Pinax("unreadable"))
		}
		_ => return Err(Pinax("museum ${museum}: use met, cma or aic"))
	}
	a = match museum {
		"met" => {
			open = Raw.get(json, "isPublicDomain") == Ok("true")
			{ open, id: "met:${object_id}", title: text(json, "title"), artist: text(json, "artistDisplayName"), date: text(json, "objectDate"), culture: text(json, "culture"), medium: text(json, "medium"), accession: text(json, "accessionNumber"), credit: text(json, "creditLine"), page: "https://www.metmuseum.org/art/collection/search/${object_id}", image: text(json, "primaryImageSmall"), name: "The Metropolitan Museum of Art" }
		}
		"cma" => {
			creators = Raw.members(List.first(Raw.items(Raw.get(json, "creators") ?? "[]") ?? []) ?? "{}") ?? []
			web = Raw.members(at(Raw.get(json, "images") ?? "{}", ["web"]) ?? "{}") ?? []
			{ open: text(json, "share_license_status") == "CC0", id: "cma:${text(json, "accession_number")}", title: text(json, "title"), artist: text(creators, "description"), date: text(json, "creation_date"), culture: Raw.text(List.first(Raw.items(Raw.get(json, "culture") ?? "[]") ?? []) ?? "\"\"") ?? "", medium: text(json, "technique"), accession: text(json, "accession_number"), credit: text(json, "creditline"), page: text(json, "url"), image: text(web, "url"), name: "The Cleveland Museum of Art" }
		}
		_ => {
			image_id = text(json, "image_id")
			{ open: Raw.get(json, "is_public_domain") == Ok("true"), id: "aic:${object_id}", title: text(json, "title"), artist: text(json, "artist_display"), date: text(json, "date_display"), culture: text(json, "place_of_origin"), medium: text(json, "medium_display"), accession: text(json, "main_reference_number"), credit: text(json, "credit_line"), page: "https://www.artic.edu/artworks/${object_id}", image: if image_id == "" "" else "https://www.artic.edu/iiif/2/${image_id}/full/843,/0/default.jpg", name: "Art Institute of Chicago" }
		}
	}
	if !a.open {
		return Err(Pinax("not open access (public domain / CC0) at ${a.name}"))
	}
	if a.image == "" {
		return Err(Pinax("no image"))
	}
	key = slug(Str.drop_prefix(a.id, "${museum}:"))
	cache = "media/${museum}/${key}.jpg"
	(width, height) = cached_image!(a.image, cache)?
	record = object([
		("id", Raw.string(a.id)),
		("label", Raw.string(a.title)),
		("museum", Raw.string(a.name)),
		("accession", Raw.string(a.accession)),
		("page_url", Raw.string(a.page)),
		("artist", Raw.string(a.artist)),
		("date_label", Raw.string(a.date)),
		("culture", Raw.string(a.culture)),
		("medium", Raw.string(a.medium)),
		("credit_line", Raw.string(a.credit)),
		("provenance", Raw.array([statement(museum, api, day, "CC0-1.0", [], "", "")])),
	])
	media = object([
		("id", Raw.string("media:${museum}:${key}")),
		("label", Raw.string(a.title)),
		("of", Raw.string(a.id)),
		("source_url", Raw.string(a.image)),
		("page_url", Raw.string(a.page)),
		("width", width.to_str()),
		("height", height.to_str()),
		("licence", Raw.string("CC0-1.0")),
		("credit", Raw.string(Str.join_with(List.keep_if([a.name, a.credit], |s| s != ""), ", "))),
		("cache", Raw.string(cache)),
		("provenance", Raw.array([statement(museum, api, day, "CC0-1.0", [], "", "")])),
	])
	Ok({ record, media, id: a.id })
}

# ---------- Wikimedia Commons ----------

commons! = |file, of, day| {
	title = if Str.starts_with(file, "File:") file else "File:${file}"
	api = "https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo&iiprop=url%7Csize%7Cextmetadata&iiurlwidth=1200&titles=${encode(title)}"
	body = fetch!(api)?
	pages = Raw.members(at(body, ["query", "pages"]) ? |_| Pinax("no pages")) ? |_| Pinax("unreadable")
	info = Raw.members(at(List.first(List.map(pages, |(_, v)| v)) ?? "{}", ["imageinfo", "0"]) ? |_| Pinax("${title} is not on Commons")) ? |_| Pinax("unreadable")
	meta = Raw.members(Raw.get(info, "extmetadata") ?? "{}") ?? []
	value = |key| strip_tags(text(Raw.members(Raw.get(meta, key) ?? "{}") ?? [], "value"))
	licence = match value("License") {
		"pd" => "PD"
		"cc0" => "CC0-1.0"
		"cc-by-3.0" => "CC-BY-3.0"
		"cc-by-4.0" => "CC-BY-4.0"
		"cc-by-sa-3.0" => "CC-BY-SA-3.0"
		"cc-by-sa-4.0" => "CC-BY-SA-4.0"
		other => return Err(Pinax("licence ${value("LicenseShortName")} (${other}) is not one pinax accepts"))
	}
	full = if text(info, "thumburl") != "" text(info, "thumburl") else text(info, "url")
	source = List.first(Str.split_on(full, "?")) ?? full
	name = Str.drop_prefix(title, "File:")
	key = slug(match Str.split_last(name, ".") {
		Ok({ before, .. }) => before
		Err(_) => name
	})
	ext = if Str.ends_with(source, ".png") or Str.ends_with(source, ".PNG") ".png" else ".jpg"
	cache = "media/commons/${key}${ext}"
	(width, height) = cached_image!(source, cache)?
	media_id = "media:commons:${key}"
	# Commons' Artist field often renders a creator template twice ("Unknown authorUnknown author").
	artist = value("Artist")
	half = Str.from_utf8_lossy(List.take_first(Str.to_utf8(artist), Str.count_utf8_bytes(artist) // 2))
	author = if Str.count_utf8_bytes(artist) > 0 and "${half}${half}" == artist half else artist
	record = object([
		("id", Raw.string(media_id)),
		("label", Raw.string(Str.drop_prefix(title, "File:"))),
		("of", Raw.string(of)),
		("source_url", Raw.string(source)),
		("page_url", Raw.string(text(info, "descriptionurl"))),
		("width", width.to_str()),
		("height", height.to_str()),
		("licence", Raw.string(licence)),
		("licence_url", Raw.string(value("LicenseUrl"))),
		("credit", Raw.string(clip(value("Credit"), 200))),
		("author", Raw.string(clip(author, 200))),
		("cache", Raw.string(cache)),
		("provenance", Raw.array([statement("commons", text(info, "descriptionurl"), day, licence, [], "", "Licence: ${value("LicenseShortName")} (Commons extmetadata).")])),
	])
	Ok({ record, media_id })
}

# The image at `url` cached at pinax/<cache> (downloaded once), and its size.
cached_image! = |url, cache| {
	path = "${media_root}/${cache}"
	if !(Path.exists!(Path.utf8(path)) ?? Bool.False) {
		dir = Str.join_with(List.drop_last(Str.split_on(path, "/"), 1), "/")
		Path.create_all!(Path.utf8(dir)) ? |_| Pinax("cannot create ${dir}")
		download!(url, path)?
	}
	bytes = Path.read_bytes!(Path.utf8(path)) ? |_| Pinax("cannot read ${path}")
	Image.size(bytes).map_err(|_| Pinax("${path} is not a JPEG or PNG"))
}

# ---------- prototype ----------

prototype! = |build, context, aliases| {
	index = Raw.members(read!("${build}/pinax.json")?) ? |_| Pinax("${build}/pinax.json: unreadable")
	var $bundles = []
	for entry in List.keep_oks(Raw.items(Raw.get(index, "works") ?? "[]") ?? [], Raw.members) {
		archeion = text(entry, "archeion")
		id = List.fold(aliases, archeion, |acc, a| match Str.split_first(a, "=") {
			Ok({ before, after }) => if before == archeion after else acc
			Err(_) => acc
		})
		$bundles = List.append($bundles, (id, read!("${build}/${text(entry, "path")}")?))
	}
	existing = read!(context)?
	root = Str.join_with(List.drop_last(Str.split_on(context, "/"), 2), "/")
	out = Prototype.merge(existing, $bundles) ? |problem| Pinax(problem)
	# Copy the images the entries point at.
	Path.create_all!(Path.utf8("${root}/data/img/pinax")) ? |_| Pinax("cannot create ${root}/data/img/pinax")
	for (pair, to) in out.images {
		target = "${root}/${to}"
		(from, url) = match Str.split_first(pair, "\t") {
			Ok({ before, after }) => (before, after)
			Err(_) => (pair, "")
		}
		if Str.contains(out.json, to) and !(Path.exists!(Path.utf8(target)) ?? Bool.False) {
			_ = cached_image!(url, from)?
			bytes = Path.read_bytes!(Path.utf8("${media_root}/${from}")) ? |_| Pinax("cannot read ${media_root}/${from}")
			Path.write_bytes!(Path.utf8(target), bytes) ? |_| Pinax("cannot write ${target}")
		}
	}
	write!(context, out.json)?
	say!("${context}: ${List.len($bundles).to_str()} works from pinax (${out.summary}); ${List.len(out.images).to_str()} images in data/img/pinax")
}

# ---------- data files ----------

# Adds the records of `lines` whose id is new to pinax/data/<file>, keeping it sorted by id; how many were new.
add_entities! = |file, lines| {
	path = "${data_dir}/${file}"
	existing = if Path.exists!(Path.utf8(path)) ?? Bool.False lines_of(read!(path)?) else []
	var $by_id = Dict.from_list(List.map(existing, |l| (id_of(l), l)))
	# Another record's id in `same_as` (two OpenBible places for one Wikidata item) is left out.
	var $claimed = Set.from_list(List.join(List.map(existing, |l| texts_of(l, "same_as"))))
	var $new = 0.U64
	for l in lines {
		id = id_of(l)
		if !Dict.contains($by_id, id) {
			own = texts_of(l, "same_as")
			free = List.keep_if(own, |q| !Set.contains($claimed, q))
			line = if List.len(free) == List.len(own) {
				l
			} else if List.is_empty(free) {
				Raw.object(List.keep_if(Raw.members(l) ?? [], |(k, _)| k != "same_as")).replace_each(",\"same_as\"]", "]")
			} else {
				Raw.object(List.map(Raw.members(l) ?? [], |(k, v)| if k == "same_as" (k, Raw.array(List.map(free, Raw.string))) else (k, v)))
			}
			$by_id = Dict.insert($by_id, id, line)
			$claimed = Set.union($claimed, Set.from_list(free))
			$new = $new + 1
		}
	}
	sorted = List.sort_with(Dict.to_list($by_id), |(a, _), (b, _)| compare(a, b))
	write!(path, Str.join_with(List.map(sorted, |(_, l)| "${l}\n"), ""))?
	Ok($new)
}

# Adds the links of `lines` not yet stated to pinax/data/links.jsonl (sorted by from, relation, to); a mention
# already there without `greek` gains it, with the statement for it.
add_links! = |lines| {
	path = "${data_dir}/links.jsonl"
	existing = if Path.exists!(Path.utf8(path)) ?? Bool.False lines_of(read!(path)?) else []
	var $by_key = Dict.from_list(List.map(existing, |l| (link_key(l), l)))
	var $new = 0.U64
	var $greek = 0.U64
	for l in lines {
		k = link_key(l)
		match Dict.get($by_key, k) {
			Ok(old) => {
				m = Raw.members(old) ?? []
				n = Raw.members(l) ?? []
				if Raw.get(m, "greek").is_err() and Raw.get(n, "greek").is_ok() {
					greek = Raw.get(n, "greek") ?? "\"\""
					statements = List.concat(
						Raw.items(Raw.get(m, "provenance") ?? "[]") ?? [],
						List.keep_if(Raw.items(Raw.get(n, "provenance") ?? "[]") ?? [], |s| Str.contains(s, "\"greek\"")),
					)
					updated = List.concat(
						List.keep_if(List.map(m, |(key, v)| if key == "provenance" (key, Raw.array(statements)) else (key, v)), |(key, _)| key != "provenance"),
						[("greek", greek), ("provenance", Raw.array(statements))],
					)
					$by_key = Dict.insert($by_key, k, Raw.object(updated))
					$greek = $greek + 1
				}
			}
			Err(_) => {
				$by_key = Dict.insert($by_key, k, l)
				$new = $new + 1
			}
		}
	}
	sorted = List.sort_with(Dict.to_list($by_key), |(a, _), (b, _)| compare(a, b))
	write!(path, Str.join_with(List.map(sorted, |(_, l)| "${l}\n"), ""))?
	Ok("${$new.to_str()} new links${if $greek > 0 ", ${$greek.to_str()} given their Greek" else ""}")
}

lines_of : Str -> List(Str)
lines_of = |content| List.keep_if(List.map(Str.split_on(content, "\n"), Str.trim), |l| l != "")

texts_of : Str, Str -> List(Str)
texts_of = |line, key| List.keep_oks(Raw.items(Raw.get(Raw.members(line) ?? [], key) ?? "[]") ?? [], Raw.text)

id_of : Str -> Str
id_of = |line| text(Raw.members(line) ?? [], "id")

link_key : Str -> Str
link_key = |line| {
	m = Raw.members(line) ?? []
	"${text(m, "from")}\t${text(m, "relation")}\t${text(m, "to")}"
}

# ---------- the work, its seed ----------

read_seed! = |work| {
	path = "${seeds_dir}/${work}.json"
	Raw.members(read!(path)?).map_err(|problem| Pinax("${path}: ${problem}"))
}

# The folder of a generated work (the first <work>-<model>/ with units.jsonl).
work_dir! = |work| {
	entries = Path.list!(Path.utf8(works_dir)) ? |_| Pinax("cannot list ${works_dir}")
	folders = List.sort_with(List.map(entries, |e| e.display()), compare)
	match List.find_first(folders, |f| Str.starts_with(List.last(Str.split_on(f, "/")) ?? "", "${work}-")) {
		Ok(folder) => Ok(folder)
		Err(_) => Err(Pinax("no ${works_dir}/${work}-<model>/"))
	}
}

read_work! = |work| {
	dir = work_dir!(work)?
	Ok(Work.read(read!("${dir}/units.jsonl")?, read!("${dir}/output.conllu")?))
}

# The seed's "work" URN, else the CTS work of the generated work's input (config.json).
work_urn! = |work, seed|
	if text(seed, "work") != "" {
		Ok(text(seed, "work"))
	} else {
		dir = work_dir!(work)?
		config = Raw.members(read!("${dir}/config.json")?) ?? []
		name = List.last(Str.split_on(text(config, "input"), "/")) ?? ""
		match Str.split_on(name, ".") {
			[group, w, ..] if Str.starts_with(group, "tlg") => Ok("urn:cts:greekLit:${group}.${w}")
			_ => Err(Pinax("${dir}/config.json: no CTS input; give the seed a \"work\" URN"))
		}
	}

# ---------- helpers ----------

text : List((Str, Str)), Str -> Str
text = |m, key| Raw.text(Raw.get(m, key) ?? "\"\"") ?? ""

# The raw value at `path` in JSON `json`: member names, or indexes ("0") into arrays.
at : Str, List(Str) -> Try(Str, [Missing])
at = |json, path|
	match path {
		[] => Ok(json)
		[step, .. as rest] => {
			trimmed = Str.trim(json)
			next = if Str.starts_with(trimmed, "[") {
				i = U64.from_str(step) ? |_| Missing
				List.get(Raw.items(trimmed) ? |_| Missing, i) ? |_| Missing
			} else {
				Raw.get(Raw.members(trimmed) ? |_| Missing, step)?
			}
			at(next, rest)
		}
	}

two : F64 -> Str
two = |x| {
	hundredths = F64.round_to_i64_try(x * 100.0) ?? 0
	(I64.to_f64(hundredths) / 100.0).to_str()
}

dedupe : List(Str) -> List(Str)
dedupe = |items| List.fold(items, [], |acc, x| if List.contains(acc, x) acc else List.append(acc, x))

slug : Str -> Str
slug = |name| {
	bytes = Str.to_utf8(Greek.fold(name))
	var $out = []
	for b in bytes {
		keep = (b >= 'a' and b <= 'z') or (b >= '0' and b <= '9') or b == '.'
		if keep {
			$out = List.append($out, b)
		} else if List.last($out) != Ok('-') {
			$out = List.append($out, '-')
		}
	}
	trimmed = Str.from_utf8_lossy(List.take_first($out, 60))
	Str.from_utf8_lossy(trim_dashes(Str.to_utf8(trimmed)))
}

trim_dashes : List(U8) -> List(U8)
trim_dashes = |bytes|
	match bytes {
		['-', .. as rest] => trim_dashes(rest)
		_ =>
			match List.last(bytes) {
				Ok('-') => trim_dashes(List.drop_last(bytes, 1))
				Ok('.') => trim_dashes(List.drop_last(bytes, 1))
				_ => bytes
			}
	}

strip_tags : Str -> Str
strip_tags = |html| {
	var $out = []
	var $inside = Bool.False
	for b in Str.to_utf8(html) {
		if b == '<' {
			$inside = Bool.True
		} else if b == '>' {
			$inside = Bool.False
		} else if !$inside {
			$out = List.append($out, if b == '\n' ' ' else b)
		}
	}
	Str.trim(Str.from_utf8_lossy($out).replace_each("&amp;", "&").replace_each("&quot;", "\"").replace_each("&#039;", "'").replace_each("&nbsp;", " "))
}

clip : Str, U64 -> Str
clip = |s, n| if Str.count_utf8_bytes(s) <= n s else Str.from_utf8_lossy(List.take_first(Str.to_utf8(s), n))

# Percent-encodes a Commons title for a URL query.
encode : Str -> Str
encode = |s| {
	hex = Str.to_utf8("0123456789ABCDEF")
	var $out = []
	for b in Str.to_utf8(s) {
		plain = (b >= 'a' and b <= 'z') or (b >= 'A' and b <= 'Z') or (b >= '0' and b <= '9') or b == '-' or b == '_' or b == '.' or b == ':'
		if plain {
			$out = List.append($out, b)
		} else if b == ' ' {
			$out = List.append($out, '_')
		} else {
			$out = List.concat($out, ['%', List.get(hex, U8.to_u64(b // 16)) ?? '0', List.get(hex, U8.to_u64(b % 16)) ?? '0'])
		}
	}
	Str.from_utf8_lossy($out)
}

compare = |a, b| compare_bytes(Str.to_utf8(a), Str.to_utf8(b))

compare_bytes = |a, b|
	match (a, b) {
		([], []) => Same
		([], _) => Before
		(_, []) => After
		([x, .. as xs], [y, .. as ys]) => if x < y Before else if x > y After else compare_bytes(xs, ys)
	}

# ---------- effects ----------

run! = |program, args|
	match Cmd.new_str(program).args_str(args).exec_output!() {
		Ok(output) => Ok(output.stdout_utf8)
		Err(NonZeroExitCode(details)) => Err(Pinax("${program} failed (exit ${details.exit_code.to_str()}): ${Str.trim(details.stderr_utf8_lossy)}"))
		Err(_) => Err(Pinax("${program} could not be started"))
	}

fetch! = |url| run!("curl", ["--silent", "--show-error", "--fail", "--location", "--retry", "3", "--max-time", "120", "--user-agent", agent, url])

download! = |url, path| {
	_ = run!("curl", ["--silent", "--show-error", "--fail", "--location", "--retry", "3", "--max-time", "600", "--user-agent", agent, "--output", path, url])?
	Ok({})
}

today! = |{}| Ok(Str.trim(run!("date", ["+%F"])?))

read! = |path| Path.read_utf8!(Path.utf8(path)).map_err(|_| Pinax("cannot read ${path}"))

write! = |path, content| Path.write_utf8!(Path.utf8(path), content).map_err(|_| Pinax("cannot write ${path}"))

say! = |line| Stdout.line!(line).map_err(|_| Pinax("could not write to stdout"))

warn! = |line| Stderr.line!(line).map_err(|_| Pinax("could not write to stderr"))
