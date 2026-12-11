app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst" }
import cli.OsStr
import cli.Path
import cli.Stdout
import Citation
import Passages
# Writes a work as apo reads it, into <works-dir>: <work>.conllu (the OGA input), <work>.refs.tsv (each token's passage as
# Passages.roc groups it, `t_N<TAB>ref<TAB>label`, so apo's passages are the ones generate would make, Plato's pages split
# at speakers' turns included), and <work>.context.md (`# <title>`, then apo/works/<work>/context.md).
# In a dialogue (sentences such as `ΣΩ .` mark a change of speaker), each sentence after a label gets a comment naming
# it, `# speaker = ΣΩ`, which apo shows the model with the sentence: translated one sentence at a time, a model that
# cannot see who speaks guesses, and puts the wrong name before a reply. Rows are unchanged.
# Usage: roc scripts/apo-work.roc <oga-input.conllu> <work> <title> <works-dir>
main! = |args| match List.map(List.drop_first(args, 1), OsStr.display) {
	[input, work, title, dir] => {
		cts_id = Citation.cts_id(input)?
		tsv = Path.read_utf8!(Path.utf8(Passages.refs_path(cts_id)))?
		source = Str.replace_each(Path.read_utf8!(Path.utf8(input))?, "\r\n", "\n")
		blocks = List.keep_if(List.map(Str.split_on(Str.trim(source), "\n\n"), Str.trim), |block| block != "")
		passages = Passages.build(cts_id, tsv, blocks)?
		context = Str.trim(Path.read_utf8!(Path.utf8("apo/works/${work}/context.md"))?)
		rows = List.join(List.map(passages, |p| List.map(p.tokens, |token| "${token}\t${p.ref}\t${p.label}\n")))
		_ = Path.create_all!(Path.utf8(dir))?
		Path.write_utf8!(Path.utf8("${dir}/${work}.conllu"), "${Str.join_with(with_speakers(blocks, "", []), "\n\n")}\n\n")?
		Path.write_utf8!(Path.utf8("${dir}/${work}.refs.tsv"), Str.join_with(rows, ""))?
		Path.write_utf8!(Path.utf8("${dir}/${work}.context.md"), "# ${title}\n\n${context}\n")?
		Stdout.line!("${dir}: ${work}, ${U64.to_str(List.len(blocks))} sentences, ${U64.to_str(List.len(passages))} passages")
	}
	_ => Err(Usage("apo-work.roc <oga-input.conllu> <work> <title> <works-dir>"))
}

# Blocks with `# speaker = <label>` before each sentence that follows a speaker label (the label's own sentence has none).
with_speakers = |blocks, speaker, done| match blocks {
	[] => done
	[block, .. as rest] =>
		if Passages.parse_block(block).label {
			with_speakers(rest, first_form(block), List.append(done, block))
		} else if speaker == "" {
			with_speakers(rest, speaker, List.append(done, block))
		} else {
			with_speakers(rest, speaker, List.append(done, "# speaker = ${speaker}\n${block}"))
		}
}

first_form = |block| {
	words = List.keep_if(Str.split_on(block, "\n"), |line| !Str.starts_with(line, "#"))
	match List.first(words) {
		Ok(line) => match Str.split_on(line, "\t") {
			[_, form, ..] => form
			_ => ""
		}
		Err(_) => ""
	}
}
