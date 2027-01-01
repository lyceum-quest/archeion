# Data pipeline

Archeion holds the whole path from source corpora to what the apps serve. The apps generate no data:

- **Lyceum Study** (the study app) pins a preload release in its `preload.lock.json` and fetches it.
- **conllu-viz** (the CoNLL-U visualizer) pins a `conllu-viz-v*` release in its `data.lock.json`.
- **Lyceum** (the reader at lyceum.quest) is deployed the databases imported here and published as `v*` releases.

Tasks run with `kai run <task>` (or `kai workflow <workflow>`); see `Kaifile.roc`. Settings come from the
environment or a git-ignored `.env` (copy `.env.example`).

## Generation

`kai run generate -- <work> <config.json> <passage-count|all>` glosses sentences and translates canonical passages
(verses or sections, from OGA's citation layer in `data/oga/refs/`) into `conllu/generated/<work>-<model>/`:
`output.conllu`, `units.jsonl` (passages with token IDs and prose and literal translations), `config.json` (model,
source, prompts), and `costs.tsv`. It resumes from its checkpoints; missing work makes model calls. A passage made of
whole sentences is their translations joined, with no call; any other is sent as one group per sentence, and a reply
that leaves out a sentence (`scripts/generate/Coverage.roc`) is rejected and retried. `kai run check-passages`
applies the same check to every generated work (`release-staging` runs it first) and names each passage that fails.
Work configs are in `scripts/generate/works/`. `RESEARCH.md` and `experiments/` record how the prompts and models
were chosen.

### Token corrections

OGA's annotation is automatic, and some of its source texts carry print conventions and artefacts it cannot analyse:
Westcott-Hort prints each book's opening words and inscriptions in unaccented capitals (`ΕΝ ΑΡΧΗ`, tagged as two
nominative nouns, lemma `αρχη`), Plato's speaker labels stand as sentences of their own (`ΣΩ .`), and crases have
lost their coronis (`κ ἀγὼ`, `τ ἀληθῆ`). `kai run check-tokens` names every such token in the generated works:
words in plain capitals, bare lemmas, capitals or digits inside a word, lone consonants, verbs tagged as nouns or with
a case outside participles, parts of speech that disagree with their tags, ExD or APOS hung on punctuation,
sentences without exactly one root, and lemmas that do not fit their form at all (OGA's lemmatiser sometimes picks a
related word: πεπληροφορημένων as βεβαίως, τήρησον as φυλάσσω; the heuristic and its allowed forms are in
`scripts/generate/Greek.roc`, `lemma_fits`).

`kai run fix-tokens -- conllu/generated/<work>-<model>` corrects a work in place: it applies
`conllu/corrections/<work>-<model>.tsv` (one row per token, with a note for the reviewer; the format is at the top of
`scripts/generate/fix-tokens.roc`), joins crases (κ ἀγὼ → κἀγὼ), rejoins elision marks the source split off as
words (τέκν ’ → τέκνʼ), and folds speaker labels into `# speaker = ΣΩ` and `# speaker_name = Socrates` on the
sentences they introduce. Words split at a line break (ἀνθρώ - πων) are joined by correction rows. Run it after `adopt-apo` (which brings the labels back
from OGA) and before releasing; a second run changes nothing. The corrections are machine-made from context, like the
glosses, and want human review.

Wrong translations are corrected in `conllu/corrections/<work>-<model>.translations.tsv`, one row each: the sentence (by
one of its tokens) or passage, `prose` or `literal`, the words as they were (`*` for all of them), the words now, and why.
A passage row with `*` and `=` joins its sentences' translations again, naming each speaker once. `fix-tokens` applies
them with the token corrections and says when a row no longer finds its text.

### Continuing a work with apo (stopgap)

