# pinax's schema: the kinds of entity, the file each lives in, its fields, the id schemes it may use, and the
# relations a link may state. docs/plans/pinax/README.md explains each choice; Validate checks records against this.
Schema :: [].{

	Kind : [Work, Person, Place, Manuscript, Artwork, Event, Period, Media]

	# Text: a non-empty string. Texts: an array of them. Url: an http(s) URL. Day: YYYY-MM-DD. Date: a year range
	# { from, to, label? } (negative years BCE, no year 0). Number: any JSON number. Count: a positive integer.
	# Id: an id in a known scheme (`id_problem`). Ids: an array of them. Licence: an id from Licence.allowed. Path: a
	# media cache path (`path_problem`). Choice: one of the strings given. Source: an id from sources.jsonl. Fields:
	# names of the record's other fields. Provenance: a non-empty array of provenance objects (`provenance`).
	FieldType : [Text, Texts, Url, Day, Date, Number, Count, Id, Ids, Licence, Path, Choice(List(Str)), Source, Fields, Provenance]

	Field : { name : Str, type : FieldType, required : Bool }

	Spec : { kind : Kind, name : Str, file : Str, schemes : List(Str), fields : List(Field) }

	# Every entity kind, in the order of its file name.
	specs : List(Spec)
	specs = [
		{
			kind: Work,
			name: "work",
			file: "works.jsonl",
			schemes: ["urn"],
			fields: List.concat(
				common,
				[
					opt("archeion", Text),
					opt("edition", Text),
					opt("language", Id),
					opt("composed", Date),
				],
			),
		},
		{ kind: Person, name: "person", file: "people.jsonl", schemes: ["wd", "pinax"], fields: List.concat(common, [opt("born", Date), opt("died", Date), opt("floruit", Date)]) },
		{ kind: Place, name: "place", file: "places.jsonl", schemes: ["pleiades", "openbible", "wd", "pinax"], fields: List.concat(common, [opt("lat", Number), opt("lon", Number), opt("place_type", Text)]) },
		{
			kind: Manuscript,
			name: "manuscript",
			file: "manuscripts.jsonl",
			schemes: ["ga", "tm", "diktyon", "ms", "wd"],
			fields: List.concat(common, [req("holder", Text), req("shelfmark", Text), opt("date", Date), opt("siglum", Text), opt("material", Text)]),
		},
		{
			kind: Artwork,
			name: "artwork",
			file: "artworks.jsonl",
			schemes: ["met", "cma", "aic", "art"],
			fields: List.concat(
				common,
				[
					req("museum", Text),
					req("accession", Text),
					req("page_url", Url),
					opt("artist", Text),
					opt("date_label", Text),
					opt("culture", Text),
					opt("medium", Text),
					opt("credit_line", Text),
				],
			),
		},
		{ kind: Event, name: "event", file: "events.jsonl", schemes: ["wd", "pinax"], fields: List.concat(common, [req("when", Date)]) },
		{ kind: Period, name: "period", file: "periods.jsonl", schemes: ["periodo", "wd", "pinax"], fields: List.concat(common, [req("when", Date), opt("coverage", Text)]) },
		{
			kind: Media,
			name: "media",
			file: "media.jsonl",
			schemes: ["media"],
			fields: List.concat(
				common,
				[
					req("of", Id),
					req("source_url", Url),
					opt("page_url", Url),
					req("width", Count),
					req("height", Count),
					req("licence", Licence),
					opt("licence_url", Url),
					opt("credit", Text),
					opt("author", Text),
					opt("caveat", Text),
					req("cache", Path),
				],
			),
		},
	]

	# A link: `from` stands in `relation` to `to`, at `refs` of the work at either end (the `from` end if both are
	# works). A ref is a passage ref of the work's units, or a range `<ref>-<ref>` in units order. `greek`: the name as
	# the work writes it at those refs (a mention of a place or person).
	link_fields : List(Field)
	link_fields = [
		req("from", Id),
		req("relation", Choice(List.map(relations, |r| r.name))),
		req("to", Id),
		opt("refs", Texts),
		opt("greek", Text),
		opt("note", Text),
		req("provenance", Provenance),
	]

	# A source of data: `dataset` (records copied or derived from it; `url` names the record), `reference` (facts
	# cited from it), or `editorial` (pinax's own reading, which `note` explains; no record URL).
	source_fields : List(Field)
	source_fields = [
		req("id", Text),
		req("label", Text),
		req("url", Url),
		req("kind", Choice(source_kinds)),
		opt("licence", Licence),
		opt("credit", Text),
		opt("terms_url", Url),
	]

	source_kinds : List(Str)
	source_kinds = ["dataset", "reference", "editorial"]

	# One statement of where a record (or the `fields` of it named) comes from.
	provenance_fields : List(Field)
	provenance_fields = [
		req("source", Source),
		opt("url", Url),
		req("retrieved", Day),
		req("licence", Licence),
		opt("fields", Fields),
		opt("confidence", Choice(confidences)),
		opt("note", Text),
		opt("quote", Text),
	]

	# How sure an identification or attribution is, most sure first. `traditional`: what tradition holds, which
	# scholarship doubts.
	confidences : List(Str)
	confidences = ["certain", "probable", "possible", "traditional", "uncertain"]

	Refs : [Required, Optional, Never]

	Relation : { name : Str, from : List(Kind), to : List(Kind), refs : Refs }

	relations : List(Relation)
	relations = [
		{ name: "author", from: [Work], to: [Person], refs: Never },
		{ name: "composed_at", from: [Work], to: [Place], refs: Never },
		{ name: "composed_in", from: [Work], to: [Period], refs: Never },
		{ name: "set_at", from: [Work], to: [Place], refs: Optional },
		{ name: "features", from: [Work], to: [Person], refs: Optional },
		{ name: "mentions", from: [Work], to: [Person, Place, Event, Period, Work], refs: Required },
		{ name: "context", from: [Work], to: [Event, Period, Person], refs: Never },
		{ name: "contains", from: [Manuscript], to: [Work], refs: Optional },
		{ name: "shows", from: [Media], to: [Work], refs: Required },
		{ name: "depicts", from: [Artwork], to: [Person, Place, Event, Work], refs: Optional },
		{ name: "related", from: [Artwork], to: [Work, Person, Place, Event, Period], refs: Optional },
		{ name: "born_at", from: [Person], to: [Place], refs: Never },
		{ name: "died_at", from: [Person], to: [Place], refs: Never },
		{ name: "active_at", from: [Person], to: [Place], refs: Never },
		{ name: "participant", from: [Person], to: [Event], refs: Never },
		{ name: "took_place_at", from: [Event], to: [Place], refs: Never },
		{ name: "during", from: [Event], to: [Period], refs: Never },
	]

	# Why `id` is not an id in a known scheme. Schemes:
	#   urn:cts:<namespace>:<textgroup>.<work>[:<book>]   a CTS work URN, as Archeion's works use (no edition)
	#   wd:Q<n>            Wikidata               pleiades:<n>     Pleiades place      openbible:<id>  OpenBible.info
	#   ga:<n>             Gregory-Aland number (P66, 01, 33, L1043)                   tm:<n>          Trismegistos
	#   diktyon:<n>        Pinakes/Diktyon        ms:<holder>:<shelfmark>  a manuscript with none of those
	#   met:<n>, aic:<n>   museum object ids      cma:<accession>  Cleveland           art:<museum>:<object>  others
	#   periodo:p0<id>     PeriodO period         pinax:<slug>     pinax's own record  media:<source>:<key>
	# Slugs are lowercase ASCII letters, digits, `.` and `-`.
	id_problem : Str -> Try({}, Str)
	id_problem = |id| {
		(prefix, rest) = match Str.split_first(id, ":") {
			Ok({ before, after }) => (before, after)
			Err(_) => return Err("${id} has no scheme prefix")
		}
		good = match prefix {
			"urn" => cts_work(rest)
			"wd" => Str.starts_with(rest, "Q") and digits(Str.drop_prefix(rest, "Q"))
			"pleiades" | "tm" | "diktyon" | "met" | "aic" => digits(rest)
			"openbible" => slug(rest)
			"ga" => gregory_aland(rest)
			"cma" => all_bytes(rest, |b| b == '.' or (b >= '0' and b <= '9'))
			"periodo" => Str.starts_with(rest, "p0") and slug(rest)
			"pinax" => slug(rest)
			"ms" | "art" | "media" => two_slugs(rest)
			_ => return Err("${id} uses no known scheme")
		}
		if good Ok({}) else Err("${id} is not a valid ${prefix} id")
	}

	# The scheme of `id` (its prefix).
	scheme : Str -> Str
	scheme = |id|
		match Str.split_first(id, ":") {
			Ok({ before, .. }) => before
			Err(_) => ""
		}

	# Why `path` is not a media cache path: relative, under media/, of lowercase ASCII, digits, `.`, `-`, `_`, `/`.
	path_problem : Str -> Try({}, Str)
	path_problem = |path|
		if !Str.starts_with(path, "media/") or Str.contains(path, "..") or Str.contains(path, "//") {
			Err("cache path ${path} must be relative, under media/, without .. or //")
		} else if !all_bytes(path, |b| (b >= 'a' and b <= 'z') or (b >= '0' and b <= '9') or b == '.' or b == '-' or b == '_' or b == '/') {
			Err("cache path ${path} may use only a-z, 0-9, ., -, _ and /")
		} else {
			Ok({})
		}

	spec : Kind -> Spec
	spec = |kind|
		match List.find_first(specs, |s| s.kind == kind) {
			Ok(found) => found
			Err(_) => { kind, name: "", file: "", schemes: [], fields: [] }
		}

	relation : Str -> Try(Relation, [NotFound])
	relation = |name| List.find_first(relations, |r| r.name == name).map_err(|_| NotFound)
}

