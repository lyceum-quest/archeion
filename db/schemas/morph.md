# `morph.db`

## Files

- Reader runtime: `../reader/data/morph.db`
- Orchestrator data: `../orchestrator/data/morph.db`
- Release artifact: `../release/lyceum-texts-v2026.04.09/morph.db`

## Role

Greek morphology lookup by surface form, normalized form, and lemma.

`kai run build-morph` (`scripts/lexica.roc`) builds it from Opera Graeca Adnotata v0.2.0 (CC BY-SA 4.0): each form,
lemma and tag OGA gives a word, with the lemma's short definition from `lsj.db`. The `morph.db` of the releases so far
was built from Diogenes' Greek analyses instead (licence not confirmed; see the README's Licence).

## Mutability

Read-only at runtime. Regenerate/download rather than editing in place.

## Row counts

Observed in reader and orchestrator copies:

| Table | Rows |
|---|---:|
| `morphology` | 1546804 |

## Table: `morphology`

| Column | Type | Key | Notes |
|---|---|---|---|
| `id` | INTEGER | PK | Source row id. |
| `form` | TEXT | NOT NULL, indexed | Surface Greek form. |
| `form_normalized` | TEXT | NOT NULL, indexed | Normalized form for lookup. |
| `lemma` | TEXT | NOT NULL, indexed | Lemma. |
| `definition` | TEXT |  | Short/source definition. |
| `pos` | TEXT |  | Part of speech. |
| `morphology` | TEXT |  | Combined morphology string. |
| `tense` | TEXT |  | Verb tense. |
| `voice` | TEXT |  | Verb voice. |
| `mood` | TEXT |  | Verb mood. |
| `person` | TEXT |  | Person. |
| `number` | TEXT |  | Number. |
| `case_name` | TEXT |  | Nominal case. |
| `gender` | TEXT |  | Gender. |
| `degree` | TEXT |  | Adjective/adverb degree. |

## Indexes

- `idx_morph_form` on `morphology(form)`
- `idx_morph_normalized` on `morphology(form_normalized)`
- `idx_morph_lemma` on `morphology(lemma)`

## Logical links

No SQLite foreign keys connect this DB to text/user DBs. Runtime code links by normalized form and lemma:

- `aligned_words.greek` / `vocabulary.form` -> `morphology.form` or `form_normalized`
- `aligned_words.lemma` / `vocabulary.lemma` -> `morphology.lemma`
- `morphology.lemma` -> `lsj.definitions.lemma` / `lemma_normalized`
