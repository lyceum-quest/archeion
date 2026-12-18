# Archeion's own treebanks

Dependency treebanks of editions that Opera Graeca Adnotata (OGA) has no treebank of, annotated from scratch by
Archeion with Claude in OGA's format and conventions, so the rest of the pipeline (apo, passages, the preload, Lyceum)
treats them like any OGA work. Made with `kai run treebank` (`scripts/treebank/`; see `PIPELINE.md`).

| File | Contents |
|---|---|
| `tlg0031.tlg002.perseus-grc2.conllu` | The Gospel of Mark (Westcott-Hort): 12,770 tokens in 787 sentences, 1:1-16:20 and the shorter ending (16:20a) |
| `refs/tlg0031.tlg002.perseus-grc2.tsv` | Each token's verse, `t_N<TAB>chapter_verse`, like OGA's citation layer in `../oga/refs/` |
| `urn_cts.xml` | The editions' bibliographic entries, in the format of OGA's `../oga/urn_cts.xml` |
| `runs/tlg0031.tlg002.perseus-grc2/` | Every model reply (`replies.jsonl`), its tokens and list-price cost (`costs.tsv`), and the hand corrections applied after review (`hand-corrections.tsv`: sentence, token, new head and relation) |

## Format

Exactly OGA's CoNLL-U: no comment lines, one blank line after each sentence, ten columns (`ID FORM LEMMA UPOS XPOS
FEATS HEAD DEPREL _ MISC`), UPOS the first letter of the 9-character AGDT tag in XPOS, FEATS the tag's features in
OGA's alphabetical order, AGDT relations without suffixes, and the token id `t_N` in MISC, numbered through the book.
Tokenization and sentence segmentation follow OGA's for the other Westcott-Hort books (the extractor reproduces OGA's
tokens and sentences of John 1 exactly): punctuation is split off, `οὐδέ`/`μηδέ` and κ- crasis are split, and a
sentence ends at `.`, `;` or `·`. Westcott-Hort's brackets (`[ ]`, `⟦ ⟧`) and obelus (`†`) are punctuation tokens.
OGA's empty-node rows (`[0]`, MISC `e_N`) are not used. Verses Westcott-Hort omit (7:16, 9:44, 9:46, 11:26, 15:28)
have no tokens.

## Method

1. The text is the Perseus TEI file in [`../perseus/`](../perseus/README.md), extracted verse by verse.
2. `claude-sonnet-5` (with extended thinking, up to 32,000 tokens) annotates batches of up to 8 sentences of one
   chapter, seeing the whole chapter for context, with the prompt in `scripts/treebank/system.md`: lemma, named
   morphological features, head and AGDT relation for each given token. The calls go through `claude -p` on the
   Claude Code subscription login, as Archeion's apo runs do, never an API key.
3. Code builds the AGDT tag from the named features (the model scrambles positional tags), lifts a subordinating
   conjunction left under its verb above it, as AGDT has it, and makes a preposition labelled with its phrase's
   relation AuxP, its object taking that relation.
4. Deterministic checks: one root, heads in range and no cycles, valid labels and tags (the features each part of
   speech must and must not have), agreement of articles, adjectives and attributive participles with their nouns,
   relation/POS consistency, and lemma plausibility. Each flagged sentence gets one repair call; the repair is adopted
   when it fits the tokens and has no more problems than before.

## Results

**Agreement with OGA on John 1** (955 tokens, 833 words; the same pipeline run on John 1 of the same edition,
`kai run treebank -- score`; OGA is not error-free, so this is agreement, not accuracy):

| | UPOS | XPOS | FEATS | Lemma (case-folded) | UAS | LAS | Label |
|---|---|---|---|---|---|---|---|
| words | 94.4 | 87.8 | 90.3 | 91.7 (93.8) | 77.6 | 67.2 | 80.6 |
| all tokens | 95.0 | 89.2 | 91.4 | 92.4 (94.1) | 72.3 | 63.2 | 82.3 |

**Checks on Mark**: before repair, 91 problems in 54 of 787 sentences (25 cycles, 37 lemma, 10 agreement, 7 tag,
7 childless AuxC, 5 other relation/POS); every flagged sentence got a repair and all 54 were adopted. After repair and the
deterministic fixes (15 AuxC lifts, 186 prepositions relabelled AuxP), 36 flags remain in 34 sentences, all
reviewed as false alarms: suppletive or irregular lemmas (οὗτος for ταύτην, πολύς for πλεῖστος, οὖς for ὦτα,
θρίξ for τρίχας, the adverb δεῦτε as a verb) and agreement by sense (μικρότερον ὄν with κόκκῳ, 4:31;
βδέλυγμα ... ἑστηκότα, 13:14; τοῦ τυφλοῦ under τῆς χειρός, 8:23).

**Hand review**: 33 sentences across the book (sentences 10, 36, ... every 26th, plus 377 and the two sentences of
the shorter ending). Most were right. Found and corrected (head and relation, by sentence and token):
the systematic one was prepositions labelled with their phrase's relation instead of AuxP (about one preposition in
six), now fixed in code for the whole book; by hand, ἀλλʼ ἵνα in 4:22 (140:14-15, ἀλλά was AuxC), the participles of
οὓς μὲν δέροντες οὓς δὲ ἀποκτέννυντες in 12:5 (530:11-14, ATR of an accusative), ὡς ἐπὶ λῃστήν in 14:48
(686:7-10, ὡς was heading the clause), the second Ἴδε in 13:21 (608:11), the inner καί of 14:7 (634:9, PRED for
COORD), and ἀπὸ ἀνατολῆς καὶ ἄχρι δύσεως in the shorter ending (787:8). Remaining weaknesses seen: long lists
joined by repeated ἤ or καί are chained conjunction under conjunction rather than one coordination (10:29-30), and
ὅπου/ὅτε are sometimes AuxC where OGA has an adverb. The Perseus text has a typo in 9:18, `ῥἤσσει` for ῥήσσει; the
token is kept as Perseus has it.

**Cost** (Claude Code's list-price estimate; the calls ran on the subscription): Mark $31.05 (108 annotation calls
$29.16, 54 repair calls $1.89; 2.78 million output tokens, most of them thinking), plus $2.58 for the John 1
evaluation run.

## Licences and credit

- **Text**: B. F. Westcott and F. J. A. Hort (eds.), *The New Testament in the Original Greek* (1881-1882), public
  domain; TEI encoding by the Perseus Digital Library, Tufts University, <https://www.perseus.tufts.edu/>, from
  [PerseusDL/canonical-greekLit](https://github.com/PerseusDL/canonical-greekLit) at commit `2c4cd8a9`, CC BY-SA 4.0
  (see [`../perseus/README.md`](../perseus/README.md)).
- **Conventions**: the annotation follows the Ancient Greek Dependency Treebank guidelines (Celano and Bamman) as
  applied by [Opera Graeca Adnotata](https://github.com/OperaGraecaAdnotata/OGA) v0.2.0 (Giuseppe G. A. Celano,
  <https://doi.org/10.5281/zenodo.14206061>, CC BY-SA 4.0), whose tokenization, sentence segmentation and citation
  format it reproduces; the prompt's examples are sentences of OGA's Matthew. No OGA annotation of Mark is used (OGA's
  Mark is a two-sentence fragment of a different edition), and no PROIEL data.
- **Annotation**: generated by `claude-sonnet-5` for Lyceum, released like the rest of Archeion's generated data under
  CC BY-SA 4.0, as the text's encoding and OGA's conventions require. It is machine annotation: correct it here.