[apo](https://github.com/lyceum-quest/apo) 0.1.0 glosses and translates OGA CoNLL-U with any model, but writes no
literal translations, no `config.json`, and its own folder layout. Until Archeion and apo settle on one format,
`adopt-apo` continues a work here with apo's output for its later sentences, and the work then imports and releases
as before:

1. Give apo the work from the first sentence after this one's last: the OGA file's sentences from that token on as
   `<work>.conllu`, OGA's citations from that token on as `<work>.refs.tsv`, and the work's guidance as
   `<work>.context.md`. Use the same model as the work, and `"works": { "<work>": { "label_separator": ":" } }`.
2. `apo run --count N` as often as needed; it resumes.
3. `kai run adopt-apo -- <apo-output>/<work>/<model> conllu/generated/<work>-<model>` appends apo's sentences
   (renumbered after the work's own) and passages, and copies apo's output to `<work>-<model>/apo/<first token>/`.
   Run it again after each apo session: everything from apo's first token on is replaced.
4. `kai workflow release-staging`, then `release-production`, as for any work.

To start a work rather than continue one, `kai run apo-work -- <oga-input> <work> <title> <works-dir>` writes the
whole work as apo reads it: the OGA text, each token's passage as `scripts/Passages.roc` groups it (with its label,
which apo reads from a third column since db5718a), and `apo/works/<work>/context.md`. Then run apo (db5718a or
later, which translates every sentence of a passage), and
`kai run adopt-apo -- <apo-output>/<work>/<model> conllu/generated/<work>-<model> --new <oga-input> <title>`, with the OGA
input as a path from this repository (`../OGA/...`); it writes the work's `config.json`. Then
`kai run lyceum-import-config -- conllu/generated/<work>-<model>` adds its Lyceum import config. A work needs its OGA
citations in `data/oga/refs/` first (`kai run vendor-oga-refs`).

apo's passages have an empty `literal`, which Lyceum shows as no literal translation. `config.json` keeps describing
the work's first generation; each `apo/<first token>/output.conllu` names the model and
apo version of the sentences from that token on. A later session needs no earlier workspace: start its text at the
token after the work's last.

### Treebanks OGA lacks

Where OGA has no treebank of an edition (the Westcott-Hort Gospel of Mark), Archeion annotates one itself with
`kai run treebank` (`scripts/treebank/`), in OGA's format, from a Perseus TEI file vendored in `data/perseus/`:

```sh
kai run treebank -- extract data/perseus/<cts-id>.xml <dir>/skeleton.conllu <dir>/refs.tsv   # OGA tokenization, t_N ids
kai run treebank -- annotate <dir>/skeleton.conllu <dir>/refs.tsv <run> [--part K/N]          # model calls; resumes
kai run treebank -- assemble <run> <run>/assembled.conllu                                     # tags, AuxC fix, checks
kai run treebank -- repair <run> <run>/assembled.conllu                                       # one call per flagged sentence
kai run treebank -- assemble <run> <run>/final.conllu
kai run treebank -- oga <run>/final.conllu data/treebanks/<cts-id>.conllu
kai run treebank -- export <run> data/treebanks/runs/<cts-id>                                 # costs.tsv, replies.jsonl
```

The refs go to `data/treebanks/refs/<cts-id>.tsv`, the edition's bibliographic entry to `data/treebanks/urn_cts.xml`,
and the edition into `Citation.own_treebanks` (`scripts/Citation.roc`), which `Passages.roc` and the citations then
follow. From there the work is started with `apo-work` like any other, with `data/treebanks/<cts-id>.conllu` as its
input. The method, checks and scores are in [`data/treebanks/README.md`](data/treebanks/README.md).

## Lyceum Study preload

The preload is every generated work as Lyceum Study loads it: `corpora.json` (version 1), `corpora/<work>.conllu`,
`corpora/<work>.units.json`, `lemmas.json`, and `difficulty.json` (named by `corpora.json`'s `difficultyPath`; see
[Difficulty](#difficulty-metron)), with a `LICENSE` naming CC BY-SA 4.0 and its sources. `kai run preload` builds it into
`preload/` for inspection.

```sh
kai workflow preload-release                # check the tools, build from the committed works, tag preload-vYYYY.MM.DD
git push origin preload-vYYYY.MM.DD
ARCHEION_GITHUB_RELEASE=1 kai run release-preload-github
```

The archive `aristos-preload.tar.zst` is reproducible (sorted entries, zero mtimes and owners, `zstd -19`), so the
same commit always gives the same SHA-256. Pin it in Lyceum Study by setting `preload.lock.json` to the release's URL and
checksum.

## Difficulty (metron)

metron (μέτρον, "measure"; a Roc package in `metron/package/` and its CLI, `metron/cli/main.roc`) scores how hard
each passage and work is to read. The preload measures its works together into `difficulty.json`; to measure other
works, such as the ones Lyceum serves:

```sh
kai run metron -- difficulty conllu/lyceum difficulty.json   # every <work>-<model>/ of the folder; stdout without a file
```

The JSON names its formula (`difficulty-v2`), weights, section size, and the mean and standard deviation of each
metric, then has a record per work and per passage (`work`, `ref`, `words`, the metrics, `score`). From the CoNLL-U,
counting running words (UPOS other than `u`, OGA placeholder rows excluded, and only forms with a Greek letter: an
edition's sigla and page or fable numbers, as in OGA's Aesop, are not words), with each lemma's homograph number
dropped (OGA's λέγω3 is λέγω, as Archeion's own treebanks write it):

- `rare_share`: share of words whose lemma is not among the 500 most frequent lemmas of all the works measured; names
  count as known.
- `need95`, `need98` (works): distinct lemmas, the work's most frequent first, a learner starting from none needs to
  know 95% / 98% of its words; names count as known. OGA lowercases lemmas, so a name is a lemma written with a
  capital in most of its occurrences that do not open a sentence or follow punctuation.
- `dependency_distance`: mean |HEAD − ID| over words with HEAD > 0.
- `crossing_share` (hyperbaton): share of those arcs that cross another arc of the same sentence.
- `sentence_length`: words per sentence; for a passage, the mean length of the sentences it has words in.
- `hard_forms`: per word, optatives + perfects and pluperfects + 0.5 × participles.

The scale is made of sections: every work measured is cut into runs of whole sentences of about 60 words (a section
ends at the first sentence end after 60 words; a last one under 30 joins the one before). Each section's five
metrics are z-scored over every section measured and weighted 0.50 `rare_share`, 0.15 `dependency_distance`, 0.10
`crossing_share`, 0.10 `sentence_length`, 0.15 `hard_forms` (`composite`); its score is that composite's percentile
among all sections': 0 is the easiest, 100 the hardest. A work's `score` is the word-weighted mean of its sections'
(`sections` counts them). A passage's `score` puts its composite, with the sections' z-scores, on the same
percentiles. Sections of one size keep a work's score from depending on how long its canonical units are (difficulty-v1
averaged the units' own percentiles, and a work of 15-word Bekker lines was scored unlike one of 130-word chapters); a
passage of a few words still scores far from the middle, so average a reading's passages rather than show one.
Scores are relative to the works measured together, so the preload's and another set's differ, unless both are put
on one scale: `--scale <dir>` takes the frequent lemmas, the z-scores and the percentiles from the sections of
`<dir>`'s works (names from both sets) and scores the works of the first folder against them, so any work can be
placed among the generated works:

```sh
kai run metron -- difficulty <works-dir> <output.json> --scale conllu/generated   # "-" as the output for stdout
```

On the scale of `conllu/generated`, a generated work scores within about half a point of what the preload gives it
(names are judged over both sets), and Lyceum's prototype scores the whole OGA canon this way, so a catalogue work
and a Lyceum Edition compare.
The weights and settings are at the top of `metron/package/Difficulty.roc`; refitting them names a new version.

### Jev decisions

TypeSafe's Jev answers closed multiple-choice questions with probabilities. These are paid calls; they read
`TYPESAFE_API_KEY` from the environment or `.env`, print JSON on stdout, and on failure print a message on stderr and
exit 1 (2 for bad usage), so another program can run them:

```sh
# { "state": any JSON, "questions": { "<name>": { "type": "choice", "instructions": "...", "criteria": { "<option>": "..." } } } }
kai run metron -- decide request.json        # or - (or nothing) for stdin; prints { "answers": ..., "usage": ... }
# { "kind": "meaning" | "phrase" | "translation", "greek", "context", "references": [...], "answer" }
kai run metron -- grade answer.json          # prints { "verdict": "correct" | "partly_correct" | "incorrect", "confidence", "probabilities" }
```

`grade` judges the meaning of the learner's answer against the references, not its wording.

## Context (pinax)

pinax (πίναξ, "catalogue"; a Roc package in `pinax/package/` and its CLI, `pinax/cli/main.roc`) links each work to
its authors, places, manuscripts, artworks, events, periods and images, by passage, with the source and licence of
every record. Its data is in `pinax/data/`; it is not in any release yet. The design, schema and what wiring it into
the preload takes are in [`docs/plans/pinax/README.md`](docs/plans/pinax/README.md).

```sh
kai run pinax-validate   # check pinax/data against the schema, the allowed licences and conllu/generated's refs
kai run pinax-build      # validate, then write pinax.json and a bundle per work into pinax/build/
```

A work's context is imported, not typed: `pinax/seeds/<work>.json` holds only the editorial choices (Wikidata items,
the composition date and place with their reference, the timeline, museum objects with captions, manuscripts and their
Commons images, and where its places come from), and `pinax/import/main.roc` fetches every record from its API with
provenance, then matches the places the text names (OpenBible.info for the New Testament and the Septuagint, Pleiades
otherwise) and records the Greek the text uses. Records are only added, never rewritten.

```sh
kai run pinax-sources                      # OpenBible.info and Pleiades dumps into pinax/cache/ (git-ignored)
kai run pinax-context -- <work> --ai       # seed, then places; --ai: claude -p (Claude Code login) reviews the matches
kai run pinax-validate && kai run pinax-build
kai run pinax-prototype -- ~/src/lyceum-prototype/data/context.json iliad=iliad-1 truehistory=true-history-1 jonah=lxx-jonah \
  martpolycarp=mart-polycarp iliad6=iliad-6 iliad24=iliad-24 odyssey6=odyssey-6 odyssey9=odyssey-9 lysias1=lysias-1 \
  philippic1=philippic-1 nicethics1=nic-ethics-1 republic1=republic-1 anabasis1=anabasis-1 \
  thucydides1=thucydides-1
```

The model's place decisions, with a note each, are kept in `pinax/review/<work>.places.json`; edit one to correct it, and
a rerun with the same candidates reuses them without a call. `pinax-prototype` merges the bundles into the Lyceum
prototype's `data/context.json`: it keeps the entries already there, adds what they lack and the Greek name to their
places, and copies the images into `data/img/pinax/`.

## CoNLL-U visualizer preload

The visualizer at conllu.lyceum.quest preloads the treebanks listed in `conllu/conllu-viz.json` (its
`conllu-files.json`; paths under `/preload/` are paths under `conllu/`).

```sh
kai run release-conllu-viz                  # tag conllu-viz-vYYYY.MM.DD
git push origin conllu-viz-vYYYY.MM.DD
ARCHEION_GITHUB_RELEASE=1 kai run release-conllu-viz-github
```

The archive `conllu-viz-preload.tar.gz` is reproducible like the Lyceum Study one; conllu-viz pins it in `data.lock.json`.

## Lyceum reader data

Generated works are imported into the Lyceum website's `data/texts.db` and `data/editions.db` and deployed to its
hosts. Every task that touches the website finds its checkout through `LYCEUM_WEBSITE_DIR`; nothing falls back to a
guessed path.

```sh
cp .env.example .env            # then set LYCEUM_WEBSITE_DIR

# Write a generated work's passages (units.jsonl, one Lyceum passage per verse or section) to /tmp and its import
# config to scripts/lyceum-imports/.
kai run lyceum-import-config -- conllu/generated/romans-claude-sonnet-5
# A work whose Lyceum editions predate these passages is replaced in place instead:
kai run lyceum-import-config -- conllu/generated/meditations-claude-sonnet-5 \
  --replace urn:cts:greekLit:tlg0562.tlg001.workspace-grc1 urn:cts:greekLit:tlg0562.tlg001.workspace-grc1-gen-eng1

# Write the SQL only, then apply it (backs up both databases first).
LYCEUM_IMPORT_CONFIG=scripts/lyceum-imports/romans-claude-sonnet-5.json kai run import-lyceum
LYCEUM_IMPORT_CONFIG=scripts/lyceum-imports/romans-claude-sonnet-5.json LYCEUM_IMPORT_APPLY=1 kai run import-lyceum

kai run deploy-lyceum-data      # staging, over the tailnet
LYCEUM_DEPLOY_PRODUCTION=1 kai run deploy-lyceum-data-prod
```

Applying needs the website's full `data/texts.db`, which is not in its Git repository, and the work and its author
must already be in its catalog. Configs in `scripts/lyceum-imports/` add an `aristos-<model>` edition;
`scripts/lyceum-replace.example.json` instead replaces two existing editions wholesale. A re-import replaces the
passages it names and keeps the rest. Deploying connects with SSH as root (it stops and starts the `lyceum` service
and installs the databases into `/var/lib/lyceum/data` owned by `lyceum`) to `LYCEUM_STAGING_HOST` (default
`lyceum-staging`, the tailnet name) or `LYCEUM_PROD_HOST` (default `lyceum-prod`), then checks `<url>/health`.
Staging needs no public domain.

### Dictionary and morphology

The reader's `lsj.db` and `morph.db` are rebuilt here from CC BY-SA sources, in the schemas of
[`db/schemas/`](db/schemas/), into `ARCHEION_RELEASE_DIR/lexica/`:

```sh
kai run lexica-sources   # the Perseus LSJ (PerseusDL/lexica at the commit pinned in scripts/lexica.roc) into data/lexica/
kai run build-lsj        # lsj.db: every English gloss of each headword (definitions), its first senses (shortdefs)
kai run build-morph      # morph.db: each form, lemma and tag in OGA's CoNLL-U, with the lemma's short definition
```

A short definition is the first gloss of each of the entry's top-level senses, up to four, in the LSJ's order, which
is historical: a big entry can open with a rare, poetic or etymological sense (λέγω "pick up", εἰμί "exist"), or with
the paragraph of forms Perseus tags as a first sense (ἔχω "check", left out). So where the generated works
(`conllu/generated/`) gloss the lemma, it leads with the LSJ gloss closest to how they use it: the stem their glosses
use most (ἔχω: have; δίδωμι: give), in the plainest LSJ gloss holding it whose every word they use for the lemma (ἔχω
"have, hold", δίδωμι "give", εἰμί "to be"). The rule and its tie-breaks are at `corpus_short` in
`scripts/Lexicon.roc`. The other senses keep the LSJ's order, and a lemma the works do not gloss keeps it whole, so
`lsj.db` changes as the generated works grow: rebuild it, and `morph.db` after it, before a release.

Lemmas and forms are normalized as the website looks them up. The builds deploy nothing. To serve them, copy both into
the website's `data/` and install them as `deploy-lyceum-data` installs the content pair (staged, checked, backed up,
restored if the reader fails its health check):

```sh
cp "$ARCHEION_RELEASE_DIR"/lexica/{lsj,morph}.db "$LYCEUM_WEBSITE_DIR"/data/
kai run deploy-lexica                                   # staging
LYCEUM_DEPLOY_PRODUCTION=1 kai run deploy-lexica-prod   # production
```

Once the hosts serve them, `publish-archeion` releases them with the content pair.

## Lyceum releases

`publish-archeion` checks that production serves exactly the website's local `texts.db`, `editions.db`, `morph.db`,
and `lsj.db` (by SHA-256 over SSH), copies every work with a config in `scripts/lyceum-imports/` into
`conllu/lyceum/<work>-<model>/` (`output.conllu`, `units.jsonl`, `config.json`), and commits and tags `vYYYY.MM.DD`
with a manifest in `releases/`. A partly imported work is cut to the passages the served `editions.db` holds; a work
whose imported passages are not a prefix of its `units.jsonl` stops the release until it is re-imported. The
zstd-compressed databases, `SHA256SUMS.txt`, `manifest.json`, `NOTES.md`, and the website's `DATA_PROVENANCE.md` are
staged in `ARCHEION_RELEASE_DIR/<version>/` (default `/var/tmp/archeion-releases`). `users.db` is never read.

```sh
kai run publish-archeion                 # production; nothing leaves this machine
ARCHEION_PUSH=1 kai run push-archeion    # master + tag to ARCHEION_REMOTES (default origin)
ARCHEION_GITHUB_RELEASE=1 kai run release-archeion-github   # needs the tag on GitHub

# All of it, after deploying the data to production:
LYCEUM_DEPLOY_PRODUCTION=1 ARCHEION_PUSH=1 ARCHEION_GITHUB_RELEASE=1 kai workflow release-lyceum
```

`publish-archeion-staging` rehearses against staging and tags `vYYYY.MM.DD-staging`; `release-archeion-github`
refuses anything not verified against production. Set `ARCHEION_VERSION=vYYYY.MM.DD.2` for a second release on the
same day.
