app [kaifile] {
	pf: platform "https://github.com/thebrandonlucas/kai/releases/download/v0.0.13/6T3kaftw9oSnAgw4KkodsGVhroQvVb2LZnxRZCqsWKek.tar.zst",
	std: "https://github.com/thebrandonlucas/kai/releases/download/v0.0.13/std-H7SpbnSTMkdUqJjSYVqXiKRqQUmefutvMTC81Rv2ZYjo.tar.zst",
}

import std.Std

kaifile = Std.kaifile([
	Name("archeion"),
	Overlay("roc", "github:roc-lang/roc-overlay"),
	Environment(
		"dev",
		[
			Tools([
				"bashInteractive",
				"coreutils",
				"curl",
				"gh",
				"git",
				"gnugrep",
				"gnutar",
				"gzip",
				"openssh",
				"rocpkgs.nightly-2026-09-29-7f11a82",
				"rsync",
				"sqlite",
				"unzip",
				"zstd",
			]),
			Overlays(["roc"]),
		],
	),
	# apo (../apo, until it publishes releases) needs a newer Roc than the dev environment pins.
	Environment("apo", [Tools(["coreutils", "git", "rocpkgs.nightly-2026-10-21-5349569"]), Overlays(["roc"])]),
	Shell("default", [Use("dev")]),

	# kai run apo -- <command> ...: generation, validation, evaluation and comparison through apo (see PIPELINE.md),
	# e.g. kai run apo -- plan apo/works/luke/experiment.json. Runs are kept in apo/runs/ (git-ignored);
	# `apo export` writes a finished run into conllu/generated/.
	Task("apo", [Use("apo"), Run(["roc", "../apo/cli/main.roc", "--"])]),

	# kai run generate -- <work> <config.json> <passage-count|all>
	# e.g. kai run generate -- 1peter scripts/generate/works/1peter.json 25
	# Glosses sentences and translates canonical passages (verses, sections; see
	# scripts/Passages.roc) into conllu/generated/<work>-<model>/, resuming its
	# checkpoints; missing work makes model calls. Meditations Book 1 is 42.
	# A work config's optional "backend" picks how calls are made: "api" (the
	# default; paid per call through base_url) or "subscription" (`claude -p` on
	# this machine's Claude Code login; see scripts/generate/Backend.roc). Works
	# can switch between runs; costs.tsv records each call's backend.
	# SIGINT is ignored so Ctrl-C stops the current stage and the loop reports;
	# see ../roc-issues/archive/IMPROVEMENT-002-basic-cli-sigint-handling. basic-cli 0.26.0's Signal module
	# handles Ctrl-C, so drop --ignore-signal=INT once loop.roc moves from basic-cli 0.23.0 to it.
	Task("generate", [Use("dev"), Run(["env", "--ignore-signal=INT", "roc", "scripts/generate/loop.roc"])]),

	Task("check-loop", [Use("dev"), Run(["roc", "check", "scripts/generate/loop.roc"])]),

	Task("check-translate", [Use("dev"), Run(["roc", "check", "scripts/generate/translate.roc"])]),

	Task("check-gloss", [Use("dev"), Run(["roc", "check", "scripts/generate/gloss.roc"])]),

	# kai run check-passages [-- <conllu/generated/work-model>...]: fails naming every passage (units.jsonl) of the generated
	# works that leaves out a whole sentence or is under 0.6 of the length its sentences' translations lead to expect
	# (scripts/generate/Coverage.roc, the check generate applies to passage replies).
	Task("check-passages", [Use("dev"), Run(["roc", "scripts/generate/check-passages.roc"])]),

	# kai run check-tokens [-- <conllu/generated/work-model>...]: fails naming every token of the generated works with a
	# source artefact or tagging slip OGA's annotation leaves: words in unaccented capitals (speaker labels counted
	# apart), capitals or digits inside a word, verbs tagged as nouns or with a case outside participles, a part of
	# speech that disagrees with its tag, and ExD or APOS hung on punctuation.
	Task("check-tokens", [Use("dev"), Run(["roc", "scripts/generate/check-tokens.roc"])]),

	# kai run fix-tokens -- <conllu/generated/work-model>...: corrects a work in place with conllu/corrections/<work-model>.tsv
	# and folds a dialogue's speaker labels (`ΣΩ .`) into `# speaker =` on the sentences they introduce; see the script.
	Task("fix-tokens", [Use("dev"), Run(["roc", "scripts/generate/fix-tokens.roc"])]),
	Task("check-fix-tokens-tool", [Use("dev"), Run(["roc", "check", "scripts/generate/fix-tokens.roc"])]),

	# kai run lint -- <dir>: checks the .conllu files under <dir>. Nothing passes yet: it predates the generated
	# works and expects a `# global.columns` header they lack.
	Task("lint", [Use("dev"), Run(["roc", "scripts/lint.roc"])]),

	Task("check-lint-tool", [Use("dev"), Run(["roc", "check", "scripts/lint.roc"])]),

	# kai run vendor-oga-refs -- <opera_graeca_adnotata_v0.2.0.zip> <cts-id>...
	# Vendors OGA's canonical citation layer into data/oga/refs/<cts-id>.tsv, which
	# scripts/Passages.roc uses to group each work into verses or sections.
	Task("vendor-oga-refs", [Use("dev"), Run(["roc", "devtools/vendor-oga-refs.roc"])]),

	Task("check-passages-tool", [Use("dev"), Run(["roc", "check", "scripts/passages.roc"])]),

	# kai run treebank -- extract|annotate|assemble|repair|check|oga|score|export ... (scripts/treebank/main.roc; see
	# data/treebanks/README.md): a dependency treebank of a Perseus TEI edition that OGA lacks, annotated from scratch in
	# OGA's AGDT format by `claude -p` on this machine's Claude Code login (annotate and repair make the model calls).
	Task("treebank", [Use("dev"), Run(["roc", "scripts/treebank/main.roc", "--"])]),

	Task("check-treebank-tool", [Use("dev"), Run(["roc", "check", "scripts/treebank/main.roc"])]),

	# kai run cite -- <oga-input.conllu> <model>
	# Prints the citation preload derives from data/oga/urn_cts.xml (data/treebanks/urn_cts.xml for Archeion's own
	# treebanks); fails if it would be incomplete.
	Task("cite", [Use("dev"), Run(["roc", "scripts/cite.roc"])]),

	Task("check-cite-tool", [Use("dev"), Run(["roc", "check", "scripts/cite.roc"])]),

	# Bundles every conllu/generated/<work>-<model>/ folder with output.conllu and config.json as corpus <work>,
	# including partially generated works, with their difficulty (metron), into preload/ (git-ignored) for inspection;
	# releases build their own.
	Task("preload", [Use("dev"), Run(["roc", "scripts/build-corpus-preload.roc", "preload", "conllu/generated"])]),

	Task("check-preload-tool", [Use("dev"), Run(["roc", "check", "scripts/build-corpus-preload.roc"])]),

	# kai run metron -- difficulty <works-dir> [<output.json>] | decide [<request.json> | -] | grade [<answer.json> | -]
	# (metron/cli/main.roc; see PIPELINE.md). difficulty scores every passage and work of <works-dir> with
	# difficulty-v1, as the preload's difficulty.json does; decide and grade make paid TypeSafe Jev calls
	# (TYPESAFE_API_KEY from the environment or .env) and print JSON.
	Task("metron", [Use("dev"), Run(["roc", "metron/cli/main.roc", "--"])]),

	Task("check-metron", [Use("dev"), Run(["roc", "check", "metron/cli/main.roc"])]),

	# kai run pinax -- validate [<data-dir> [<works-dir>]] | build <data-dir> <works-dir> <out-dir>
	# (pinax/cli/main.roc; see docs/plans/pinax/README.md). pinax links each work to its people, places, manuscripts,
	# artworks, events, periods and images, with provenance and licence on every record. Not in any release yet.
	Task("pinax", [Use("dev"), Run(["roc", "pinax/cli/main.roc", "--"])]),

	# Checks pinax/data against the schema, the allowed licences and the generated works' passage refs.
	Task("pinax-validate", [Use("dev"), Run(["roc", "pinax/cli/main.roc", "--", "validate", "pinax/data", "conllu/generated"])]),

	# Validates, then writes pinax.json and a bundle per work (pinax/<work>.json) into pinax/build/ (git-ignored).
	Task("pinax-build", [Use("dev"), Run(["roc", "pinax/cli/main.roc", "--", "build", "pinax/data", "conllu/generated", "pinax/build"])]),

	Task("check-pinax", [Use("dev"), Run(["roc", "check", "pinax/cli/main.roc"])]),
	# pinax-import (pinax/import/main.roc): fills pinax/data with a generated work's context. pinax-sources downloads
	# OpenBible.info's and Pleiades' dumps into pinax/cache/ (git-ignored). kai run pinax-context -- <work> [--ai] reads
	# pinax/seeds/<work>.json (the editorial choices: Wikidata items, composition date and place, timeline, museum
	# objects, manuscripts and their Commons images), fetches each record from its API, then matches the places the
	# text names (OpenBible.info for the New Testament and the Septuagint, Pleiades otherwise) with the Greek it uses;
	# --ai has `claude -p` (Claude Code login, no API key) review the matches, kept in pinax/review/<work>.places.json.
	# Then kai run pinax-build, and kai run pinax-prototype -- <prototype>/data/context.json [<archeion>=<id>...]
	# merges the bundles into the Lyceum prototype's context file.
	Task("pinax-sources", [Use("dev"), Run(["roc", "pinax/import/main.roc", "--", "sources"])]),
	Task("pinax-context", [Use("dev"), Run(["roc", "pinax/import/main.roc", "--", "work"])]),
	Task("pinax-prototype", [Use("dev"), Run(["roc", "pinax/import/main.roc", "--", "prototype", "pinax/build"])]),
	Task("check-pinax-import", [Use("dev"), Run(["roc", "check", "pinax/import/main.roc"])]),

	# Builds the committed works' preload into ARCHEION_RELEASE_DIR/preload-<version>/ and tags preload-<version>.
	Task("release-preload", [Use("dev"), Run(["roc", "scripts/release-preload.roc", "build", "aristos"])]),

	# Requires ARCHEION_GITHUB_RELEASE=1 and the preload tag on GitHub.
	Task("release-preload-github", [Use("dev"), Run(["roc", "scripts/release-preload.roc", "github", "aristos"])]),

	# The CoNLL-U visualizer's treebanks (conllu/conllu-viz.json lists them), as conllu-viz-<version>; conllu-viz pins
	# it in its data.lock.json.
	Task("release-conllu-viz", [Use("dev"), Run(["roc", "scripts/release-preload.roc", "build", "conllu-viz"])]),

	Task("release-conllu-viz-github", [Use("dev"), Run(["roc", "scripts/release-preload.roc", "github", "conllu-viz"])]),

	Task("check-release-preload-tool", [Use("dev"), Run(["roc", "check", "scripts/release-preload.roc"])]),

	# kai workflow preload-release, then push the tag and run release-preload-github; Lyceum Study pins the release in
	# its preload.lock.json.
	Workflow(
		"preload-release",
		[
			RunTask("check-preload-tool", []),
			RunTask("check-metron", []),
			RunTask("check-cite-tool", []),
			RunTask("check-release-preload-tool", []),
			RunTask("check-lint-tool", []),
			RunTask("release-preload", []),
		],
	),

	# kai run lyceum-import-config -- <conllu/generated/work-model> [--replace <greek-urn> <english-urn>]
	# Writes the work's passages (one Lyceum passage per units.jsonl passage) to /tmp and
	# scripts/lyceum-imports/<work-model>.json, which imports them.
	Task("lyceum-import-config", [Use("dev"), Run(["roc", "scripts/lyceum-import-config.roc"])]),

	Task("check-lyceum-import-config-tool", [Use("dev"), Run(["roc", "check", "scripts/lyceum-import-config.roc"])]),

	# kai run adopt-apo -- <apo-output-dir> <conllu/generated/work-model> [--new <oga-input> <title>]: a stopgap that continues a generated work with
	# apo's output for later sentences of the same text (see PIPELINE.md), so it imports and releases as before.
	Task("adopt-apo", [Use("dev"), Run(["roc", "scripts/adopt-apo.roc"])]),

	Task("check-adopt-apo-tool", [Use("dev"), Run(["roc", "check", "scripts/adopt-apo.roc"])]),

	# kai run apo-work -- <oga-input.conllu> <work> <title> <works-dir>: writes a work as apo reads it (the OGA text, its
	# passages as Passages.roc groups them, and apo/works/<work>/context.md), so apo makes the passages generate would.
	Task("apo-work", [Use("dev"), Run(["roc", "scripts/apo-work.roc"])]),

	Task("check-apo-work-tool", [Use("dev"), Run(["roc", "check", "scripts/apo-work.roc"])]),

	# Export SQL by default. Configs: scripts/lyceum-{import,replace}.example.json. The databases are
	# LYCEUM_WEBSITE_DIR/data/{texts,editions}.db (see .env.example).
	# LYCEUM_IMPORT_CONFIG selects the config; LYCEUM_IMPORT_APPLY=1 writes.
	# Backups default on; LYCEUM_IMPORT_BACKUP=0 explicitly skips them.
	Task("import-lyceum", [Use("dev"), Run(["roc", "scripts/import-lyceum.roc"])]),

	Task("check-lyceum-import", [Use("dev"), Run(["roc", "check", "scripts/import-lyceum.roc"])]),

	Task("format-lyceum-import", [Use("dev"), Run(["roc", "fmt", "scripts/import-lyceum.roc", "scripts/LyceumConllu.roc", "scripts/LyceumImportSql.roc", "scripts/LyceumWebsite.roc", "scripts/lyceum-import-config.roc"])]),

	# Bring Lyceum's databases up to date with every work on the site (scripts/lyceum-imports/): dry run by default,
	# listing each work's passages in Archeion and in Lyceum; `kai run sync-lyceum -- --apply` imports them all after
	# one backup of both databases.
	Task("sync-lyceum", [Use("dev"), Run(["roc", "scripts/sync-lyceum.roc"])]),

	Task("check-sync-lyceum-tool", [Use("dev"), Run(["roc", "check", "scripts/sync-lyceum.roc"])]),

	Task("sync-lyceum-apply", [Use("dev"), Run(["roc", "scripts/sync-lyceum.roc", "--apply"])]),

	Task("push-lyceum-data", [Use("dev"), Run(["roc", "scripts/sync-lyceum.roc", "push"])]),

	# Lyceum Study (LYCEUM_STUDY_DIR): stage packs and pins the preload and deploys the staging site; promote publishes
	# that preload and deploys production (see scripts/study.roc).
	Task("study-stage", [Use("dev"), Run(["roc", "scripts/study.roc", "stage"])]),

	Task("study-promote", [Use("dev"), Run(["roc", "scripts/study.roc", "promote"])]),

	Task("check-study-tool", [Use("dev"), Run(["roc", "check", "scripts/study.roc"])]),

	# The changelogs of Archeion, Lyceum and Lyceum Study (scripts/changelog.roc): draft lists what changed since the
	# last release under each Unreleased heading; release dates them, tags release-YYYY.MM.DD and pushes
	# (ARCHEION_PUSH=1).
	Task("changelog-draft", [Use("dev"), Run(["roc", "scripts/changelog.roc", "draft"])]),

	Task("changelog-release", [Use("dev"), Run(["roc", "scripts/changelog.roc", "release"])]),

	Task("check-changelog-tool", [Use("dev"), Run(["roc", "check", "scripts/changelog.roc"])]),

	# Stage, verify, back up, and replace only the reader's two content databases.
	Task("deploy-lyceum-data", [Use("dev"), Run(["roc", "scripts/deploy-lyceum-data.roc", "staging"])]),

	# Requires LYCEUM_DEPLOY_PRODUCTION=1; never rebuilds the shared host.
	Task("deploy-lyceum-data-prod", [Use("dev"), Run(["roc", "scripts/deploy-lyceum-data.roc", "production"])]),

	# The same for the dictionary and morphology databases, LYCEUM_WEBSITE_DIR/data/{lsj,morph}.db (copy them there from
	# ARCHEION_RELEASE_DIR/lexica/ first); the production task requires LYCEUM_DEPLOY_PRODUCTION=1.
	Task("deploy-lexica", [Use("dev"), Run(["roc", "scripts/deploy-lyceum-data.roc", "staging", "lexica"])]),

	Task("deploy-lexica-prod", [Use("dev"), Run(["roc", "scripts/deploy-lyceum-data.roc", "production", "lexica"])]),

	Task("check-lyceum-data-deploy", [Use("dev"), Run(["roc", "check", "scripts/deploy-lyceum-data.roc"])]),

	Task("format-lyceum-data-deploy", [Use("dev"), Run(["roc", "fmt", "scripts/deploy-lyceum-data.roc"])]),

	# The reader's dictionary and morphology databases from CC BY-SA sources (scripts/lexica.roc), into
	# ARCHEION_RELEASE_DIR/lexica/: lexica-sources downloads the Perseus LSJ at a pinned commit into data/lexica/
	# (git-ignored); build-lsj writes lsj.db from it (glosses and first-sense short definitions, led by the sense
	# conllu/generated uses); build-morph writes morph.db from Opera Graeca Adnotata's CoNLL-U (../OGA), with lsj.db's
	# short definitions. Nothing is deployed.
	Task("lexica-sources", [Use("dev"), Run(["roc", "scripts/lexica.roc", "fetch"])]),

	Task("build-lsj", [Use("dev"), Run(["roc", "scripts/lexica.roc", "lsj"])]),

	Task("build-morph", [Use("dev"), Run(["roc", "scripts/lexica.roc", "morph"])]),

	Task("check-lexica-tool", [Use("dev"), Run(["roc", "check", "scripts/lexica.roc"])]),

	# Snapshot the served databases and imported works into conllu/lyceum/ and releases/ (commit and tag) and
	# ARCHEION_RELEASE_DIR (compressed assets); fails unless the host serves the local databases.
	Task("publish-archeion", [Use("dev"), Run(["roc", "scripts/publish-archeion.roc", "production"])]),

	Task("publish-archeion-staging", [Use("dev"), Run(["roc", "scripts/publish-archeion.roc", "staging"])]),

	# Requires ARCHEION_PUSH=1; pushes master and the release tag to ARCHEION_REMOTES (default origin).
	Task("push-archeion", [Use("dev"), Run(["roc", "scripts/push-archeion.roc", "git"])]),

	# Requires ARCHEION_GITHUB_RELEASE=1, a production snapshot, and its tag on GitHub.
	Task("release-archeion-github", [Use("dev"), Run(["roc", "scripts/push-archeion.roc", "github"])]),

	Task("check-publish-archeion-tool", [Use("dev"), Run(["roc", "check", "scripts/publish-archeion.roc"])]),

	Task("check-push-archeion-tool", [Use("dev"), Run(["roc", "check", "scripts/push-archeion.roc"])]),

	# Deploy the content databases to production, then publish exactly what it serves.
	# Needs LYCEUM_DEPLOY_PRODUCTION=1, ARCHEION_PUSH=1, and ARCHEION_GITHUB_RELEASE=1.
	# A release, staging first: bring Lyceum's data up to date with Archeion (committed and pushed in the website
	# repository), deploy it to Lyceum staging, and stage Lyceum Study with the same data. Nothing is published; look
	# at both staging sites, then promote with release-production. It stops first if a passage leaves out a sentence
	# (check-passages).
	Workflow(
		"release-staging",
		[
			RunTask("check-passages", []),
			RunTask("check-sync-lyceum-tool", []),
			RunTask("check-study-tool", []),
			RunTask("check-changelog-tool", []),
			RunTask("check-lyceum-import", []),
			RunTask("check-lyceum-import-config-tool", []),
			RunTask("check-lyceum-data-deploy", []),
			RunTask("check-release-preload-tool", []),
			RunTask("sync-lyceum-apply", []),
			RunTask("push-lyceum-data", []),
			RunTask("deploy-lyceum-data", []),
			RunTask("study-stage", []),
			RunTask("changelog-draft", []),
		],
	),

	# Promote what staging shows: date the three changelogs (tagged and pushed), Lyceum's data to production and its
	# Archeion release (release-lyceum's steps), then
	# Lyceum Study's pinned preload published and deployed. Needs LYCEUM_DEPLOY_PRODUCTION=1, ARCHEION_PUSH=1,
	# ARCHEION_GITHUB_RELEASE=1, and ARISTOS_DEPLOY_PRODUCTION=1.
	Workflow(
		"release-production",
		[
			RunTask("changelog-release", []),
			RunTask("deploy-lyceum-data-prod", []),
			RunTask("publish-archeion", []),
			RunTask("push-archeion", []),
			RunTask("release-archeion-github", []),
			RunTask("study-promote", []),
		],
	),

	Workflow(
		"release-lyceum",
		[
			RunTask("deploy-lyceum-data-prod", []),
			RunTask("publish-archeion", []),
			RunTask("push-archeion", []),
			RunTask("release-archeion-github", []),
		],
	),
])
