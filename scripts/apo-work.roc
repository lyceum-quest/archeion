app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.22.2/9zUBxb1LtXYVc4eR4hAtd1WQDwBYDhM6HQdZz1UFCm2m.tar.zst" }
import cli.OsStr
import cli.Path
import cli.Stdout
import Citation
import Passages
# Writes a work as apo reads it, into <works-dir>: <work>.conllu (the OGA input, unchanged), <work>.refs.tsv (each token's
# passage as Passages.roc groups it, `t_N<TAB>ref<TAB>label`, so apo's passages are the ones generate would make, Plato's
# pages split at speakers' turns included), and <work>.context.md (`# <title>`, then apo/works/<work>/context.md).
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
		Path.write_utf8!(Path.utf8("${dir}/${work}.conllu"), source)?
		Path.write_utf8!(Path.utf8("${dir}/${work}.refs.tsv"), Str.join_with(rows, ""))?
		Path.write_utf8!(Path.utf8("${dir}/${work}.context.md"), "# ${title}\n\n${context}\n")?
		Stdout.line!("${dir}: ${work}, ${U64.to_str(List.len(blocks))} sentences, ${U64.to_str(List.len(passages))} passages")
	}
	_ => Err(Usage("apo-work.roc <oga-input.conllu> <work> <title> <works-dir>"))
}