# The fields every entity has. `same_as`: the same entity's ids in other schemes (a work's Wikidata item, a place's
# OpenBible id); no two records may claim the same one.
common : List(Schema.Field)
common = [
	req("id", Id),
	req("label", Text),
	opt("greek", Text),
	opt("description", Text),
	opt("same_as", Ids),
	req("provenance", Provenance),
]

req : Str, Schema.FieldType -> Schema.Field
req = |name, type| { name, type, required: Bool.True }

opt : Str, Schema.FieldType -> Schema.Field
opt = |name, type| { name, type, required: Bool.False }

all_bytes : Str, (U8 -> Bool) -> Bool
all_bytes = |text, ok| !Str.is_empty(text) and List.all(Str.to_utf8(text), ok)

digits : Str -> Bool
digits = |text| all_bytes(text, |b| b >= '0' and b <= '9')

slug : Str -> Bool
slug = |text| all_bytes(text, |b| (b >= 'a' and b <= 'z') or (b >= '0' and b <= '9') or b == '.' or b == '-')

two_slugs : Str -> Bool
two_slugs = |text|
	match Str.split_first(text, ":") {
		Ok({ before, after }) => slug(before) and slug(after)
		Err(_) => Bool.False
	}

# urn:cts:greekLit:tlg0059.tlg003 without its "urn:": a namespace, then a text group and work and no edition, and
# optionally a book (urn:cts:greekLit:tlg0012.tlg001:24), for a book Archeion generates as its own work when
# another book of the same work already holds the whole work's URN.
cts_work : Str -> Bool
cts_work = |rest|
	match Str.split_on(rest, ":") {
		["cts", namespace, work, book] => book != "" and digits(book) and cts_work("cts:${namespace}:${work}")
		["cts", namespace, work] =>
			all_bytes(namespace, |b| (b >= 'a' and b <= 'z') or (b >= 'A' and b <= 'Z'))
				and List.len(Str.split_on(work, ".")) == 2
					and all_bytes(work, |b| (b >= 'a' and b <= 'z') or (b >= '0' and b <= '9') or b == '.')
		_ => Bool.False
	}

# P<n> (papyri), 0<n> (majuscules), <n> (minuscules), L<n> (lectionaries).
gregory_aland : Str -> Bool
gregory_aland = |text|
	if Str.starts_with(text, "P") digits(Str.drop_prefix(text, "P"))
	else if Str.starts_with(text, "L") digits(Str.drop_prefix(text, "L"))
	else digits(text)
