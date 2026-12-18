# Builds a work's citation from its OGA input path and OGA's bibliographic table (data/oga/urn_cts.xml), or, for an
# edition OGA lacks whose treebank Archeion annotates itself (data/treebanks/), from that folder's table in OGA's format.
# Every field comes from the table or from the fixed rules below; nothing is typed per work.
Citation :: [].{

	Text : { urn : Str, author : Str, title : Str, labels : List(Str), edition : Str, repository : Str, repository_url : Str, snapshot : Str, license : Str, reader_url : Str, source_url : Str }
	Annotations : { name : Str, version : Str, creator : Str, layers : Str, doi : Str, url : Str, license : Str }
	Generated : { model : Str, prompts : Str }
	Work : { text : Text, annotations : Annotations, generated : Generated }

	table_path : Str
	table_path = "data/oga/urn_cts.xml"

	# Bibliographic entries, in OGA's format, of the editions in `own_treebanks`. Callers read both tables.
	own_table_path : Str
	own_table_path = "data/treebanks/urn_cts.xml"

	# Editions OGA has no treebank of, annotated by Archeion (scripts/treebank/, data/treebanks/README.md): the CTS id,
	# the canonical-greekLit commit its text was taken at, the annotation's date (its version) and model.
	own_treebanks : List({ id : Str, commit : Str, version : Str, model : Str })
	own_treebanks = [{ id: "tlg0031.tlg002.perseus-grc2", commit: "2c4cd8a912023aa9eff69a3e7dc12d5e6453d04b", version: "2026-12-18", model: "claude-sonnet-5" }]

	own_treebank : Str -> Bool
	own_treebank = |id| List.any(own_treebanks, |t| t.id == id)

	annotation_name = "Opera Graeca Adnotata"
	annotation_version = "v0.2.0"
	annotation_creator = "Giuseppe G. A. Celano"
	annotation_layers = "tokenization, sentence segmentation, lemmas, morphology, and dependency syntax"
	annotation_doi = "10.5281/zenodo.14206061"
	generated_layers = "prose and literal translations and contextual glosses"
	license = "CC BY-SA 4.0"

	annotations_for : Str -> Annotations
	annotations_for = |id|
		match List.find_first(own_treebanks, |t| t.id == id) {
			Ok(own) => {
				name: "Archeion treebank",
				version: own.version,
				creator: "Lyceum (Archeion), annotated by ${own.model} in the AGDT conventions of Opera Graeca Adnotata",
				layers: annotation_layers,
				doi: "",
				url: "https://github.com/lyceum-quest/archeion/tree/master/data/treebanks",
				license,
			}
			Err(_) => { name: annotation_name, version: annotation_version, creator: annotation_creator, layers: annotation_layers, doi: annotation_doi, url: "https://doi.org/${annotation_doi}", license }
		}

	# `tlg0031.tlg003.perseus-grc2.tok01_sentence-seg01_annotated_lemma.conllu` -> `tlg0031.tlg003.perseus-grc2`
	cts_id : Str -> Try(Str, [NoCtsId(Str), ..])
	cts_id = |input| {
		file = List.last(Str.split_on(input, "/")) ?? input
		match Str.split_on(file, ".") {
			[group, work, edition, ..] =>
				if group != "" and work != "" and Str.contains(edition, "-grc") {
					Ok("${group}.${work}.${edition}")
				} else {
					Err(NoCtsId(input))
				}
			_ => Err(NoCtsId(input))
		}
	}

	# The original repositories as OGA v0.2.0 bundles them (original_Greek_files/README.md), pinned to its snapshot tags.
	repository_for : Str -> Try({ repository : Str, snapshot : Str }, [NoSourceRepository(Str), ..])
	# Archeion's own treebanks name the canonical-greekLit commit their text was taken at instead.
	repository_for = |id|
		match List.find_first(own_treebanks, |t| t.id == id) {
			Ok(own) => Ok({ repository: "PerseusDL/canonical-greekLit", snapshot: own.commit })
			Err(_) => oga_repository_for(id)
		}

	oga_repository_for = |id|
		if Str.contains(id, ".perseus-grc") {
			Ok({ repository: "PerseusDL/canonical-greekLit", snapshot: "0.0.11376425141" })
		} else if Str.contains(id, ".1st1K-grc") {
			Ok({ repository: "OpenGreekAndLatin/First1KGreek", snapshot: "1.1.11352615003" })
		} else {
			Err(NoSourceRepository(id))
		}

	build : Str, Str, Str, Str -> Try(Work, [NoCtsId(Str), NoSourceRepository(Str), UnknownWork(Str), DuplicateWork(Str), MissingField(Str, Str), ..])
	build = |table, input, model, prompts| {
		id = cts_id(input)?
		entry = entry_for(table, id)?
		source = repository_for(id)?
		path = match Str.split_on(id, ".") {
			[group, work, ..] => "data/${group}/${work}/${id}.xml"
			_ => ""
		}
		labels = List.keep_if(Str.split_on(field(entry, "title_labels"), "_"), |label| label != "")
		text = {
			urn: "urn:cts:greekLit:${id}",
			author: required(id, "author", field(entry, "author"))?,
			title: required(id, "title_from_print_edition", field(entry, "title_from_print_edition"))?,
			labels,
			edition: required(id, "printed_edition", field(entry, "printed_edition"))?,
			repository: source.repository,
			repository_url: if own_treebank(id) "https://github.com/${source.repository}/tree/${source.snapshot}" else "https://github.com/${source.repository}/releases/tag/${source.snapshot}",
			snapshot: source.snapshot,
			license,
			reader_url: "https://scaife.perseus.org/reader/urn:cts:greekLit:${id}/",
			source_url: "https://github.com/${source.repository}/blob/${source.snapshot}/${path}",
		}
		_ = required(id, "model", model)?
		_ = required(id, "prompts", prompts)?
		Ok({ text, annotations: annotations_for(id), generated: { model, prompts } })
	}

	entry_for = |table, id|
		match Str.split_on(table, "<urn_cts>${id}</urn_cts>") {
			[_, after] => Ok(List.first(Str.split_on(after, "</work>")) ?? "")
			[_] => Err(UnknownWork(id))
			_ => Err(DuplicateWork(id))
		}

	field = |entry, name|
		match Str.split_on(entry, "<${name}>") {
			[_, rest, ..] => unescape(Str.trim(List.first(Str.split_on(rest, "</${name}>")) ?? ""))
			_ => ""
		}

	required = |id, name, value| if value == "" Err(MissingField(id, name)) else Ok(value)

	unescape = |value|
		value
			.replace_each("&lt;", "<")
			.replace_each("&gt;", ">")
			.replace_each("&quot;", "\"")
			.replace_each("&apos;", "'")
			.replace_each("&amp;", "&")

	to_json : Work -> Str
	to_json = |citation| {
		text = citation.text
		labels = Str.join_with(List.map(text.labels, json_string), ",")
		text_json = "{\"urn\":${json_string(text.urn)},\"author\":${json_string(text.author)},\"title\":${json_string(text.title)},\"titleLabels\":[${labels}],\"edition\":${json_string(text.edition)},\"repository\":${json_string(text.repository)},\"repositoryUrl\":${json_string(text.repository_url)},\"snapshot\":${json_string(text.snapshot)},\"license\":${json_string(text.license)},\"readerUrl\":${json_string(text.reader_url)},\"sourceUrl\":${json_string(text.source_url)}}"
		a = citation.annotations
		annotations_json = "{\"name\":${json_string(a.name)},\"version\":${json_string(a.version)},\"creator\":${json_string(a.creator)},\"layers\":${json_string(a.layers)},\"doi\":${json_string(a.doi)},\"url\":${json_string(a.url)},\"license\":${json_string(a.license)}}"
		generated_json = "{\"name\":\"Aristos\",\"layers\":${json_string(generated_layers)},\"model\":${json_string(citation.generated.model)},\"prompts\":${json_string(citation.generated.prompts)},\"license\":${json_string(license)}}"
		"{\"text\":${text_json},\"annotations\":${annotations_json},\"generated\":${generated_json}}"
	}

	json_string : Str -> Str
	json_string = |value| {
		escaped = value
			.replace_each("\\", "\\\\")
			.replace_each("\"", "\\\"")
			.replace_each("\n", "\\n")
			.replace_each("\r", "\\r")
			.replace_each("\t", "\\t")

		"\"${escaped}\""
	}
}
