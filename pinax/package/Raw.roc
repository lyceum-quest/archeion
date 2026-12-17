# JSON as text: an object's members or an array's items as their raw values, so a record's optional fields can be
# read one at a time and passed through to the bundles unchanged. Values are not validated beyond their nesting;
# Json.parse decodes each one where its type is known. (metron's RawJson reads objects the same way.)
Raw :: [].{

	# The members of the JSON object `text`, each key with its value's raw text, in order.
	members : Str -> Try(List((Str, Str)), Str)
	members = |json| {
		bytes = Str.to_utf8(json)
		start = skip_space(bytes, 0)
		if List.get(bytes, start) != Ok('{') {
			return Err("expected a JSON object")
		}
		var $i = skip_space(bytes, start + 1)
		var $found = []
		if List.get(bytes, $i) == Ok('}') {
			$i = $i + 1
		} else {
			var $more = Bool.True
			while $more {
				if List.get(bytes, $i) != Ok('"') {
					return Err("expected a member name at byte ${$i.to_str()}")
				}
				key_end = string_end(bytes, $i)?
				key = text(slice(bytes, $i, key_end))?
				$i = skip_space(bytes, key_end)
				if List.get(bytes, $i) != Ok(':') {
					return Err("expected ':' after \"${key}\"")
				}
				value_start = skip_space(bytes, $i + 1)
				value_stop = value_end(bytes, value_start)?
				$found = List.append($found, (key, slice(bytes, value_start, value_stop)))
				$i = skip_space(bytes, value_stop)
				match List.get(bytes, $i) {
					Ok(',') => {
						$i = skip_space(bytes, $i + 1)
					}
					Ok('}') => {
						$i = $i + 1
						$more = Bool.False
					}
					_ => return Err("expected ',' or '}' after \"${key}\"")
				}
			}
		}
		if skip_space(bytes, $i) != List.len(bytes) {
			return Err("unexpected text after the JSON object")
		}
		Ok($found)
	}

	# The items of the JSON array `text`, each as its raw text, in order.
	items : Str -> Try(List(Str), Str)
	items = |json| {
		bytes = Str.to_utf8(json)
		start = skip_space(bytes, 0)
		if List.get(bytes, start) != Ok('[') {
			return Err("expected a JSON array")
		}
		var $i = skip_space(bytes, start + 1)
		var $found = []
		if List.get(bytes, $i) == Ok(']') {
			$i = $i + 1
		} else {
			var $more = Bool.True
			while $more {
				value_stop = value_end(bytes, $i)?
				$found = List.append($found, slice(bytes, $i, value_stop))
				$i = skip_space(bytes, value_stop)
				match List.get(bytes, $i) {
					Ok(',') => {
						$i = skip_space(bytes, $i + 1)
					}
					Ok(']') => {
						$i = $i + 1
						$more = Bool.False
					}
					_ => return Err("expected ',' or ']' in an array")
				}
			}
		}
		if skip_space(bytes, $i) != List.len(bytes) {
			return Err("unexpected text after the JSON array")
		}
		Ok($found)
	}

	# The raw value of member `key`, if present.
	get : List((Str, Str)), Str -> Try(Str, [Missing])
	get = |found, key|
		match List.find_first(found, |(name, _)| name == key) {
			Ok((_, value)) => Ok(value)
			Err(_) => Err(Missing)
		}

	# The text of the JSON string literal `raw`.
	text : Str -> Try(Str, Str)
	text = |raw| {
		decoded : Try(Str, _)
		decoded = Json.parse(raw)
		match decoded {
			Ok(value) => Ok(value)
			Err(_) => Err("expected a JSON string, found ${raw}")
		}
	}

	# The JSON string literal of `value`.
	string : Str -> Str
	string = |value| {
		escaped = value
			.replace_each("\\", "\\\\")
			.replace_each("\"", "\\\"")
			.replace_each("\n", "\\n")
			.replace_each("\r", "\\r")
			.replace_each("\t", "\\t")
		"\"${escaped}\""
	}

	# An object of `pairs` whose values are raw JSON.
	object : List((Str, Str)) -> Str
	object = |pairs| "{${Str.join_with(List.map(pairs, |(key, value)| "${string(key)}:${value}"), ",")}}"

	# An array of raw JSON values.
	array : List(Str) -> Str
	array = |values| "[${Str.join_with(values, ",")}]"
}

slice : List(U8), U64, U64 -> Str
slice = |bytes, start, end| Str.from_utf8_lossy(List.sublist(bytes, { start, len: end - start }))

skip_space : List(U8), U64 -> U64
skip_space = |bytes, from| {
	var $i = from
	while List.get(bytes, $i).map_ok(|b| b == ' ' or b == '\n' or b == '\r' or b == '\t') == Ok(Bool.True) {
		$i = $i + 1
	}
	$i
}

# The index after the string literal that starts at `start`.
string_end : List(U8), U64 -> Try(U64, Str)
string_end = |bytes, start| {
	var $i = start + 1
	while Bool.True {
		match List.get(bytes, $i) {
			Ok('\\') => {
				$i = $i + 2
			}
			Ok('"') => return Ok($i + 1)
			Ok(_) => {
				$i = $i + 1
			}
			Err(_) => return Err("unterminated string")
		}
	}
	Err("unterminated string")
}

# The index after the value that starts at `start`: a string, an object or array (to its matching bracket), or a
# number, true, false or null.
value_end : List(U8), U64 -> Try(U64, Str)
value_end = |bytes, start|
	match List.get(bytes, start) {
		Ok('"') => string_end(bytes, start)
		Ok(open) if open == '{' or open == '[' => {
			var $depth = 0
			var $i = start
			while Bool.True {
				match List.get(bytes, $i) {
					Ok('"') => {
						$i = string_end(bytes, $i)?
					}
					Ok(b) if b == '{' or b == '[' => {
						$depth = $depth + 1
						$i = $i + 1
					}
					Ok(b) if b == '}' or b == ']' => {
						$depth = $depth - 1
						$i = $i + 1
						if $depth == 0 {
							return Ok($i)
						}
					}
					Ok(_) => {
						$i = $i + 1
					}
					Err(_) => return Err("unterminated object or array")
				}
			}
			Err("unterminated object or array")
		}
		Ok(_) => {
			var $i = start
			while List.get(bytes, $i).map_ok(|b| b != ',' and b != '}' and b != ']' and b != ' ' and b != '\n' and b != '\r' and b != '\t') == Ok(Bool.True) {
				$i = $i + 1
			}
			if $i == start Err("expected a value at byte ${start.to_str()}") else Ok($i)
		}
		Err(_) => Err("expected a value at the end of the text")
	}
