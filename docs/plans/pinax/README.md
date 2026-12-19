# pinax

pinax (πίναξ, "catalogue", after Callimachus' *Pinakes*) is a linked index of everything known about an ancient
work: the work, its authors, when and where it was composed, the places, people and events it mentions (by passage),
the manuscripts and papyri that carry it (with images), artworks related to it, and the periods around it. The
reading apps (Lyceum Study, Lyceum) show it as context around any work. Every record says where it comes from and
under what licence.

Status: filling in. The schema, the validator, the bundle builder and the importer (`pinax/import/`, with a seed per
work in `pinax/seeds/`) are in place; the generated works have their places, and the newer ones their dates, authors,
timelines, art and manuscripts. Nothing is in a release yet (see [Wiring into the preload](#wiring-into-the-preload)).

`~/src/lyceum-prototype/data/context.json` (with its `SOURCES.md`) was the prototype. pinax keeps its content but not
its shape. The prototype nests everything under each work, so Athens, Socrates or Codex Sinaiticus is copied into
every work that touches them. pinax stores each entity once, under a stable id, and states every connection as a
link.

## Layout

```text
pinax/
  package/            Roc package: Schema, Licence, Dataset, Validate, Bundle, Raw
  cli/main.roc        pinax validate | build
  data/               the dataset, one JSON object per line
    sources.jsonl     where data comes from (Wikidata, Pleiades, a museum, pinax's own reading, ...)
    works.jsonl  people.jsonl  places.jsonl  manuscripts.jsonl
    artworks.jsonl  events.jsonl  periods.jsonl  media.jsonl
    links.jsonl       every relation between two records
  build/              built bundles (git-ignored)
  media/              cached copies of images (git-ignored)
```

**One file per entity kind, not one per work.** Most entities are shared between works: the New Testament books
share places, people, manuscripts and periods, and Plato's dialogues share Athens and Socrates. Per-work files would
repeat them and let the copies drift apart. With one file per kind, each id is defined once, and the validator can
check that it is unique and that every link points at a defined record. JSON Lines keeps each record on one line,
so diffs, reviews and merges work record by record. Keep each file sorted by `id` (and `links.jsonl` by `from`, then
`relation`, then `to`) so that additions from separate branches merge cleanly. Per-work views are a build product
(the bundles), not a storage format.

## Ids

Every record has one id, written `<scheme>:<value>`, and it is unique across all files. An entity takes the
authority id that is most specific to its kind. Its ids in other schemes go in `same_as`, and no two records may
claim the same one.

| Kind | Schemes, in order of preference | Example |
|---|---|---|
| work | CTS work URN, as Archeion's imports use (no edition); a book Archeion generates as its own work, when another book holds the whole work's URN, adds `:<book>` (`urn:cts:greekLit:tlg0012.tlg001:24`) and claims no Wikidata item | `urn:cts:greekLit:tlg0059.tlg003`; `same_as: ["wd:Q267634"]` |
| person | Wikidata, else `pinax:` | `wd:Q859` |
| place | Pleiades, OpenBible.info, Wikidata, else `pinax:` | `pleiades:579885`, `openbible:a15257a` |
| manuscript | Gregory-Aland (NT), Trismegistos, Pinakes/Diktyon, Wikidata, else `ms:<holder>:<shelfmark>` | `ga:P66`, `ga:01`, `tm:<n>`, `ms:bodleian:ms-e-d-clarke-39` |
| artwork | museum and object id | `met:436105`, `cma:1916.992`, `aic:106578`, `art:<museum>:<object>` |
| event | Wikidata, else `pinax:` | `wd:Q3110066`, `pinax:founding-of-the-academy` |
| period | PeriodO, Wikidata, else `pinax:` | `periodo:p06c6g3jkgs`, `wd:Q843745` |
| media | `media:<source>:<key>` | `media:commons:kriton-beginning-clarke-plato` |

A work also has `archeion`, its preload corpus id (`crito`, the `<work>` of `conllu/generated/<work>-<model>/`), and
optionally `edition`, the edition whose citation scheme its refs follow (`urn:cts:greekLit:tlg0059.tlg003.perseus-grc2`).
`pinax:` ids are for records no authority has. Use them sparingly: once an authority id exists, move the record to it
and keep the old id in `same_as`. `Schema.id_problem` holds the exact syntax of each scheme.

## Records

Every entity has `id`, `label` (English), and `provenance`, and may have `greek`, `description` and `same_as`. Then,
by kind (`pinax/package/Schema.roc` is the authority):

- **work**: `archeion`, `edition`, `language` (a Wikidata id), `composed` (a date range).
- **person**: `born`, `died`, `floruit` (date ranges).
- **place**: `lat`, `lon` (both or neither), `place_type`.
- **manuscript**: `holder`, `shelfmark` (both required), `date`, `siglum`, `material`.
- **artwork**: `museum`, `accession`, `page_url` (required), `artist`, `date_label`, `culture`, `medium`, `credit_line`.
- **event**: `when` (required).
- **period**: `when` (required), `coverage` (where the period applies, as the authority words it).
- **media**: an image of a record. `of` (the record it shows), `source_url` (the exact file used), `page_url` (its
  page at the source), `width`, `height` (of `source_url`, in pixels), `licence`, `licence_url` (if the item's
  licence differs from the canonical URL, e.g. a specific Commons deed), `credit`, `author`, `caveat`, and `cache`.

A **date range** is `{ "from": -399, "to": -387, "label": "after 399 BCE ..." }`. Years are whole, negative years
are BCE, there is no year 0, and `from <= to`. Uncertainty is shown by the width of the range, and `label` says it in
words. Wikidata's JSON uses the same year numbering (`-0399` is 399 BCE). PeriodO and SPARQL results use ISO
astronomical years (`-0403` is 404 BCE) and must be converted.

### Links

```json
{"from":"urn:cts:greekLit:tlg0059.tlg003","relation":"mentions","to":"pleiades:1332",
 "refs":["45~5","53~5-53~6","54~1-54~2"],"note":"Crito's friends in Thessaly could shelter Socrates.",
 "provenance":[...]}
```

A link states that `from` stands in `relation` to `to`, with its own provenance. `note` is the caption the apps show
for this connection, and `greek` (on a mention) the name as the work writes it there; an artwork's reason for appearing beside a work goes here, not on the artwork. Each relation
has a fixed direction and fixed kinds at each end (`Schema.relations`):

| Relation | From → to | Refs |
|---|---|---|
| `author` | work → person | never |
| `composed_at`, `composed_in` | work → place, period | never |
| `set_at` | work → place | optional |
| `features` | work → person (speaker, character) | optional |
| `mentions` | work → person, place, event, period, work | required |
| `context` | work → event, period, person (the background on its timeline) | never |
| `contains` | manuscript → work (no refs: the whole work) | optional |
| `shows` | media → work (the text visible in an image) | required |
| `depicts`, `related` | artwork → work, person, place, event (`related`: also period) | optional |
| `born_at`, `died_at`, `active_at` | person → place | never |
| `participant` | person → event | never |
| `took_place_at`, `during` | event → place, period | never |

**Refs** are Archeion's own passage refs, exactly as in the work's `units.jsonl` (`1.1` for the New Testament,
`43~15` for the *Crito*, `1.17.9` for the *Meditations*), or a range `<ref>-<ref>` of two of them in units order
(`john` `1.1-1.14`). They belong to the work at the `from` end, or else at the `to` end. The validator checks every
ref against that work's units, so refs can only be given for works Archeion has generated. Refs into other works,
such as the *Iliad* line that Socrates' dream quotes, wait until those works exist here.

### Provenance

Every entity and every link has a non-empty `provenance` list. Each statement is:

| Field | |
|---|---|
| `source` | an id from `sources.jsonl` |
| `url` | the exact record used (an API URL or page), required except for editorial statements |
| `retrieved` | `YYYY-MM-DD`: when it was retrieved, or when an editorial statement was made |
| `licence` | the licence of what was taken (below) |
| `fields` | the fields this statement covers, if not the whole record (e.g. coordinates from Pleiades, label from Wikidata) |
| `confidence` | `certain`, `probable`, `possible`, `traditional` (what tradition holds and scholarship doubts), `uncertain` |
| `note`, `quote` | how the value was read (which property, which statement was preferred); a short quote from a reference |

A source's `kind` is one of three. A `dataset` is something records are copied or derived from (Wikidata, Pleiades,
OpenBible, PeriodO, museum APIs, Commons). A `reference` is something facts are cited from but not copied (Wikipedia,
the SEP, a library catalogue). `editorial` is pinax's own reading. Editorial statements are the identification of a
name in the text with a place, an artwork chosen to illustrate a work, or a composition place inferred from an
author's life. They need a `note` saying what was decided and why, and they are released under CC0 1.0, the most permissive
licence the inputs allow: they are pinax's own statements and copy no wording from any source (a `quote` from a
reference stays under that reference's terms), so nothing obliges share-alike. Archeion's texts keep their own licence.
Most links in the sample are editorial. That is expected: the authorities give the entities, and the connections to
passages are pinax's contribution.

## Licences

All derived data must be free to use, commercially too. `pinax/package/Licence.roc` lists the accepted licences:
`CC0-1.0`, `PD`, `PD-Art`, `CC-BY-3.0`, `CC-BY-4.0`, `CC-BY-SA-3.0`, `CC-BY-SA-4.0`, and `facts` (facts cited from a
reference, nothing copied; never valid for an image). Some licences are refused, with a reason: non-commercial (NC),
no-derivatives (ND), and all rights reserved. Any other licence is refused until it is added to the list. Adding one
is a decision about what the apps may show, so make it deliberately.

For media, the validator also checks the following. A licence that requires attribution needs a `credit` or
`author`. `PD-Art` (a faithful photograph of a public-domain work, as Commons tags it) needs a `caveat` that says why
the image is free and which stricter source must not be used in its place. An example is the Clarke Plato: the
Commons copy is PD-Art, but the Bodleian's own images are CC BY-NC 4.0. Share-alike items (e.g. a CC BY-SA facsimile)
pass, and the bundle's licence list tells the apps that adaptations must keep the licence.

## Media and the cache

Images are referenced, not committed. `source_url` is the file pinax would cache: a web-size derivative where the
source offers one (Met `web-large`, CMA `_web`), else the original. `cache` is where a copy goes, relative to
`pinax/` and under `media/` (`media/commons/kriton-beginning-clarke-plato.jpg`), in lowercase ASCII. `pinax/media/` is
git-ignored. A future `pinax fetch` task will download each `source_url` into its cache path, record its SHA-256,
and pack the copies into the release beside the bundles. Until then the apps can hotlink `source_url`, which every
source in the sample allows.

## Commands

```sh
kai run pinax-validate     # pinax/data against the schema, the licences and conllu/generated's units
kai run pinax-build        # validate, then pinax/build/pinax.json and pinax/build/pinax/<work>.json
kai run check-pinax        # type-check the CLI and package
kai run pinax -- validate <data-dir> [<works-dir>]
kai run pinax -- build <data-dir> <works-dir> <out-dir>
```

`validate` prints every problem as `<file>:<line>: <problem>` and exits 1 if there are any. The checks are: unknown,
missing or mistyped fields; id syntax and the schemes allowed for each kind; duplicate ids and `same_as` claims;
provenance (a known source, a URL for non-editorial sources, a date, an accepted licence, `fields` that name real
fields); media licence rules and unique cache paths; links (both ends defined, the relation fits their kinds, refs
required or forbidden as the relation says, each ref or range in its work's units, no link stated twice); and that
each `archeion` id names a generated work.

## Bundles: how the apps consume pinax

`build` writes an index and one bundle per work that has an `archeion` id:

```text
pinax.json           {"format":"pinax-v1","bundle_format":"pinax-bundle-v1",
                      "works":[{"archeion":"crito","work":"urn:cts:...","label":"Crito","path":"pinax/crito.json"}]}
pinax/crito.json     {"format":"pinax-bundle-v1","work":...,"archeion":"crito",
                      "works":[...],"people":[...],"places":[...],"manuscripts":[...],"artworks":[...],
                      "events":[...],"periods":[...],"media":[...],"links":[...],"sources":[...],"licences":[...]}
```

A bundle holds the work; every record linked to it; the places and periods that those people, events, manuscripts
and artworks link to (Socrates' place of death, the trial's period); the media of any of them; every link among
them; and the sources and licences their provenance names. Records pass through exactly as stored, so the apps see
the same fields and provenance as the data. The build has no timestamps and a stable order, so the same commit
always gives the same bytes.

An app loads `pinax.json` once and fetches a work's bundle when the work is opened. It can then show, for example:
a map of the places in `mentions` links (jumping to their refs); the passages a place appears at; a timeline from
`composed`, `context`, `during` and the people's dates; manuscripts with their images and the refs each image
`shows`; artworks with each link's `note` as the caption. Every item can be credited from its record's
`credit`/`author`, its licence (from `licences`) and its source (from `sources`). Items with `confidence` other than
`certain` should say so.

## Wiring into the preload

Not done yet. To ship pinax with Lyceum Study:

1. `scripts/build-corpus-preload.roc` (and so `kai run preload` and `release-preload`) runs `Bundle.build` on
   `pinax/data` after validating it against the works it packs, and writes `pinax.json` and `pinax/<work>.json` into
   the preload beside `difficulty.json`. `corpora.json` names it with a `pinaxPath`, as it names `difficultyPath`. A
   validation failure stops the release.
2. The `preload-release` workflow adds `check-pinax`.
3. If cached media ship, `pinax fetch` (to be written) fills `pinax/media/` and the release packs the copies with a
   checksum list. Otherwise the apps hotlink `source_url`, and only sources that allow it may be used.
4. The release notes state pinax's sources and licences, as for every release (`docs/rules.md`). The bundles'
   `sources` and `licences` give them.
5. Lyceum Study reads `pinaxPath` and treats a missing file as "no context", so older preloads keep working. Lyceum
   (the reader) can import the same bundles later.

## Filling it in

Each step only adds lines to `pinax/data`. Validate after each one.

1. The works: one record per generated work, with its CTS URN, `archeion`, Wikidata item and composition range.
2. Authors and the people the works mention or feature (Wikidata).
3. Places: OpenBible.info for the New Testament (CC BY 4.0, with its confidence score mapped to `confidence`) and
   Pleiades for the classical works, each with mention links by ref. The prototype has these for all ten works.
4. Manuscripts: Gregory-Aland numbers for the New Testament (P45, P46, P52, P66, P72, P74, P75, 01, 02, ...), with
   Trismegistos and Pinakes/Diktyon numbers in `same_as`. Commons images go in `media` with `shows` refs.
5. Artworks from museum open-access APIs (CC0 only), and events and periods from Wikidata and PeriodO for each
   work's timeline.
6. Importing in bulk: `pinax/import/main.roc` (`kai run pinax-context -- <work>`; see PIPELINE.md) reads a work's
   seed, fills in each record and its `provenance` from the API response it read, and matches the places.
