import pinax.Raw

# JSON laid out as JavaScript's JSON.stringify(value, null, 1) lays it out (one space per level), the layout of the
# prototype's data/context.json and of pinax's review files. Strings and numbers keep their text.
Pretty :: [].{

	json : Str -> Str
	json = |raw| layout(Str.trim(raw), "")
}

layout : Str, Str -> Str
layout = |raw, indent| {
	inner = "${indent} "
	if Str.starts_with(raw, "{") {
		members = Raw.members(raw) ?? []
		if List.is_empty(members) {
			"{}"
		} else {
			body = Str.join_with(List.map(members, |(k, v)| "${inner}${Raw.string(k)}: ${layout(Str.trim(v), inner)}"), ",\n")
			"{\n${body}\n${indent}}"
		}
	} else if Str.starts_with(raw, "[") {
		items = Raw.items(raw) ?? []
		if List.is_empty(items) {
			"[]"
		} else {
			body = Str.join_with(List.map(items, |v| "${inner}${layout(Str.trim(v), inner)}"), ",\n")
			"[\n${body}\n${indent}]"
		}
	} else {
		raw
	}
}
