import Dataset
import Licence
import Raw
import Schema

# What the apps load: for each work with an Archeion preload id, a bundle of everything pinax links to it, and an
# index of the bundles. Build only from data that validates.
#
# A work's bundle holds the work, every record linked to it, the places and periods those people, events,
# manuscripts and artworks are linked to, the media of any of them, every link among them, and the sources and
# licences their provenance names. Records are passed through as they are in the data, grouped by kind and sorted
# by id; links keep their order in links.jsonl.
Bundle :: [].{

	format : Str
	format = "pinax-bundle-v1"

	index_format : Str
	index_format = "pinax-v1"

	# The index (pinax.json) and each work's bundle, as (its archeion id, its JSON). Bundles go to
	# pinax/<archeion>.json beside the index, as the index's `path` says.
	build : Dataset.Data -> { index : Str, bundles : List((Str, Str)) }
	build = |data| {
		kinds = Dict.from_list(List.map(data.entities, |(kind, line)| (Dataset.text(line, "id"), kind)))
		works = List.sort_with(
			List.keep_if(data.entities, |(kind, line)| kind == Work and Dataset.text(line, "archeion") != ""),
			|(_, a), (_, b)| compare(Dataset.text(a, "archeion"), Dataset.text(b, "archeion")),
		)
		bundles = List.map(
			works,
			|(_, work)| {
				archeion = Dataset.text(work, "archeion")
				(archeion, bundle(data, kinds, work))
			},
		)
		entries = List.map(
			works,
			|(_, work)| {
				archeion = Dataset.text(work, "archeion")
				Raw.object([
					("archeion", Raw.string(archeion)),
					("work", Raw.string(Dataset.text(work, "id"))),
					("label", Raw.string(Dataset.text(work, "label"))),
					("path", Raw.string("pinax/${archeion}.json")),
				])
			},
		)
		index = Raw.object([
			("format", Raw.string(index_format)),
			("bundle_format", Raw.string(format)),
			("works", Raw.array(entries)),
		])
		{ index: "${index}\n", bundles: List.map(bundles, |(name, json)| (name, "${json}\n")) }
	}
}

bundle : Dataset.Data, Dict(Str, Schema.Kind), Dataset.Line -> Str
bundle = |data, kinds, work| {
	id = Dataset.text(work, "id")
	kind_of = |key| Dict.get(kinds, key) ?? Work
	ends = |line| (Dataset.text(line, "from"), Dataset.text(line, "to"))

	var $members = Set.from_list([id])
	for line in data.links {
		(from, to) = ends(line)
		if from == id {
			$members = Set.insert($members, to)
		} else if to == id {
			$members = Set.insert($members, from)
		}
	}
	first_ring = $members
	for line in data.links {
		(from, to) = ends(line)
		reaches = match (kind_of(from), kind_of(to)) {
			(Person, Place) | (Event, Place) | (Event, Period) | (Manuscript, Place) | (Artwork, Place) | (Person, Period) => Bool.True
			_ => Bool.False
		}
		if reaches and Set.contains(first_ring, from) {
			$members = Set.insert($members, to)
		}
	}
	for (kind, line) in data.entities {
		if kind == Media and Set.contains($members, Dataset.text(line, "of")) {
			$members = Set.insert($members, Dataset.text(line, "id"))
		}
	}
	members = $members

	entities = List.sort_with(
		List.keep_if(data.entities, |(_, line)| Set.contains(members, Dataset.text(line, "id"))),
		|(_, a), (_, b)| compare(Dataset.text(a, "id"), Dataset.text(b, "id")),
	)
	links = List.keep_if(
		data.links,
		|line| {
			(from, to) = ends(line)
			Set.contains(members, from) and Set.contains(members, to)
		},
	)
	lines = List.concat(List.map(entities, |(_, line)| line), links)
	statements = List.join(List.map(lines, |line| List.keep_oks(Raw.items(Raw.get(line.members, "provenance") ?? "[]") ?? [], Raw.members)))
	cited = |key| List.keep_if(List.map(statements, |statement| Raw.text(Raw.get(statement, key) ?? "\"\"") ?? ""), |text| text != "")
	source_ids = Set.from_list(cited("source"))
	licence_ids = Set.from_list(
		List.concat(
			cited("licence"),
			List.keep_oks(entities, |(kind, line)| if kind == Media Ok(Dataset.text(line, "licence")) else Err(NotMedia)),
		),
	)
	sources = List.keep_if(data.sources, |line| Set.contains(source_ids, Dataset.text(line, "id")))
	licences = List.map(
		List.keep_if(Licence.allowed, |entry| Set.contains(licence_ids, entry.id)),
		|entry| Raw.object([
			("id", Raw.string(entry.id)),
			("name", Raw.string(entry.name)),
			("url", Raw.string(entry.url)),
			("attribution", if entry.attribution "true" else "false"),
			("share_alike", if entry.share_alike "true" else "false"),
		]),
	)
	groups = List.map(
		Schema.specs,
		|spec| (
			Str.drop_suffix(spec.file, ".jsonl"),
			Raw.array(List.keep_oks(entities, |(kind, line)| if kind == spec.kind Ok(line.raw) else Err(Other))),
		),
	)
	Raw.object(
		List.concat(
			[
				("format", Raw.string(Bundle.format)),
				("work", Raw.string(id)),
				("archeion", Raw.string(Dataset.text(work, "archeion"))),
			],
			List.concat(
				groups,
				[
					("links", Raw.array(List.map(links, |line| line.raw))),
					("sources", Raw.array(List.map(sources, |line| line.raw))),
					("licences", Raw.array(licences)),
				],
			),
		),
	)
}

compare : Str, Str -> [Before, Same, After]
compare = |a, b| compare_bytes(Str.to_utf8(a), Str.to_utf8(b))

compare_bytes : List(U8), List(U8) -> [Before, Same, After]
compare_bytes = |a, b|
	match (a, b) {
		([], []) => Same
		([], _) => Before
		(_, []) => After
		([x, .. as xs], [y, .. as ys]) => if x < y Before else if x > y After else compare_bytes(xs, ys)
	}
